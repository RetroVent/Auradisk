import CryptoKit
import Foundation

/// A group of identical-content files wasting reclaimable disk space.
public struct DuplicateGroup: Identifiable, Hashable, Sendable {
    public let id: String
    public let sha256: String
    public let fileSize: Int64
    public let files: [FileNode]

    public var wastedBytes: Int64 {
        guard files.count > 1 else { return 0 }
        return Int64(files.count - 1) * fileSize
    }

    public init(sha256: String, fileSize: Int64, files: [FileNode]) {
        self.id = "\(sha256)_\(fileSize)"
        self.sha256 = sha256
        self.fileSize = fileSize
        self.files = files
    }
}

/// Fast 3-stage duplicate file detector:
/// 1. Group by exact logical size
/// 2. Fingerprint first 4KB + last 4KB
/// 3. Verify full streaming SHA-256 on surviving candidates
public actor DuplicateDetector {
    private static let sampleBytes = 4096
    private static let streamChunkSize = 128 * 1024

    public init() {}

    public func findDuplicates(
        in root: FileNode,
        minFileSize: Int64 = 1024 * 1024,
        onProgress: (@Sendable (Int, Int) -> Void)? = nil
    ) async throws -> [DuplicateGroup] {
        try Task.checkCancellation()

        // Stage 1: Group regular files by exact logical size (never follow symlinks or virtual items)
        let allFiles = root.flattenedFiles().filter {
            !$0.isVirtual && !$0.isSymlink && !$0.isHardLinkDuplicate && $0.logicalSize >= minFileSize
        }

        var bySize: [Int64: [FileNode]] = [:]
        for file in allFiles {
            bySize[file.logicalSize, default: []].append(file)
        }

        let candidateBuckets = bySize.values.filter { $0.count > 1 }
        let totalCandidates = candidateBuckets.reduce(0) { $0 + $1.count }
        var processed = 0

        // Stage 2: Partial 4KB head + 4KB tail hash
        var partialCollisions: [(size: Int64, files: [FileNode])] = []
        for bucket in candidateBuckets {
            try Task.checkCancellation()
            var byPartial: [String: [FileNode]] = [:]
            for file in bucket {
                try Task.checkCancellation()
                processed += 1
                if processed % 25 == 0 {
                    onProgress?(processed, totalCandidates)
                }
                if let partial = try? partialFingerprint(url: file.url, size: file.logicalSize) {
                    byPartial[partial, default: []].append(file)
                }
            }
            for (_, group) in byPartial where group.count > 1 {
                if let size = group.first?.logicalSize {
                    partialCollisions.append((size: size, files: group))
                }
            }
        }

        // Stage 3: Full streaming SHA-256 verification
        var duplicateGroups: [DuplicateGroup] = []
        for collision in partialCollisions {
            try Task.checkCancellation()
            var byFullHash: [String: [FileNode]] = [:]
            for file in collision.files {
                try Task.checkCancellation()
                if let digest = try? fullSHA256(url: file.url) {
                    byFullHash[digest, default: []].append(file)
                }
            }
            for (digest, matched) in byFullHash where matched.count > 1 {
                let sorted = matched.sorted {
                    ($0.modificationDate ?? .distantPast) > ($1.modificationDate ?? .distantPast)
                }
                duplicateGroups.append(
                    DuplicateGroup(sha256: digest, fileSize: collision.size, files: sorted)
                )
            }
        }

        onProgress?(totalCandidates, totalCandidates)
        return duplicateGroups.sorted { $0.wastedBytes > $1.wastedBytes }
    }

    private func partialFingerprint(url: URL, size: Int64) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }

        var hasher = SHA256()
        if size <= Int64(Self.sampleBytes * 2) {
            if let data = try handle.readToEnd() {
                hasher.update(data: data)
            }
        } else {
            if let head = try handle.read(upToCount: Self.sampleBytes) {
                hasher.update(data: head)
            }
            try handle.seek(toOffset: UInt64(size - Int64(Self.sampleBytes)))
            if let tail = try handle.read(upToCount: Self.sampleBytes) {
                hasher.update(data: tail)
            }
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private func fullSHA256(url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }

        var hasher = SHA256()
        while true {
            try Task.checkCancellation()
            guard let chunk = try handle.read(upToCount: Self.streamChunkSize), !chunk.isEmpty else {
                break
            }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
