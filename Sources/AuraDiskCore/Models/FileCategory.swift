import Foundation

/// Semantic categories for files and folders, enabling instant visual filtering
/// and color-coded storage insights beyond raw folder hierarchy.
public enum FileCategory: String, CaseIterable, Codable, Sendable, Identifiable {
    case applications = "Applications"
    case media = "Media"
    case archives = "Archives & Images"
    case developer = "Developer & Caches"
    case documents = "Documents"
    case system = "System & Virtual"
    case folder = "Folders"
    case other = "Other"

    public var id: String { rawValue }

    /// Infer a semantic category from filename/extension and path context.
    public static func classify(name: String, isDirectory: Bool, isVirtual: Bool = false) -> FileCategory {
        if isVirtual {
            return .system
        }

        let lowerName = name.lowercased()
        let ext = (lowerName as NSString).pathExtension

        if isDirectory {
            if ext == "app" || ext == "framework" || ext == "bundle" || ext == "appex" {
                return .applications
            }
            if devDirectoryNames.contains(lowerName) {
                return .developer
            }
            return .folder
        }

        if appExtensions.contains(ext) { return .applications }
        if mediaExtensions.contains(ext) { return .media }
        if archiveExtensions.contains(ext) { return .archives }
        if developerExtensions.contains(ext) { return .developer }
        if documentExtensions.contains(ext) { return .documents }
        return .other
    }

    private static let devDirectoryNames: Set<String> = [
        "node_modules", ".build", "deriveddata", "pods", "target", ".git",
        ".gradle", ".cargo", "venv", ".venv", "__pycache__", "caches", "cache",
        "coresimulator", "archives", ".npm", ".cache"
    ]

    private static let appExtensions: Set<String> = [
        "app", "pkg", "ipa", "apk", "exe", "dylib", "so", "framework", "kext"
    ]

    private static let mediaExtensions: Set<String> = [
        "mp4", "mov", "mkv", "avi", "m4v", "webm", "wmv", "flv", "prores",
        "mp3", "wav", "flac", "aac", "m4a", "ogg", "aiff", "opus",
        "jpg", "jpeg", "png", "heic", "raw", "cr2", "nef", "arw", "dng",
        "tiff", "tif", "gif", "webp", "svg", "psd", "ai", "fig", "sketch"
    ]

    private static let archiveExtensions: Set<String> = [
        "zip", "tar", "gz", "tgz", "bz2", "xz", "7z", "rar", "zst",
        "dmg", "iso", "img", "sparseimage", "sparsebundle", "vmdk", "qcow2", "ova"
    ]

    private static let developerExtensions: Set<String> = [
        "swift", "c", "cpp", "h", "hpp", "m", "mm", "rs", "go", "py", "js", "ts",
        "tsx", "jsx", "java", "kt", "rb", "php", "sh", "zsh", "json", "yaml",
        "yml", "toml", "xml", "sql", "sqlite", "db", "o", "a", "pcm", "dSYM",
        "swiftmodule", "wasm", "pyc", "class", "jar", "log"
    ]

    private static let documentExtensions: Set<String> = [
        "pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "pages", "numbers",
        "key", "txt", "md", "rtf", "csv", "tsv", "epub", "mobi", "odt"
    ]
}
