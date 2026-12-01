import Foundation
import Testing
@testable import AuraDiskCore

@Suite("Benchmark, Pruning, Export & SpecialSpace Tests")
struct BenchmarkAndExportTests {
    @Test("Benchmarks DiskScanner across 1,500 files and verifies exact count and byte total")
    func benchmarkScannerThroughput() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AuraDisk_Bench_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let dirCount = 50
        let filesPerDir = 30
        let payload = Data(repeating: 0x2A, count: 256)

        for d in 0..<dirCount {
            let sub = tempDir.appendingPathComponent("bucket_\(d)", isDirectory: true)
            try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
            for f in 0..<filesPerDir {
                try payload.write(to: sub.appendingPathComponent("item_\(f).dat"))
            }
        }

        let scanner = DiskScanner()
        let result = try await scanner.scan(url: tempDir, volumeInfo: nil, includeSpecialItems: false)

        #expect(result.totalFilesScanned == dirCount * filesPerDir)
        #expect(result.root.fileCount == dirCount * filesPerDir)
        #expect(result.root.logicalSize == Int64(dirCount * filesPerDir * 256))
        #expect(result.elapsedTime < 10.0)

        let rate = result.elapsedTime > 0 ? Double(result.totalFilesScanned) / result.elapsedTime : 0
        print("BENCHMARK: \(result.totalFilesScanned) files in \(String(format: "%.3f", result.elapsedTime))s (\(Int(rate)) files/s)")
    }

    @Test("Prunes deleted nodes and recalculates ancestor sizes accurately")
    func prunesTreeAndRecalculates() {
        let f1 = FileNode(
            name: "keep.bin",
            url: URL(fileURLWithPath: "/tmp/root/sub/keep.bin"),
            isDirectory: false,
            physicalSize: 400,
            logicalSize: 400,
            fileCount: 1
        )
        let f2 = FileNode(
            name: "delete.bin",
            url: URL(fileURLWithPath: "/tmp/root/sub/delete.bin"),
            isDirectory: false,
            physicalSize: 600,
            logicalSize: 600,
            fileCount: 1
        )
        let sub = FileNode(
            name: "sub",
            url: URL(fileURLWithPath: "/tmp/root/sub"),
            isDirectory: true,
            physicalSize: 1000,
            logicalSize: 1000,
            fileCount: 2,
            children: [f2, f1]
        )
        let root = FileNode(
            name: "root",
            url: URL(fileURLWithPath: "/tmp/root"),
            isDirectory: true,
            physicalSize: 1000,
            logicalSize: 1000,
            fileCount: 2,
            children: [sub]
        )

        let pruned = root.pruning(deletedIDs: [f2.id])
        #expect(pruned.physicalSize == 400)
        #expect(pruned.logicalSize == 400)
        #expect(pruned.fileCount == 1)
        #expect(pruned.children.first?.children.count == 1)
        #expect(pruned.children.first?.children.first?.name == "keep.bin")
    }

    @Test("Exports CSV and JSON reports with expected headers and content")
    func exportsCSVAndJSON() throws {
        let child = FileNode(
            name: "archive.zip",
            url: URL(fileURLWithPath: "/tmp/export/archive.zip"),
            isDirectory: false,
            physicalSize: 2048,
            logicalSize: 2048,
            fileCount: 1
        )
        let root = FileNode(
            name: "export",
            url: URL(fileURLWithPath: "/tmp/export"),
            isDirectory: true,
            physicalSize: 2048,
            logicalSize: 2048,
            fileCount: 1,
            children: [child]
        )

        let csv = ExportService.exportCSV(root: root)
        #expect(csv.contains("Path,Name,Type,Category,PhysicalBytes,LogicalBytes,FileCount,Modified"))
        #expect(csv.contains("archive.zip"))

        let jsonData = try ExportService.exportJSON(root: root)
        let jsonString = String(data: jsonData, encoding: .utf8) ?? ""
        #expect(jsonString.contains("\"archive.zip\""))
        #expect(jsonString.contains("2048"))
    }

    @Test("Discovers mounted macOS startup volume and builds virtual APFS nodes")
    func discoversStartupVolumeAndVirtualNodes() {
        let volumes = SpecialSpaceAnalyzer.discoverVolumes()
        #expect(!volumes.isEmpty)
        let startup = volumes.first { $0.mountURL.path == "/" }
        #expect(startup != nil)
        #expect((startup?.totalCapacity ?? 0) > 0)

        let syntheticVolume = VolumeInfo(
            name: "TestAPFS",
            mountURL: URL(fileURLWithPath: "/"),
            kind: .startup,
            fileSystemFormat: "APFS",
            isAPFS: true,
            isReadOnly: false,
            isEncrypted: true,
            isEjectable: false,
            totalCapacity: 500_000_000_000,
            availableCapacity: 100_000_000_000,
            availableForImportantUsage: 120_000_000_000,
            availableForOpportunisticUsage: 120_000_000_000
        )

        let snaps = [
            APFSSnapshotInfo(
                name: "com.apple.TimeMachine.2026-11-30-120000.local",
                dateLabel: "2026-11-30-120000",
                mountPath: "/",
                isTimeMachine: true
            )
        ]

        let virtuals = SpecialSpaceAnalyzer.buildVirtualNodes(
            for: syntheticVolume,
            scannedBytes: 300_000_000_000,
            snapshots: snaps
        )
        #expect(virtuals.contains { $0.virtualKind == .purgeableSpace })
        #expect(virtuals.contains { $0.virtualKind == .snapshots })
        #expect(virtuals.contains { $0.virtualKind == .hiddenSpace })
        #expect(SpecialSpaceAnalyzer.snapshotDeletionScript(for: snaps).contains("tmutil deletelocalsnapshots 2026-11-30-120000"))

        let untrustedSnaps = [
            APFSSnapshotInfo(
                name: "com.apple.TimeMachine.2026-11-30;rm -rf ~;.local",
                dateLabel: "2026-11-30;rm -rf ~;",
                mountPath: "/",
                isTimeMachine: true
            )
        ]
        let untrustedScript = SpecialSpaceAnalyzer.snapshotDeletionScript(for: untrustedSnaps)
        #expect(!untrustedScript.contains("rm -rf"))
        #expect(!untrustedScript.contains(";"))
    }

    @Test("Neutralizes CSV formula injection prefixes in exported file names")
    func neutralizesCSVFormulaInjection() {
        let evil = FileNode(
            name: "=CMD|' /C calc'!A0",
            url: URL(fileURLWithPath: "/tmp/export/=CMD|' /C calc'!A0"),
            isDirectory: false,
            physicalSize: 128,
            logicalSize: 128,
            fileCount: 1
        )
        let plusFile = FileNode(
            name: "+1+1",
            url: URL(fileURLWithPath: "/tmp/export/+1+1"),
            isDirectory: false,
            physicalSize: 128,
            logicalSize: 128,
            fileCount: 1
        )
        let root = FileNode(
            name: "export",
            url: URL(fileURLWithPath: "/tmp/export"),
            isDirectory: true,
            physicalSize: 256,
            logicalSize: 256,
            fileCount: 2,
            children: [evil, plusFile]
        )

        let csv = ExportService.exportCSV(root: root)
        #expect(csv.contains("'=CMD"))
        #expect(csv.contains("'+1+1"))
    }
}
