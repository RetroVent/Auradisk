import AppKit
import AuraDiskCore
import DiskArbitration
import QuickLookUI

/// AppKit bridge for Quick Look previews, Finder reveal, Disk Utility, System Settings, and Eject.
@MainActor
final class QuickLookCoordinator: NSObject, @preconcurrency QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    static let shared = QuickLookCoordinator()

    private var previewURL: URL?

    func preview(url: URL) {
        previewURL = url
        guard let panel = QLPreviewPanel.shared() else { return }
        panel.dataSource = self
        panel.delegate = self
        if panel.isVisible {
            panel.reloadData()
        } else {
            panel.makeKeyAndOrderFront(nil)
        }
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        previewURL == nil ? 0 : 1
    }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        previewURL as NSURL?
    }

    static func revealInFinder(url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    static func openFullDiskAccessSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }

    static func openDiskUtility() {
        let appURL = URL(fileURLWithPath: "/System/Applications/Utilities/Disk Utility.app")
        NSWorkspace.shared.openApplication(at: appURL, configuration: NSWorkspace.OpenConfiguration())
    }

    static func ejectVolume(at url: URL) async -> Result<Void, Error> {
        await Task.detached(priority: .userInitiated) {
            do {
                try NSWorkspace.shared.unmountAndEjectDevice(at: url)
                return .success(())
            } catch {
                return .failure(error)
            }
        }.value
    }

    static func icon(for node: FileNode) -> NSImage {
        if node.isVirtual {
            let symbolName: String
            switch node.virtualKind {
            case .freeSpace: symbolName = "internaldrive"
            case .purgeableSpace: symbolName = "sparkles"
            case .snapshots, .snapshotEntry: symbolName = "clock.arrow.circlepath"
            case .hiddenSpace: symbolName = "lock.shield"
            case .smallerObjects, .none: symbolName = "square.stack.3d.up"
            }
            return NSImage(systemSymbolName: symbolName, accessibilityDescription: node.name)
                ?? NSImage(named: NSImage.folderName)
                ?? NSImage()
        }
        return NSWorkspace.shared.icon(forFile: node.url.path)
    }

    static func volumeIcon(for volume: VolumeInfo) -> NSImage {
        NSWorkspace.shared.icon(forFile: volume.mountURL.path)
    }
}
