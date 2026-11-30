import Foundation
import Testing
@testable import AuraDiskCore

@Suite("DiskScanner Tests")
struct DiskScannerTests {
    @Test("Scans nested hierarchy, sorts descending by size, and counts files accurately")
    func scansNestedHierarchy() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AuraDisk_ScanTest_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let smallDir = tempDir.appendingPathComponent("small", isDirectory: true)
        let bigDir = tempDir.appendingPathComponent("big", isDirectory: true)
        try FileManager.default.createDirectory(at: smallDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: bigDir, withIntermediateDirectories: true)

        try Data(repeating: 1, count: 1024).write(to: smallDir.appendingPathComponent("a.txt"))
        try Data(repeating: 2, count: 32_768).write(to: bigDir.appendingPathComponent("video.mp4"))
        try Data(repeating: 3, count: 8192).write(to: bigDir.appendingPathComponent("archive.zip"))

        let scanner = DiskScanner()
        let result = try await scanner.scan(url: tempDir, volumeInfo: nil, includeSpecialItems: false)

        #expect(result.root.fileCount == 3)
        #expect(result.root.children.count == 2)
        #expect(result.root.children.first?.name == "big")
        #expect(result.root.children.last?.name == "small")
        #expect(result.root.logicalSize == 1024 + 32_768 + 8192)
    }

    @Test("Handles unreadable directories gracefully and records them as restricted")
    func recordsRestrictedDirectories() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AuraDisk_PermTest_\(UUID().uuidString)", isDirectory: true)
        let lockedDir = tempDir.appendingPathComponent("locked", isDirectory: true)
        let okFile = tempDir.appendingPathComponent("ok.txt")

        try FileManager.default.createDirectory(at: lockedDir, withIntermediateDirectories: true)
        try Data("ok".utf8).write(to: okFile)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: lockedDir.path)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: lockedDir.path)
            try? FileManager.default.removeItem(at: tempDir)
        }

        let scanner = DiskScanner()
        let result = try await scanner.scan(url: tempDir, volumeInfo: nil, includeSpecialItems: false)

        #expect(result.root.fileCount >= 1)
        let lockedNode = result.root.children.first { $0.name == "locked" }
        #expect(lockedNode != nil)
        #expect(lockedNode?.isRestricted == true)
        #expect(!result.restrictedPaths.isEmpty)
    }

    @Test("Supports cooperative cancellation during scan")
    func cancelsCleanly() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AuraDisk_CancelTest_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        for i in 0..<250 {
            let sub = tempDir.appendingPathComponent("dir_\(i)", isDirectory: true)
            try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
            try Data(repeating: UInt8(i % 255), count: 512).write(to: sub.appendingPathComponent("f.dat"))
        }

        let scanner = DiskScanner()
        let task = Task {
            try await scanner.scan(url: tempDir, volumeInfo: nil, includeSpecialItems: false)
        }
        task.cancel()

        do {
            _ = try await task.value
        } catch is CancellationError {
            // Expected cancellation
        }
    }

    @Test("Deduplicates directory inodes and skips .nofollow virtual alias directories")
    func deduplicatesDirectoryInodesAndSkipsVirtualAliases() async throws {
        let tracker = HardLinkTracker()
        #expect(tracker.registerDirectoryIfVisited(deviceID: 1, fileID: 999) == false)
        #expect(tracker.registerDirectoryIfVisited(deviceID: 1, fileID: 999) == true)

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AuraDisk_AliasTest_\(UUID().uuidString)", isDirectory: true)
        let aliasDir = tempDir.appendingPathComponent(".nofollow", isDirectory: true)
        let realDir = tempDir.appendingPathComponent("real", isDirectory: true)
        try FileManager.default.createDirectory(at: aliasDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: realDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        try Data(repeating: 0x11, count: 4096).write(to: aliasDir.appendingPathComponent("dup.bin"))
        try Data(repeating: 0x22, count: 2048).write(to: realDir.appendingPathComponent("ok.bin"))

        let scanner = DiskScanner()
        let result = try await scanner.scan(url: tempDir, volumeInfo: nil, includeSpecialItems: false)
        #expect(result.root.fileCount == 1)
        #expect(result.root.children.count == 1)
        #expect(result.root.children.first?.name == "real")
    }
}
