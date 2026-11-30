import Darwin
import Foundation
import os

/// Concurrent, memory-efficient directory tree scanner powered by `BulkDirectoryReader`.
public final class DiskScanner: @unchecked Sendable {
    private static let logger = Logger(subsystem: "com.auradisk.app", category: "DiskScanner")

    /// Known virtual/VFS-alias/mount-host directories skipped when scanning `/`
    /// to avoid re-traversing root via `/.nofollow` or double-counting `/System/Volumes/Data`.
    private static let rootBoundarySkipPaths: Set<String> = [
        "/.nofollow",
        "/.resolve",
        "/.vol",
        "/.file",
        "/dev",
        "/System/Volumes/Data",
        "/net",
        "/home"
    ]

    private static let virtualAliasDirectoryNames: Set<String> = [
        ".nofollow",
        ".resolve",
        ".vol"
    ]

    private final class ProgressAccumulator: @unchecked Sendable {
        private let lock = NSLock()
        private let startTime = CFAbsoluteTimeGetCurrent()
        private var lastReportTime: CFAbsoluteTime = 0
        private var filesScanned = 0
        private var directoriesScanned = 0
        private var bytesScanned: Int64 = 0
        private var restrictedPaths: [String] = []
        private var latestPath: String = ""

        func recordFiles(count: Int, bytes: Int64, path: String) -> ScanProgress? {
            lock.lock()
            defer { lock.unlock() }
            filesScanned += count
            directoriesScanned += 1
            bytesScanned += bytes
            latestPath = path

            let now = CFAbsoluteTimeGetCurrent()
            if now - lastReportTime >= 0.08 {
                lastReportTime = now
                return makeSnapshot(now: now)
            }
            return nil
        }

        func recordRestricted(path: String) {
            lock.lock()
            restrictedPaths.append(path)
            lock.unlock()
        }

        func snapshot() -> (files: Int, dirs: Int, bytes: Int64, restricted: [String], elapsed: TimeInterval) {
            lock.lock()
            defer { lock.unlock() }
            return (
                filesScanned,
                directoriesScanned,
                bytesScanned,
                restrictedPaths,
                CFAbsoluteTimeGetCurrent() - startTime
            )
        }

        private func makeSnapshot(now: CFAbsoluteTime) -> ScanProgress {
            ScanProgress(
                filesScanned: filesScanned,
                directoriesScanned: directoriesScanned,
                bytesScanned: bytesScanned,
                currentPath: latestPath,
                elapsedTime: now - startTime,
                restrictedCount: restrictedPaths.count
            )
        }
    }

    public init() {}

    /// Scan `url` concurrently, emitting periodic `ScanProgress` updates and returning a sorted `ScanResult`.
    public func scan(
        url: URL,
        volumeInfo: VolumeInfo? = nil,
        includeSpecialItems: Bool = true,
        maxConcurrency: Int = max(4, min(12, ProcessInfo.processInfo.activeProcessorCount)),
        onProgress: (@Sendable (ScanProgress) -> Void)? = nil
    ) async throws -> ScanResult {
        try Task.checkCancellation()

        let resolvedURL = url.standardizedFileURL
        let rootMount = mountPoint(for: resolvedURL.path)
        let isScanningSystemRoot = resolvedURL.path == "/"
        let tracker = HardLinkTracker()
        let accumulator = ProgressAccumulator()

        Self.logger.info("Starting scan at \(resolvedURL.path, privacy: .public)")

        var rootNode = try await scanDirectoryTree(
            at: resolvedURL,
            depth: 0,
            rootMountPoint: rootMount,
            isScanningSystemRoot: isScanningSystemRoot,
            maxParallelDepth: 2,
            maxConcurrency: maxConcurrency,
            tracker: tracker,
            accumulator: accumulator,
            onProgress: onProgress
        ) ?? FileNode(
            name: resolvedURL.lastPathComponent.isEmpty ? resolvedURL.path : resolvedURL.lastPathComponent,
            url: resolvedURL,
            isDirectory: true,
            physicalSize: 0,
            logicalSize: 0,
            fileCount: 0
        )

        try Task.checkCancellation()

        let totals = accumulator.snapshot()
        let snapshots: [APFSSnapshotInfo]
        if includeSpecialItems, let volumeInfo, volumeInfo.isAPFS {
            snapshots = SpecialSpaceAnalyzer.listAPFSSnapshots(at: volumeInfo.mountURL)
        } else {
            snapshots = []
        }

        if includeSpecialItems, let volumeInfo {
            let virtualNodes = SpecialSpaceAnalyzer.buildVirtualNodes(
                for: volumeInfo,
                scannedBytes: rootNode.physicalSize,
                snapshots: snapshots
            )
            if !virtualNodes.isEmpty {
                let extraPhysical = virtualNodes.reduce(Int64(0)) { $0 + $1.physicalSize }
                let extraLogical = virtualNodes.reduce(Int64(0)) { $0 + $1.logicalSize }
                rootNode.physicalSize += extraPhysical
                rootNode.logicalSize += extraLogical
                rootNode.children.append(contentsOf: virtualNodes)
                rootNode.children.sort { $0.physicalSize > $1.physicalSize }
            }
        }

        let hasFDA = SpecialSpaceAnalyzer.hasFullDiskAccess()
        Self.logger.info(
            "Scan finished: \(totals.files) files, \(totals.dirs) dirs in \(totals.elapsed, format: .fixed(precision: 2))s"
        )

        return ScanResult(
            root: rootNode,
            volumeInfo: volumeInfo,
            elapsedTime: totals.elapsed,
            totalFilesScanned: totals.files,
            totalDirectoriesScanned: totals.dirs,
            restrictedPaths: totals.restricted,
            snapshots: snapshots,
            hasFullDiskAccess: hasFDA
        )
    }

