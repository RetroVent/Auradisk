import Foundation
import Testing
@testable import AuraDiskCore

@Suite("DuplicateDetector Tests")
struct DuplicateDetectorTests {
    @Test("Finds exact byte duplicates while ignoring same-size different-content files")
    func findsExactDuplicates() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AuraDisk_DupTest_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let payloadA = Data(repeating: 0x5A, count: 16_384)
        var payloadB = Data(repeating: 0x5A, count: 16_384)
        payloadB[8192] = 0x7F // Same size & same front/tail 4KB, differs in the middle!

        let f1 = tempDir.appendingPathComponent("copy1.bin")
        let f2 = tempDir.appendingPathComponent("copy2.bin")
        let f3 = tempDir.appendingPathComponent("unique_middle.bin")
        let tiny = tempDir.appendingPathComponent("tiny.bin")

        try payloadA.write(to: f1)
        try payloadA.write(to: f2)
        try payloadB.write(to: f3)
        try Data(repeating: 0x01, count: 100).write(to: tiny)

        let scanner = DiskScanner()
        let scan = try await scanner.scan(url: tempDir, volumeInfo: nil, includeSpecialItems: false)

        let detector = DuplicateDetector()
        let groups = try await detector.findDuplicates(in: scan.root, minFileSize: 1024)

        #expect(groups.count == 1)
        let group = try #require(groups.first)
        #expect(group.files.count == 2)
        #expect(group.wastedBytes == 16_384)
        let names = Set(group.files.map(\.name))
        #expect(names == Set(["copy1.bin", "copy2.bin"]))
    }

    @Test("Skips symlinks even when minFileSize is 0")
    func skipsSymlinksInDuplicateCheck() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AuraDisk_DupSym_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let target = tempDir.appendingPathComponent("real.bin")
        try Data(repeating: 0x11, count: 64).write(to: target)
        let link = tempDir.appendingPathComponent("link.bin")
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: target.path)

        let scanner = DiskScanner()
        let scan = try await scanner.scan(url: tempDir, volumeInfo: nil, includeSpecialItems: false)
        let detector = DuplicateDetector()
        let groups = try await detector.findDuplicates(in: scan.root, minFileSize: 0)
        #expect(groups.isEmpty)
    }
}
