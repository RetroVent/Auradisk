import Foundation
import Testing
@testable import AuraDiskCore

@Suite("BulkDirectoryReader Tests")
struct BulkDirectoryReaderTests {
    @Test("Reads regular files, hidden files, and subdirectories with accurate sizes")
    func readsDirectoryEntries() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AuraDisk_BulkTest_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let fileA = tempDir.appendingPathComponent("alpha.bin")
        let hiddenFile = tempDir.appendingPathComponent(".secret")
        let subDir = tempDir.appendingPathComponent("nested", isDirectory: true)

        try Data(repeating: 0xAB, count: 4096).write(to: fileA)
        try Data("hidden-content".utf8).write(to: hiddenFile)
        try FileManager.default.createDirectory(at: subDir, withIntermediateDirectories: true)

        let hardLinkTracker = HardLinkTracker()
        let entries = try BulkDirectoryReader.readDirectory(
            at: tempDir,
            hardLinkTracker: hardLinkTracker
        )

        let byName = Dictionary(uniqueKeysWithValues: entries.map { ($0.name, $0) })
        let alpha = try #require(byName["alpha.bin"])
        #expect(!alpha.isDirectory)
        #expect(!alpha.isHidden)
        #expect(alpha.logicalSize == 4096)
        #expect(alpha.physicalSize >= 4096 || alpha.physicalSize > 0)

        let secret = try #require(byName[".secret"])
        #expect(!secret.isDirectory)
        #expect(secret.isHidden)
        #expect(secret.logicalSize == Int64("hidden-content".utf8.count))

        let nested = try #require(byName["nested"])
        #expect(nested.isDirectory)
    }

    @Test("Deduplicates hard-linked files so physical size is counted once")
    func deduplicatesHardLinks() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AuraDisk_HardLinkTest_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let original = tempDir.appendingPathComponent("original.dat")
        let link = tempDir.appendingPathComponent("link.dat")
        try Data(repeating: 0x42, count: 16_384).write(to: original)
        try FileManager.default.linkItem(at: original, to: link)

        let hardLinkTracker = HardLinkTracker()
        let entries = try BulkDirectoryReader.readDirectory(
            at: tempDir,
            hardLinkTracker: hardLinkTracker
        )

        #expect(entries.count == 2)
        let totalPhysical = entries.reduce(Int64(0)) { $0 + $1.physicalSize }
        let maxSinglePhysical = entries.map(\.physicalSize).max() ?? 0
        #expect(maxSinglePhysical > 0)
        #expect(totalPhysical == maxSinglePhysical)
    }

    @Test("Does not follow symlinks and preserves symlink flag")
    func detectsSymlinksWithoutFollowing() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AuraDisk_SymlinkTest_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let targetDir = tempDir.appendingPathComponent("realDir", isDirectory: true)
        try FileManager.default.createDirectory(at: targetDir, withIntermediateDirectories: true)
        try Data(repeating: 0x11, count: 8192).write(to: targetDir.appendingPathComponent("payload.bin"))

        let symlink = tempDir.appendingPathComponent("dirLink")
        try FileManager.default.createSymbolicLink(at: symlink, withDestinationURL: targetDir)

        let entries = try BulkDirectoryReader.readDirectory(
            at: tempDir,
            hardLinkTracker: HardLinkTracker()
        )
        let linkEntry = try #require(entries.first { $0.name == "dirLink" })
        #expect(linkEntry.isSymlink)
        #expect(!linkEntry.isDirectory)
    }
}
