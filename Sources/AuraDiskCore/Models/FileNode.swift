import Foundation

/// Synthetic storage nodes representing non-standard space consumers on macOS volumes.
public enum VirtualNodeKind: String, Codable, Sendable, Hashable {
    case purgeableSpace
    case snapshots
    case snapshotEntry
    case hiddenSpace
    case freeSpace
    case smallerObjects
}

/// Immutable value representation of a file, directory, or synthetic storage node.
/// Equality and hashing use `id` (canonical path) for O(1) SwiftUI diffing on large trees.
public struct FileNode: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let url: URL
    public let isDirectory: Bool
    public let isSymlink: Bool
    public let isHidden: Bool
    public let isRestricted: Bool
    public let isHardLinkDuplicate: Bool
    public let isVirtual: Bool
    public let virtualKind: VirtualNodeKind?
    public var physicalSize: Int64
    public var logicalSize: Int64
    public var fileCount: Int
    public let modificationDate: Date?
    public let category: FileCategory
    public var children: [FileNode]

    public init(
        id: String? = nil,
        name: String,
        url: URL,
        isDirectory: Bool,
        isSymlink: Bool = false,
        isHidden: Bool = false,
        isRestricted: Bool = false,
        isHardLinkDuplicate: Bool = false,
        isVirtual: Bool = false,
        virtualKind: VirtualNodeKind? = nil,
        physicalSize: Int64,
        logicalSize: Int64,
        fileCount: Int,
        modificationDate: Date? = nil,
        category: FileCategory? = nil,
        children: [FileNode] = []
    ) {
        self.id = id ?? url.path
        self.name = name
        self.url = url
        self.isDirectory = isDirectory
        self.isSymlink = isSymlink
        self.isHidden = isHidden
        self.isRestricted = isRestricted
        self.isHardLinkDuplicate = isHardLinkDuplicate
        self.isVirtual = isVirtual
        self.virtualKind = virtualKind
        self.physicalSize = physicalSize
        self.logicalSize = logicalSize
        self.fileCount = fileCount
        self.modificationDate = modificationDate
        self.category = category ?? FileCategory.classify(name: name, isDirectory: isDirectory, isVirtual: isVirtual)
        self.children = children
    }

    public static func == (lhs: FileNode, rhs: FileNode) -> Bool {
        lhs.id == rhs.id
            && lhs.physicalSize == rhs.physicalSize
            && lhs.fileCount == rhs.fileCount
            && lhs.children.count == rhs.children.count
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }

    /// Look up a descendant node by its unique `id` (path).
    public func findNode(id targetID: String) -> FileNode? {
        if id == targetID { return self }
        guard isDirectory || isVirtual else { return nil }
        for child in children {
            if targetID == child.id {
                return child
            }
            if child.isDirectory && (targetID.hasPrefix(child.id + "/") || child.id == "/") {
                if let match = child.findNode(id: targetID) {
                    return match
                }
            }
        }
        return nil
    }

    /// Return the path stack from this root down to `targetID`.
    public func pathStack(to targetID: String) -> [FileNode] {
        if id == targetID { return [self] }
        for child in children {
            if child.id == targetID {
                return [self, child]
            }
            if child.isDirectory && (targetID.hasPrefix(child.id + "/") || child.id == "/" || child.isVirtual) {
                let sub = child.pathStack(to: targetID)
                if !sub.isEmpty {
                    return [self] + sub
                }
            }
        }
        return []
    }

    /// Collect all non-virtual regular files in this subtree.
    public func flattenedFiles() -> [FileNode] {
        var result: [FileNode] = []
        collectFiles(into: &result)
        return result
    }

    private func collectFiles(into result: inout [FileNode]) {
        if isVirtual { return }
        if !isDirectory && !isSymlink {
            result.append(self)
            return
        }
        for child in children {
            child.collectFiles(into: &result)
        }
    }

    /// Search recursively for matching descendants in this subtree.
    public func search(
        query: String,
        category: FileCategory? = nil,
        minSize: Int64 = 0,
        onlyRestricted: Bool = false,
        limit: Int = 250
    ) -> [FileNode] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var matches: [FileNode] = []
        searchRecursive(
            query: trimmed,
            category: category,
            minSize: minSize,
            onlyRestricted: onlyRestricted,
            limit: limit,
            matches: &matches
        )
        return matches.sorted { $0.physicalSize > $1.physicalSize }
    }

    private func searchRecursive(
        query: String,
        category: FileCategory?,
        minSize: Int64,
        onlyRestricted: Bool,
        limit: Int,
        matches: inout [FileNode]
    ) {
        if matches.count >= limit { return }
        for child in children {
            if matches.count >= limit { return }
            let matchesQuery = query.isEmpty || child.name.lowercased().contains(query)
            let matchesCategory: Bool = {
                guard let category else { return true }
                if category == .developer && child.category == .developer { return true }
                return child.category == category
            }()
            let matchesSize = child.physicalSize >= minSize
            let matchesRestricted = !onlyRestricted || child.isRestricted

            if matchesQuery && matchesCategory && matchesSize && matchesRestricted {
                matches.append(child)
            }
            if child.isDirectory && !child.isVirtual {
                child.searchRecursive(
                    query: query,
                    category: category,
                    minSize: minSize,
                    onlyRestricted: onlyRestricted,
                    limit: limit,
                    matches: &matches
                )
            }
        }
    }

    /// Compute proportional byte totals by semantic category for the immediate subtree.
    public func categoryBreakdown() -> [(category: FileCategory, bytes: Int64)] {
        var totals: [FileCategory: Int64] = [:]
        accumulateCategories(into: &totals)
        return totals
            .map { (category: $0.key, bytes: $0.value) }
            .filter { $0.bytes > 0 }
            .sorted { $0.bytes > $1.bytes }
    }

    private func accumulateCategories(into totals: inout [FileCategory: Int64]) {
        if isVirtual {
            if virtualKind != .freeSpace {
                totals[.system, default: 0] += physicalSize
            }
            return
        }
        if !isDirectory {
            totals[category, default: 0] += physicalSize
            return
        }
        if category == .applications || category == .developer {
            totals[category, default: 0] += physicalSize
            return
        }
        for child in children {
            child.accumulateCategories(into: &totals)
        }
    }

    /// Return a new tree with all specified node IDs removed and ancestor sizes recalculated.
    public func pruning(deletedIDs: Set<String>) -> FileNode {
        if deletedIDs.isEmpty { return self }
        var updatedChildren: [FileNode] = []
        updatedChildren.reserveCapacity(children.count)

        var removedPhysical: Int64 = 0
        var removedLogical: Int64 = 0
        var removedCount = 0

        for child in children {
            if deletedIDs.contains(child.id) {
                removedPhysical += child.physicalSize
                removedLogical += child.logicalSize
                removedCount += max(1, child.fileCount)
            } else if child.isDirectory && !child.isVirtual {
                let prunedChild = child.pruning(deletedIDs: deletedIDs)
                removedPhysical += max(0, child.physicalSize - prunedChild.physicalSize)
                removedLogical += max(0, child.logicalSize - prunedChild.logicalSize)
                removedCount += max(0, child.fileCount - prunedChild.fileCount)
                updatedChildren.append(prunedChild)
            } else {
                updatedChildren.append(child)
            }
        }

        updatedChildren.sort { $0.physicalSize > $1.physicalSize }
        var copy = self
        copy.children = updatedChildren
        copy.physicalSize = max(0, physicalSize - removedPhysical)
        copy.logicalSize = max(0, logicalSize - removedLogical)
        copy.fileCount = max(0, fileCount - removedCount)
        return copy
    }
}
