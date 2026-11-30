import Foundation

/// High-level storage medium classification for mounted macOS volumes.
public enum VolumeKind: String, Codable, Sendable {
    case startup = "Startup Disk"
    case local = "Local Volume"
    case external = "External Drive"
    case removable = "Removable Media"
    case diskImage = "Disk Image"
    case network = "Network Share"
}

/// Information about an APFS local snapshot discovered on a volume.
public struct APFSSnapshotInfo: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let dateLabel: String
    public let mountPath: String
    public let isTimeMachine: Bool
    public let estimatedSize: Int64

    public init(
        name: String,
        dateLabel: String,
        mountPath: String,
        isTimeMachine: Bool,
        estimatedSize: Int64 = 0
    ) {
        self.id = "\(mountPath)::\(name)"
        self.name = name
        self.dateLabel = dateLabel
        self.mountPath = mountPath
        self.isTimeMachine = isTimeMachine
        self.estimatedSize = estimatedSize
    }
}

/// Metadata and live capacity metrics for a mounted disk volume or custom scanned folder.
public struct VolumeInfo: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let mountURL: URL
    public let kind: VolumeKind
    public let fileSystemFormat: String
    public let deviceModel: String
    public let connectionBus: String
    public let bsdName: String?
    public let isAPFS: Bool
    public let isReadOnly: Bool
    public let isEncrypted: Bool
    public let isEjectable: Bool
    public let totalCapacity: Int64
    public let availableCapacity: Int64
    public let availableForImportantUsage: Int64
    public let availableForOpportunisticUsage: Int64

    public init(
        id: String? = nil,
        name: String,
        mountURL: URL,
        kind: VolumeKind,
        fileSystemFormat: String,
        deviceModel: String = "",
        connectionBus: String = "",
        bsdName: String? = nil,
        isAPFS: Bool,
        isReadOnly: Bool,
        isEncrypted: Bool,
        isEjectable: Bool,
        totalCapacity: Int64,
        availableCapacity: Int64,
        availableForImportantUsage: Int64,
        availableForOpportunisticUsage: Int64
    ) {
        self.id = id ?? mountURL.path
        self.name = name
        self.mountURL = mountURL
        self.kind = kind
        self.fileSystemFormat = fileSystemFormat
        self.deviceModel = deviceModel
        self.connectionBus = connectionBus
        self.bsdName = bsdName
        self.isAPFS = isAPFS
        self.isReadOnly = isReadOnly
        self.isEncrypted = isEncrypted
        self.isEjectable = isEjectable
        self.totalCapacity = max(0, totalCapacity)
        self.availableCapacity = max(0, availableCapacity)
        self.availableForImportantUsage = max(0, availableForImportantUsage)
        self.availableForOpportunisticUsage = max(0, availableForOpportunisticUsage)
    }

    /// Bytes actually occupied on disk before subtracting macOS purgeable space.
    public var usedBytes: Int64 {
        max(0, totalCapacity - availableCapacity)
    }

    /// Bytes macOS reports as reclaimable automatically under storage pressure.
    public var purgeableBytes: Int64 {
        max(0, availableForImportantUsage - availableCapacity)
    }

    /// Effective used fraction (0.0...1.0) excluding purgeable space.
    public var activeUsedBytes: Int64 {
        max(0, usedBytes - purgeableBytes)
    }

    public var usedFraction: Double {
        guard totalCapacity > 0 else { return 0 }
        return Double(usedBytes) / Double(totalCapacity)
    }

    public var subtitleDescription: String {
        var parts: [String] = []
        if !fileSystemFormat.isEmpty {
            parts.append(fileSystemFormat)
        }
        if !connectionBus.isEmpty {
            parts.append(connectionBus)
        } else {
            parts.append(kind.rawValue)
        }
        if isEncrypted { parts.append("Encrypted") }
        if isReadOnly { parts.append("Read-Only") }
        return parts.joined(separator: " • ")
    }
}