    private func scanDirectoryTree(
        at url: URL,
        depth: Int,
        rootMountPoint: String,
        isScanningSystemRoot: Bool,
        maxParallelDepth: Int,
        maxConcurrency: Int,
        tracker: HardLinkTracker,
        accumulator: ProgressAccumulator,
        onProgress: (@Sendable (ScanProgress) -> Void)?
    ) async throws -> FileNode? {
        try Task.checkCancellation()

        var dirStat = stat()
        if lstat(url.path, &dirStat) == 0 {
            if tracker.registerDirectoryIfVisited(deviceID: dirStat.st_dev, fileID: UInt64(dirStat.st_ino)) {
                return nil
            }
        }

        let entries: [DirectoryEntry]
        do {
            entries = try BulkDirectoryReader.readDirectory(at: url, hardLinkTracker: tracker)
        } catch DirectoryReadError.permissionDenied(let restrictedPath) {
            accumulator.recordRestricted(path: restrictedPath)
            return FileNode(
                name: url.lastPathComponent.isEmpty ? url.path : url.lastPathComponent,
                url: url,
                isDirectory: true,
                isHidden: url.lastPathComponent.hasPrefix("."),
                isRestricted: true,
                physicalSize: 0,
                logicalSize: 0,
                fileCount: 0
            )
        } catch DirectoryReadError.ioFailure {
            accumulator.recordRestricted(path: url.path)
            return FileNode(
                name: url.lastPathComponent.isEmpty ? url.path : url.lastPathComponent,
                url: url,
                isDirectory: true,
                isRestricted: true,
                physicalSize: 0,
                logicalSize: 0,
                fileCount: 0
            )
        }

        var directFiles: [FileNode] = []
        var childDirectories: [DirectoryEntry] = []
        var localPhysical: Int64 = 0
        var localLogical: Int64 = 0
        var localFileCount = 0

        for entry in entries {
            if entry.isDirectory {
                if shouldSkipDirectory(
                    name: entry.name,
                    path: entry.url.path,
                    rootMountPoint: rootMountPoint,
                    isScanningSystemRoot: isScanningSystemRoot
                ) {
                    continue
                }
                childDirectories.append(entry)
            } else {
                let node = FileNode(
                    name: entry.name,
                    url: entry.url,
                    isDirectory: false,
                    isSymlink: entry.isSymlink,
                    isHidden: entry.isHidden,
                    isHardLinkDuplicate: entry.isHardLinkDuplicate,
                    physicalSize: entry.physicalSize,
                    logicalSize: entry.logicalSize,
                    fileCount: 1,
                    modificationDate: entry.modificationDate
                )
                directFiles.append(node)
                localPhysical += entry.physicalSize
                localLogical += entry.logicalSize
                localFileCount += 1
            }
        }

        if let snapshot = accumulator.recordFiles(count: localFileCount, bytes: localPhysical, path: url.path) {
            onProgress?(snapshot)
        }

        var childNodes = directFiles

        if !childDirectories.isEmpty {
            if depth < maxParallelDepth {
                let scannedDirs = try await scanSubdirectoriesInParallel(
                    childDirectories,
                    depth: depth + 1,
                    rootMountPoint: rootMountPoint,
                    isScanningSystemRoot: isScanningSystemRoot,
                    maxParallelDepth: maxParallelDepth,
                    maxConcurrency: maxConcurrency,
                    tracker: tracker,
                    accumulator: accumulator,
                    onProgress: onProgress
                )
                childNodes.append(contentsOf: scannedDirs)
            } else {
                for dir in childDirectories {
                    try Task.checkCancellation()
                    if let subNode = try await scanDirectoryTree(
                        at: dir.url,
                        depth: depth + 1,
                        rootMountPoint: rootMountPoint,
                        isScanningSystemRoot: isScanningSystemRoot,
                        maxParallelDepth: maxParallelDepth,
                        maxConcurrency: maxConcurrency,
                        tracker: tracker,
                        accumulator: accumulator,
                        onProgress: onProgress
                    ) {
                        childNodes.append(subNode)
                    }
                }
            }
        }

        var totalPhysical: Int64 = 0
        var totalLogical: Int64 = 0
        var totalCount = 0
        for child in childNodes {
            totalPhysical += child.physicalSize
            totalLogical += child.logicalSize
            totalCount += child.fileCount
        }

        childNodes.sort { $0.physicalSize > $1.physicalSize }

        let displayName = url.path == "/" ? "Macintosh HD" : (url.lastPathComponent.isEmpty ? url.path : url.lastPathComponent)
        return FileNode(
            name: displayName,
            url: url,
            isDirectory: true,
            isHidden: displayName.hasPrefix("."),
            isRestricted: false,
            physicalSize: totalPhysical,
            logicalSize: totalLogical,
            fileCount: totalCount,
            modificationDate: nil,
            children: childNodes
        )
    }

