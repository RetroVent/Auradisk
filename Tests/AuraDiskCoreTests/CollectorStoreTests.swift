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
