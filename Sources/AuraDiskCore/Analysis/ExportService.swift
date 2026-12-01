import Foundation

/// Exports scanned directory trees as CSV or JSON reports.
public enum ExportService {
    public static func exportCSV(root: FileNode, maxDepth: Int = 4) -> String {
        var lines: [String] = ["Path,Name,Type,Category,PhysicalBytes,LogicalBytes,FileCount,Modified"]
        let isoFormatter = ISO8601DateFormatter()
        appendCSVRows(node: root, depth: 0, maxDepth: maxDepth, isoFormatter: isoFormatter, lines: &lines)
        return lines.joined(separator: "\n")
    }

    private static func appendCSVRows(
        node: FileNode,
        depth: Int,
        maxDepth: Int,
        isoFormatter: ISO8601DateFormatter,
        lines: inout [String]
    ) {
        if node.isVirtual { return }
        let typeLabel = node.isDirectory ? "Folder" : (node.isSymlink ? "Symlink" : "File")
        let modified = node.modificationDate.map { isoFormatter.string(from: $0) } ?? ""
        let row = [
            escapeCSV(node.url.path),
            escapeCSV(node.name),
            typeLabel,
            escapeCSV(node.category.rawValue),
            String(node.physicalSize),
            String(node.logicalSize),
            String(node.fileCount),
            modified
        ].joined(separator: ",")
        lines.append(row)

        guard node.isDirectory, depth < maxDepth else { return }
        for child in node.children {
            appendCSVRows(node: child, depth: depth + 1, maxDepth: maxDepth, isoFormatter: isoFormatter, lines: &lines)
        }
    }

    private static func escapeCSV(_ value: String) -> String {
        // Neutralize spreadsheet formula prefixes (CWE-1236) on string fields.
        let sanitized: String
        if let first = value.first, first == "=" || first == "+" || first == "-" || first == "@" || first == "\t" || first == "\r" {
            sanitized = "'" + value
        } else {
            sanitized = value
        }

        if sanitized.contains(",") || sanitized.contains("\"") || sanitized.contains("\n") || sanitized.contains("\r") {
            return "\"" + sanitized.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return sanitized
    }

    public struct JSONSummaryNode: Codable, Sendable {
        public let name: String
        public let path: String
        public let isDirectory: Bool
        public let category: String
        public let physicalSize: Int64
        public let logicalSize: Int64
        public let fileCount: Int
        public let children: [JSONSummaryNode]
    }

    public static func exportJSON(root: FileNode, maxDepth: Int = 3) throws -> Data {
        let dto = makeSummaryNode(from: root, depth: 0, maxDepth: maxDepth)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(dto)
    }

    private static func makeSummaryNode(from node: FileNode, depth: Int, maxDepth: Int) -> JSONSummaryNode {
        let mappedChildren: [JSONSummaryNode]
        if node.isDirectory && depth < maxDepth {
            mappedChildren = node.children
                .filter { !$0.isVirtual }
                .map { makeSummaryNode(from: $0, depth: depth + 1, maxDepth: maxDepth) }
        } else {
            mappedChildren = []
        }

        return JSONSummaryNode(
            name: node.name,
            path: node.url.path,
            isDirectory: node.isDirectory,
            category: node.category.rawValue,
            physicalSize: node.physicalSize,
            logicalSize: node.logicalSize,
            fileCount: node.fileCount,
            children: mappedChildren
        )
    }
}
