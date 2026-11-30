import Foundation
import os

/// Result of attempting to add a node to the Collector staging basket.
public enum CollectionAddResult: Equatable, Sendable {
    case added
    case addedReplacingChildren
    case alreadyCollected
    case alreadyCoveredByParent
    case blocked(String)
}

/// Safety validation status before staging a file or directory for deletion.
public enum CollectionValidation: Equatable, Sendable {
    case allowed
    case blocked(String)
}

/// Deletion execution strategy.
public enum DeletionMode: String, CaseIterable, Sendable {
    case moveToTrash = "Move to Trash"
    case permanentDelete = "Delete Permanently"
}

/// Detailed result of executing deletion on the Collector basket.
public struct DeletionOutcome: Sendable {
    public let deletedIDs: Set<String>
    public let freedBytes: Int64
    public let failures: [(name: String, path: String, reason: String)]

    public init(
        deletedIDs: Set<String>,
        freedBytes: Int64,
        failures: [(name: String, path: String, reason: String)]
    ) {
        self.deletedIDs = deletedIDs
        self.freedBytes = freedBytes
        self.failures = failures
    }
}

/// Observable staging basket for safe, reviewable deletion with ancestor deduplication
/// and system-path protection guardrails.
@MainActor
public final class CollectorStore: ObservableObject {
    private static let logger = Logger(subsystem: "com.auradisk.app", category: "CollectorStore")

    private static let protectedExactPaths: Set<String> = [
        "/",
        "/System",
        "/usr",
        "/bin",
        "/sbin",
        "/etc",
        "/var",
        "/tmp",
        "/dev",
        "/Volumes",
        "/Library",
        "/Library/Apple",
        "/Applications",
        "/Applications/Safari.app",
        "/Users"
    ]

    private static let protectedPrefixes: [String] = [
        "/System/",
        "/usr/bin/",
        "/usr/lib/",
        "/usr/sbin/",
        "/usr/libexec/",
        "/bin/",
        "/sbin/",
        "/Library/Apple/",
        "/private/var/db/"
    ]

    @Published public private(set) var items: [FileNode] = []
    @Published public private(set) var isDeleting = false
    @Published public private(set) var totalFreedSessionBytes: Int64 = 0

    public init() {}

    public var totalBytes: Int64 {
        items.reduce(0) { $0 + $1.physicalSize }
    }

    public func contains(id: String) -> Bool {
        items.contains { $0.id == id }
    }

    public func canCollect(_ node: FileNode, onReadOnlyVolume: Bool = false) -> CollectionValidation {
        if onReadOnlyVolume {
            return .blocked("This volume is mounted read-only.")
        }

        if node.isVirtual {
            switch node.virtualKind {
            case .freeSpace:
                return .blocked("This space is already free.")
            case .purgeableSpace:
                return .blocked("Purgeable space is reclaimed automatically by macOS when needed.")
            case .snapshots, .snapshotEntry:
                return .blocked("APFS snapshots can be removed via Time Machine or `tmutil` in the APFS Inspector.")
            case .hiddenSpace:
                return .blocked("Hidden container space cannot be deleted directly. Grant Full Disk Access to reveal protected folders.")
            case .smallerObjects:
                return .blocked("Expand Smaller Objects to collect individual items inside it.")
            case .none:
                return .blocked("Virtual items cannot be deleted.")
            }
        }

        let path = node.url.standardizedFileURL.path
        if Self.protectedExactPaths.contains(path)
            || Self.protectedPrefixes.contains(where: { path.hasPrefix($0) }) {
            return .blocked("“\(node.name)” is required by macOS and protected from deletion.")
        }

        let homePath = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
        if path == homePath {
            return .blocked("Your home folder cannot be deleted as a whole.")
        }

        return .allowed
    }

    @discardableResult
    public func add(_ node: FileNode, onReadOnlyVolume: Bool = false) -> CollectionAddResult {
        if case .blocked(let reason) = canCollect(node, onReadOnlyVolume: onReadOnlyVolume) {
            return .blocked(reason)
        }

        let candidatePath = node.url.standardizedFileURL.path
        if items.contains(where: { $0.id == node.id }) {
            return .alreadyCollected
        }

        // Check if an ancestor directory is already staged
        if items.contains(where: { candidatePath.hasPrefix($0.url.standardizedFileURL.path + "/") }) {
            return .alreadyCoveredByParent
        }

        // Remove any staged descendants covered by this new parent directory
        let beforeCount = items.count
        if node.isDirectory {
            let prefix = candidatePath == "/" ? "/" : candidatePath + "/"
            items.removeAll { $0.url.standardizedFileURL.path.hasPrefix(prefix) }
        }

        items.append(node)
        items.sort { $0.physicalSize > $1.physicalSize }
        return items.count <= beforeCount ? .addedReplacingChildren : .added
    }

    public func remove(id: String) {
        items.removeAll { $0.id == id }
    }

    public func clear() {
        items.removeAll()
    }

    /// Execute deletion of all collected items off the main thread.
    /// Never runs unless explicitly invoked by user confirmation.
    public func deleteAll(mode: DeletionMode) async -> DeletionOutcome {
        guard !items.isEmpty else {
            return DeletionOutcome(deletedIDs: [], freedBytes: 0, failures: [])
        }

        isDeleting = true
        defer { isDeleting = false }

        let targets = items
        let outcome = await Task.detached(priority: .userInitiated) {
            var deletedIDs = Set<String>()
            var freedBytes: Int64 = 0
            var failures: [(name: String, path: String, reason: String)] = []

            for item in targets {
                do {
                    switch mode {
                    case .moveToTrash:
                        try FileManager.default.trashItem(at: item.url, resultingItemURL: nil)
                    case .permanentDelete:
                        try FileManager.default.removeItem(at: item.url)
                    }
                    deletedIDs.insert(item.id)
                    freedBytes += item.physicalSize
                } catch {
                    failures.append((name: item.name, path: item.url.path, reason: error.localizedDescription))
                }
            }
            return DeletionOutcome(deletedIDs: deletedIDs, freedBytes: freedBytes, failures: failures)
        }.value

        items.removeAll { outcome.deletedIDs.contains($0.id) }
        totalFreedSessionBytes += outcome.freedBytes
        Self.logger.info(
            "Deleted \(outcome.deletedIDs.count) items (\(outcome.freedBytes) bytes), failures: \(outcome.failures.count)"
        )
        return outcome
    }
}