    private func scanSubdirectoriesInParallel(
        _ directories: [DirectoryEntry],
        depth: Int,
        rootMountPoint: String,
        isScanningSystemRoot: Bool,
        maxParallelDepth: Int,
        maxConcurrency: Int,
        tracker: HardLinkTracker,
        accumulator: ProgressAccumulator,
        onProgress: (@Sendable (ScanProgress) -> Void)?
    ) async throws -> [FileNode] {
        try await withThrowingTaskGroup(of: FileNode?.self) { group in
            var iterator = directories.makeIterator()
            var active = 0
            var results: [FileNode] = []
            results.reserveCapacity(directories.count)

            while active < maxConcurrency, let next = iterator.next() {
                active += 1
                group.addTask {
                    try await self.scanDirectoryTree(
                        at: next.url,
                        depth: depth,
                        rootMountPoint: rootMountPoint,
                        isScanningSystemRoot: isScanningSystemRoot,
                        maxParallelDepth: maxParallelDepth,
                        maxConcurrency: maxConcurrency,
                        tracker: tracker,
                        accumulator: accumulator,
                        onProgress: onProgress
                    )
                }
            }

            while let completed = try await group.next() {
                if let completed {
                    results.append(completed)
                }
                if let next = iterator.next() {
                    group.addTask {
                        try await self.scanDirectoryTree(
                            at: next.url,
                            depth: depth,
                            rootMountPoint: rootMountPoint,
                            isScanningSystemRoot: isScanningSystemRoot,
                            maxParallelDepth: maxParallelDepth,
                            maxConcurrency: maxConcurrency,
                            tracker: tracker,
                            accumulator: accumulator,
                            onProgress: onProgress
                        )
                    }
                }
            }

            return results
        }
    }

    private func shouldSkipDirectory(
        name: String,
        path: String,
        rootMountPoint: String,
        isScanningSystemRoot: Bool
    ) -> Bool {
        if Self.virtualAliasDirectoryNames.contains(name) {
            return true
        }
        if isScanningSystemRoot {
            if Self.rootBoundarySkipPaths.contains(path) {
                return true
            }
            // Allow /Volumes/Recovery (internal APFS recovery container), skip external mounted drives
            if path.hasPrefix("/Volumes/") && path != "/Volumes/Recovery" {
                return true
            }
            return false
        }

        // For non-root scans, avoid crossing into mounted sub-volumes or autofs mounts
        let childMount = mountPoint(for: path)
        return !childMount.isEmpty && childMount != rootMountPoint
    }

    private func mountPoint(for path: String) -> String {
        var fs = statfs()
        guard statfs(path, &fs) == 0 else { return "" }
        return withUnsafePointer(to: &fs.f_mntonname) { ptr in
            ptr.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { cStr in
                String(cString: cStr)
            }
        }
    }
}
