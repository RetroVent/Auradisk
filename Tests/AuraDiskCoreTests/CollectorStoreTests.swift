import Foundation
import Testing
@testable import AuraDiskCore

@Suite("CollectorStore Tests")
struct CollectorStoreTests {
    @Test("Deduplicates parent/child overlaps when staging items")
    @MainActor
    func deduplicatesAncestorAndDescendant() {
        let store = CollectorStore()
        let child = FileNode(
            name: "file.dat",
            url: URL(fileURLWithPath: "/tmp/test_folder/file.dat"),
            isDirectory: false,
            physicalSize: 2048,
            logicalSize: 2048,
            fileCount: 1
        )
        let parent = FileNode(
            name: "test_folder",
            url: URL(fileURLWithPath: "/tmp/test_folder"),
            isDirectory: true,
            physicalSize: 4096,
            logicalSize: 4096,
            fileCount: 2,
            children: [child]
        )

        #expect(store.add(child) == .added)
        #expect(store.items.count == 1)

        // Adding ancestor replaces descendant
        #expect(store.add(parent) == .addedReplacingChildren)
        #expect(store.items.count == 1)
        #expect(store.items.first?.id == parent.id)
        #expect(store.totalBytes == 4096)

        // Adding descendant when ancestor is already collected is a no-op
        #expect(store.add(child) == .alreadyCoveredByParent)
        #expect(store.items.count == 1)
    }

    @Test("Blocks protected system paths and virtual nodes from collection")
    @MainActor
    func blocksProtectedAndVirtualNodes() {
        let store = CollectorStore()

        let systemNode = FileNode(
            name: "System",
            url: URL(fileURLWithPath: "/System"),
            isDirectory: true,
            physicalSize: 10_000_000,
            logicalSize: 10_000_000,
            fileCount: 100
        )
        let virtualNode = FileNode(
            id: "__virtual__purgeable__",
            name: "Purgeable Space",
            url: URL(fileURLWithPath: "/"),
            isDirectory: false,
            isVirtual: true,
            virtualKind: .purgeableSpace,
            physicalSize: 5_000_000,
            logicalSize: 5_000_000,
            fileCount: 0
        )

        #expect(store.canCollect(systemNode) != .allowed)
        #expect(store.canCollect(virtualNode) != .allowed)
        #expect(store.items.isEmpty)
    }

    @Test("Blocks /private aliases, symlinks to protected paths, and TOCTOU parent symlink swaps")
    @MainActor
    func blocksAliasesSymlinksAndTOCTOU() async throws {
        let store = CollectorStore()

        let privateEtc = FileNode(
            name: "hosts",
            url: URL(fileURLWithPath: "/private/etc/hosts"),
            isDirectory: false,
            physicalSize: 100,
            logicalSize: 100,
            fileCount: 1
        )
        #expect(store.canCollect(privateEtc) != .allowed)

        let homeNode = FileNode(
            name: "Home",
            url: FileManager.default.homeDirectoryForCurrentUser,
            isDirectory: true,
            physicalSize: 100,
            logicalSize: 100,
            fileCount: 1
        )
        #expect(store.canCollect(homeNode) != .allowed)

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AuraDisk_SecTest_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let symlinkToSystem = tempDir.appendingPathComponent("sneaky_link")
        try FileManager.default.createSymbolicLink(atPath: symlinkToSystem.path, withDestinationPath: "/System")
        let linkNode = FileNode(
            name: "sneaky_link",
            url: symlinkToSystem,
            isDirectory: false,
            isSymlink: true,
            physicalSize: 0,
            logicalSize: 0,
            fileCount: 1
        )
        #expect(store.canCollect(linkNode) != .allowed)

        // TOCTOU test: stage a child inside a normal directory, then swap parent dir to a symlink -> /private/etc
        let subDir = tempDir.appendingPathComponent("sub", isDirectory: true)
        try FileManager.default.createDirectory(at: subDir, withIntermediateDirectories: true)
        let stagedChild = subDir.appendingPathComponent("hosts")
        try Data("ok".utf8).write(to: stagedChild)

        let childNode = FileNode(
            name: "hosts",
            url: stagedChild,
            isDirectory: false,
            physicalSize: 2,
            logicalSize: 2,
            fileCount: 1
        )
        #expect(store.add(childNode) == .added)

        try FileManager.default.removeItem(at: subDir)
        try FileManager.default.createSymbolicLink(atPath: subDir.path, withDestinationPath: "/private/etc")

        let outcome = await store.deleteAll(mode: .permanentDelete)
        #expect(outcome.deletedIDs.isEmpty)
        #expect(outcome.failures.count == 1)
    }

    @Test("Safely deletes temporary test files in permanent delete mode")
    @MainActor
    func deletesTemporaryTestFiles() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AuraDisk_CollectorDel_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let targetFile = tempDir.appendingPathComponent("disposable.bin")
        try Data(repeating: 0x33, count: 4096).write(to: targetFile)

        let node = FileNode(
            name: "disposable.bin",
            url: targetFile,
            isDirectory: false,
            physicalSize: 4096,
            logicalSize: 4096,
            fileCount: 1
        )

        let store = CollectorStore()
        #expect(store.add(node) == .added)

        let outcome = await store.deleteAll(mode: .permanentDelete)
        #expect(outcome.deletedIDs == [node.id])
        #expect(outcome.failures.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: targetFile.path))
        #expect(store.items.isEmpty)
    }
}
