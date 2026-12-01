import AppKit
import AuraDiskCore
import Foundation
import SwiftUI
import UniformTypeIdentifiers

enum BrowserFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case large = "100 MB+"
    case developer = "Dev & Caches"
    case media = "Media"
    case archives = "Archives"
    case restricted = "Restricted"

    var id: String { rawValue }
}

struct ToastBanner: Identifiable, Equatable {
    enum Style {
        case info
        case success
        case warning
    }

    let id = UUID()
    let message: String
    let style: Style
}

@MainActor
final class WorkspaceViewModel: ObservableObject {
    @Published var volumes: [VolumeInfo] = []
    @Published var customFolders: [URL] = []
    @Published var scanResults: [String: ScanResult] = [:]
    @Published var selectedTargetPath: String?

    @Published var isScanning = false
    @Published var scanningTargetPath: String?
    @Published var scanProgress: ScanProgress?
    @Published var scanErrorMessage: String?

    @Published var navigationStack: [FileNode] = []
    @Published var hoveredNodeID: String?
    @Published var selectedNodeID: String?

    @Published var colorMode: SunburstColorMode = .hierarchy
    @Published var includeFreeSpace = false
    @Published var showHiddenFiles = true
    @Published var searchQuery = ""
    @Published var activeFilter: BrowserFilter = .all

    @Published var duplicateGroups: [DuplicateGroup] = []
    @Published var isScanningDuplicates = false
    @Published var duplicateProgress: (Int, Int) = (0, 0)
    @Published var showDuplicatesSheet = false
    @Published var showAPFSSheet = false
    @Published var hasFullDiskAccess = true
    @Published var toast: ToastBanner?

    let collector = CollectorStore()

    private let scanner = DiskScanner()
    private let duplicateDetector = DuplicateDetector()
    private var scanTask: Task<Void, Never>?
    private var duplicateTask: Task<Void, Never>?
    private var toastDismissTask: Task<Void, Never>?

    init() {
        refreshVolumes()
    }

    var currentScanResult: ScanResult? {
        guard let selectedTargetPath else { return nil }
        return scanResults[selectedTargetPath]
    }

    var currentVolume: VolumeInfo? {
        guard let selectedTargetPath else { return nil }
        return volumes.first { $0.mountURL.path == selectedTargetPath }
    }

    var currentNode: FileNode? {
        navigationStack.last ?? currentScanResult?.root
    }

    var currentFreeSpaceBytes: Int64 {
        guard includeFreeSpace,
              navigationStack.count <= 1,
              let vol = currentVolume else {
            return 0
        }
        return vol.availableCapacity
    }

    var currentSunburstLayout: SunburstLayout? {
        guard let node = currentNode else { return nil }
        return SunburstLayout.compute(
            root: node,
            freeSpaceBytes: currentFreeSpaceBytes,
            maxDepth: 5,
            minSweepRadians: 0.014,
            colorMode: colorMode
        )
    }

    var filteredChildren: [FileNode] {
        guard let currentNode else { return [] }
        let trimmedQuery = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)

        let baseItems: [FileNode]
        if !trimmedQuery.isEmpty || activeFilter != .all {
            let category: FileCategory? = switch activeFilter {
            case .developer: .developer
            case .media: .media
            case .archives: .archives
            default: nil
            }
            let minSize: Int64 = activeFilter == .large ? 100 * 1024 * 1024 : 0
            let onlyRestricted = activeFilter == .restricted
            baseItems = currentNode.search(
                query: trimmedQuery,
                category: category,
                minSize: minSize,
                onlyRestricted: onlyRestricted,
                limit: 300
            )
        } else {
            baseItems = currentNode.children
        }

