import Foundation

/// Live progress snapshot emitted while scanning a volume or directory tree.
public struct ScanProgress: Sendable {
    public let filesScanned: Int
    public let directoriesScanned: Int
    public let bytesScanned: Int64
    public let currentPath: String
    public let elapsedTime: TimeInterval
    public let restrictedCount: Int

    public init(
        filesScanned: Int,
        directoriesScanned: Int,
        bytesScanned: Int64,
        currentPath: String,
        elapsedTime: TimeInterval,
        restrictedCount: Int
    ) {
        self.filesScanned = filesScanned
        self.directoriesScanned = directoriesScanned
        self.bytesScanned = bytesScanned
        self.currentPath = currentPath
        self.elapsedTime = elapsedTime
        self.restrictedCount = restrictedCount
    }

    public var filesPerSecond: Double {
        guard elapsedTime > 0.05 else { return 0 }
        return Double(filesScanned) / elapsedTime
    }
}

/// Completed result of scanning a volume or folder.
public struct ScanResult: Sendable {
    public let root: FileNode
    public let volumeInfo: VolumeInfo?
    public let elapsedTime: TimeInterval
    public let totalFilesScanned: Int
    public let totalDirectoriesScanned: Int
    public let restrictedPaths: [String]
    public let snapshots: [APFSSnapshotInfo]
    public let hasFullDiskAccess: Bool
    public let scanDate: Date

    public init(
        root: FileNode,
        volumeInfo: VolumeInfo?,
        elapsedTime: TimeInterval,
        totalFilesScanned: Int,
        totalDirectoriesScanned: Int,
        restrictedPaths: [String],
        snapshots: [APFSSnapshotInfo],
        hasFullDiskAccess: Bool,
        scanDate: Date = Date()
    ) {
        self.root = root
        self.volumeInfo = volumeInfo
        self.elapsedTime = elapsedTime
        self.totalFilesScanned = totalFilesScanned
        self.totalDirectoriesScanned = totalDirectoriesScanned
        self.restrictedPaths = restrictedPaths
        self.snapshots = snapshots
        self.hasFullDiskAccess = hasFullDiskAccess
        self.scanDate = scanDate
    }
}
