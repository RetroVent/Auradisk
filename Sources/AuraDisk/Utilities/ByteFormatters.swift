import Foundation

/// Consistent human-readable byte, count, and duration formatters with tabular alignment support.
enum ByteFormatters {
    static func formatBytes(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: max(0, bytes), countStyle: .file)
    }

    static func formatCount(_ count: Int, singular: String, plural: String? = nil) -> String {
        let p = plural ?? (singular + "s")
        let formatted = NumberFormatter.localizedString(from: NSNumber(value: count), number: .decimal)
        return "\(formatted) \(count == 1 ? singular : p)"
    }

    static func formatDuration(_ seconds: TimeInterval) -> String {
        if seconds < 1.0 {
            return String(format: "%.0f ms", seconds * 1000)
        } else if seconds < 60.0 {
            return String(format: "%.2f s", seconds)
        } else {
            let mins = Int(seconds) / 60
            let secs = Int(seconds) % 60
            return "\(mins)m \(secs)s"
        }
    }

    static func formatPercent(_ fraction: Double) -> String {
        let pct = fraction * 100.0
        if pct < 0.1 && pct > 0 {
            return "<0.1%"
        }
        return String(format: "%.1f%%", pct)
    }
}