        if showHiddenFiles {
            return baseItems
        }
        return baseItems.filter { !$0.isHidden || $0.isVirtual }
    }

    func refreshVolumes() {
        volumes = SpecialSpaceAnalyzer.discoverVolumes()
        hasFullDiskAccess = SpecialSpaceAnalyzer.hasFullDiskAccess()
        if selectedTargetPath == nil, let first = volumes.first {
            selectedTargetPath = first.mountURL.path
        }
    }

    func selectVolume(_ volume: VolumeInfo) {
        selectedTargetPath = volume.mountURL.path
        if let existing = scanResults[volume.mountURL.path] {
            navigationStack = [existing.root]
            selectedNodeID = nil
            hoveredNodeID = nil
        } else {
            navigationStack = []
        }
    }

    func selectCustomFolder(_ url: URL) {
        let standardized = url.standardizedFileURL
        if !customFolders.contains(standardized) && !volumes.contains(where: { $0.mountURL == standardized }) {
            customFolders.insert(standardized, at: 0)
        }
        selectedTargetPath = standardized.path
        if let existing = scanResults[standardized.path] {
            navigationStack = [existing.root]
        } else {
            startScan(at: standardized, volumeInfo: nil)
        }
    }

    func openFolderPicker() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Scan Folder"
        panel.message = "Choose a folder or external drive to analyze its disk usage."
        if panel.runModal() == .OK, let url = panel.url {
            selectCustomFolder(url)
        }
    }

    func startScan(at url: URL, volumeInfo: VolumeInfo?) {
        scanTask?.cancel()
        let path = url.standardizedFileURL.path
        selectedTargetPath = path
        isScanning = true
        scanningTargetPath = path
        scanErrorMessage = nil
        scanProgress = ScanProgress(
            filesScanned: 0,
            directoriesScanned: 0,
            bytesScanned: 0,
            currentPath: path,
            elapsedTime: 0,
            restrictedCount: 0
        )

        let effectiveVolume = volumeInfo ?? volumes.first(where: { $0.mountURL.path == path })

        scanTask = Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await scanner.scan(
                    url: url,
                    volumeInfo: effectiveVolume,
                    includeSpecialItems: effectiveVolume != nil
                ) { [weak self] progress in
                    Task { @MainActor [weak self] in
                        self?.scanProgress = progress
                    }
                }

                guard !Task.isCancelled else { return }
                scanResults[path] = result
                hasFullDiskAccess = result.hasFullDiskAccess
                if selectedTargetPath == path {
                    navigationStack = [result.root]
                    selectedNodeID = nil
                    hoveredNodeID = nil
                    searchQuery = ""
                    activeFilter = .all
                }
                isScanning = false
                scanningTargetPath = nil
                showToast(
                    "Scanned \(ByteFormatters.formatCount(result.totalFilesScanned, singular: "file")) in \(ByteFormatters.formatDuration(result.elapsedTime))",
                    style: .success
                )
            } catch is CancellationError {
                isScanning = false
                scanningTargetPath = nil
                showToast("Scan cancelled", style: .info)
            } catch {
                isScanning = false
                scanningTargetPath = nil
                scanErrorMessage = error.localizedDescription
                showToast("Scan failed: \(error.localizedDescription)", style: .warning)
            }
        }
    }

    func rescanCurrentTarget() {
        guard let selectedTargetPath else { return }
        let url = URL(fileURLWithPath: selectedTargetPath)
        startScan(at: url, volumeInfo: currentVolume)
    }

    func cancelScan() {
        scanTask?.cancel()
        isScanning = false
        scanningTargetPath = nil
    }

    func forgetScan(path: String) {
        scanResults.removeValue(forKey: path)
        customFolders.removeAll { $0.path == path }
        if selectedTargetPath == path {
            navigationStack = []
            selectedTargetPath = volumes.first?.mountURL.path
            if let next = selectedTargetPath, let cached = scanResults[next] {
                navigationStack = [cached.root]
            }
        }
    }

    // MARK: - Navigation

    func drillDown(to node: FileNode) {
        guard node.isDirectory, !node.children.isEmpty else {
            selectedNodeID = node.id
            return
        }
        searchQuery = ""
        activeFilter = .all
        hoveredNodeID = nil
        selectedNodeID = nil
        navigationStack.append(node)
    }

    func navigateUp() {
        guard navigationStack.count > 1 else { return }
        navigationStack.removeLast()
        hoveredNodeID = nil
        selectedNodeID = nil
    }

    func navigateToBreadcrumb(index: Int) {
        guard index >= 0, index < navigationStack.count else { return }
        navigationStack = Array(navigationStack.prefix(index + 1))
        hoveredNodeID = nil
        selectedNodeID = nil
    }

    // MARK: - Collector & Deletion

    func stageInCollector(_ node: FileNode) {
        let readOnly = currentVolume?.isReadOnly ?? false
        let result = collector.add(node, onReadOnlyVolume: readOnly)
        switch result {
        case .added:
            showToast("Added “\(node.name)” to Collector", style: .info)
        case .addedReplacingChildren:
            showToast("Added “\(node.name)” (replaced nested items)", style: .info)
        case .alreadyCollected:
            showToast("“\(node.name)” is already in Collector", style: .info)
        case .alreadyCoveredByParent:
            showToast("Parent folder of “\(node.name)” is already in Collector", style: .info)
        case .blocked(let reason):
            showToast(reason, style: .warning)
        }
    }

    func executeCollectorDeletion(mode: DeletionMode) async {
        let outcome = await collector.deleteAll(mode: mode)
        if !outcome.deletedIDs.isEmpty, let targetPath = selectedTargetPath, var existing = scanResults[targetPath] {
            let prunedRoot = existing.root.pruning(deletedIDs: outcome.deletedIDs)
            existing = ScanResult(
                root: prunedRoot,
                volumeInfo: existing.volumeInfo,
                elapsedTime: existing.elapsedTime,
                totalFilesScanned: prunedRoot.fileCount,
                totalDirectoriesScanned: existing.totalDirectoriesScanned,
                restrictedPaths: existing.restrictedPaths,
                snapshots: existing.snapshots,
                hasFullDiskAccess: existing.hasFullDiskAccess,
                scanDate: existing.scanDate
            )
            scanResults[targetPath] = existing
            rebuildNavigationStack(from: prunedRoot)
        }

        refreshVolumes()

        if outcome.failures.isEmpty {
            showToast("Freed \(ByteFormatters.formatBytes(outcome.freedBytes)) on disk", style: .success)
        } else {
            let firstErr = outcome.failures.first?.reason ?? "Permission error"
            showToast("Deleted \(outcome.deletedIDs.count) items; \(outcome.failures.count) failed (\(firstErr))", style: .warning)
        }
    }

    private func rebuildNavigationStack(from prunedRoot: FileNode) {
        guard let lastID = navigationStack.last?.id else {
            navigationStack = [prunedRoot]
            return
        }
        let rebuilt = prunedRoot.pathStack(to: lastID)
        navigationStack = rebuilt.isEmpty ? [prunedRoot] : rebuilt
    }

    // MARK: - Duplicate Detection

    func runDuplicateDetection() {
        guard let targetRoot = currentNode ?? currentScanResult?.root else { return }
        duplicateTask?.cancel()
        duplicateGroups = []
        isScanningDuplicates = true
        showDuplicatesSheet = true

        duplicateTask = Task { [weak self] in
            guard let self else { return }
            do {
                let groups = try await duplicateDetector.findDuplicates(
                    in: targetRoot,
                    minFileSize: 512 * 1024
                ) { [weak self] done, total in
                    Task { @MainActor [weak self] in
                        self?.duplicateProgress = (done, total)
                    }
                }
                guard !Task.isCancelled else { return }
                duplicateGroups = groups
                isScanningDuplicates = false
            } catch {
                isScanningDuplicates = false
            }
        }
    }

    func stageDuplicates(keepNewest: Bool) {
        var addedCount = 0
        for group in duplicateGroups where group.files.count > 1 {
            let sorted = group.files.sorted {
                let d0 = $0.modificationDate ?? .distantPast
                let d1 = $1.modificationDate ?? .distantPast
                return keepNewest ? (d0 > d1) : (d0 < d1)
            }
            let readOnly = currentVolume?.isReadOnly ?? false
            for duplicate in sorted.dropFirst() {
                let addResult = collector.add(duplicate, onReadOnlyVolume: readOnly)
                if addResult == .added || addResult == .addedReplacingChildren {
                    addedCount += 1
                }
            }
        }
        showDuplicatesSheet = false
        showToast("Staged \(addedCount) duplicate files in Collector", style: .success)
    }

    // MARK: - Export

    func exportReport(format: UTType) {
        guard let root = currentScanResult?.root else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [format]
        panel.nameFieldStringValue = "\(root.name)-AuraDisk-Report.\(format == .json ? "json" : "csv")"

        if panel.runModal() == .OK, let dest = panel.url {
            do {
                if format == .json {
                    let data = try ExportService.exportJSON(root: root)
                    try data.write(to: dest)
                } else {
                    let csv = ExportService.exportCSV(root: root)
                    try csv.write(to: dest, atomically: true, encoding: .utf8)
                }
                showToast("Exported report to \(dest.lastPathComponent)", style: .success)
            } catch {
                showToast("Export failed: \(error.localizedDescription)", style: .warning)
            }
        }
    }

    func ejectVolume(_ volume: VolumeInfo) {
        Task {
            let result = await QuickLookCoordinator.ejectVolume(at: volume.mountURL)
            switch result {
            case .success:
                forgetScan(path: volume.mountURL.path)
                refreshVolumes()
                showToast("Ejected “\(volume.name)”", style: .success)
            case .failure(let err):
                showToast("Could not eject “\(volume.name)”: \(err.localizedDescription)", style: .warning)
            }
        }
    }

    func handleDroppedURLs(_ urls: [URL]) -> Bool {
        guard let url = urls.first else { return false }
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
            selectCustomFolder(url)
            return true
        }
        return false
    }

    func showToast(_ message: String, style: ToastBanner.Style) {
        toastDismissTask?.cancel()
        withAnimation(.spring(response: 0.3, dampingFraction: 0.88)) {
            toast = ToastBanner(message: message, style: style)
        }
        toastDismissTask = Task {
            try? await Task.sleep(for: .seconds(3.5))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) {
                toast = nil
            }
        }
    }
}
