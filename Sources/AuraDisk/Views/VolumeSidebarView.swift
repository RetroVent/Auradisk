import AuraDiskCore
import SwiftUI

struct VolumeSidebarView: View {
    @ObservedObject var viewModel: WorkspaceViewModel

    var body: some View {
        VStack(spacing: 0) {
            List(selection: Binding(
                get: { viewModel.selectedTargetPath },
                set: { newPath in
                    guard let newPath else { return }
                    if let vol = viewModel.volumes.first(where: { $0.mountURL.path == newPath }) {
                        viewModel.selectVolume(vol)
                    } else if let folder = viewModel.customFolders.first(where: { $0.path == newPath }) {
                        viewModel.selectCustomFolder(folder)
                    }
                }
            )) {
                Section("Disks & Volumes") {
                    ForEach(viewModel.volumes) { volume in
                        VolumeSidebarRow(
                            volume: volume,
                            isScanned: viewModel.scanResults[volume.mountURL.path] != nil,
                            isScanningThis: viewModel.isScanning && viewModel.scanningTargetPath == volume.mountURL.path,
                            onScan: { viewModel.startScan(at: volume.mountURL, volumeInfo: volume) },
                            onView: { viewModel.selectVolume(volume) },
                            onEject: volume.isEjectable ? { viewModel.ejectVolume(volume) } : nil
                        )
                        .tag(volume.mountURL.path)
                    }
                }

                if !viewModel.customFolders.isEmpty {
                    Section("Scanned Folders") {
                        ForEach(viewModel.customFolders, id: \.path) { folder in
                            FolderSidebarRow(
                                url: folder,
                                scanResult: viewModel.scanResults[folder.path],
                                isScanningThis: viewModel.isScanning && viewModel.scanningTargetPath == folder.path,
                                onScan: { viewModel.startScan(at: folder, volumeInfo: nil) },
                                onForget: { viewModel.forgetScan(path: folder.path) }
                            )
                            .tag(folder.path)
                        }
                    }
                }
            }
            .listStyle(.sidebar)

            Divider()

            // Bottom Permissions & Actions Footer
            VStack(alignment: .leading, spacing: 10) {
                Button {
                    viewModel.openFolderPicker()
                } label: {
                    Label("Scan Folder…", systemImage: "folder.badge.plus")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)

                HStack(spacing: 8) {
                    Image(systemName: viewModel.hasFullDiskAccess ? "checkmark.shield.fill" : "exclamationmark.shield.fill")
                        .foregroundStyle(viewModel.hasFullDiskAccess ? .green : .orange)
                        .font(.subheadline)

                    VStack(alignment: .leading, spacing: 1) {
                        Text(viewModel.hasFullDiskAccess ? "Full Disk Access Active" : "Limited Disk Access")
                            .font(.caption.weight(.semibold))
                        Text(viewModel.hasFullDiskAccess ? "All user folders readable" : "Click to inspect & grant access")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                .padding(8)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .contentShape(Rectangle())
                .onTapGesture {
                    viewModel.showAPFSSheet = true
                }
            }
            .padding(12)
            .background(.ultraThinMaterial)
        }
        .navigationTitle("AuraDisk")
        .toolbar {
            ToolbarItem(placement: .automatic) {
                Button {
                    viewModel.refreshVolumes()
                } label: {
                    Label("Refresh Disks", systemImage: "arrow.clockwise")
                }
                .help("Refresh mounted disks and storage capacities")
            }
        }
    }
}

private struct VolumeSidebarRow: View {
    let volume: VolumeInfo
    let isScanned: Bool
    let isScanningThis: Bool
    let onScan: () -> Void
    let onView: () -> Void
    let onEject: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(nsImage: QuickLookCoordinator.volumeIcon(for: volume))
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 26, height: 26)

                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) {
                        Text(volume.name)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        if isScanned {
                            Circle()
                                .fill(.green)
                                .frame(width: 6, height: 6)
                                .help("Scan cached")
                        }
                    }
                    Text(volume.subtitleDescription)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                if isScanningThis {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Button(isScanned ? "Rescan" : "Scan") {
                        onScan()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
            }

            // Segmented Storage Gauge (Active Used | Purgeable | Free)
            GeometryReader { geo in
                let total = max(1, Double(volume.totalCapacity))
                let activeW = geo.size.width * min(1.0, Double(volume.activeUsedBytes) / total)
                let purgeW = geo.size.width * min(1.0, Double(volume.purgeableBytes) / total)

                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.primary.opacity(0.08))
                    HStack(spacing: 0) {
                        Rectangle()
                            .fill(volume.usedFraction > 0.88 ? Color.red.gradient : Color.accentColor.gradient)
                            .frame(width: max(0, activeW))
                        if purgeW > 1 {
                            Rectangle()
                                .fill(Color.orange.opacity(0.75))
                                .frame(width: purgeW)
                        }
                    }
                    .clipShape(Capsule())
                }
            }
            .frame(height: 5)

            HStack {
                Text("\(ByteFormatters.formatBytes(volume.usedBytes)) used")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(ByteFormatters.formatBytes(volume.availableCapacity)) free")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
        .contextMenu {
            Button("Scan “\(volume.name)”") { onScan() }
            if isScanned {
                Button("View Cached Map") { onView() }
            }
            Button("Show in Finder") {
                QuickLookCoordinator.revealInFinder(url: volume.mountURL)
            }
            Button("Open Disk Utility") {
                QuickLookCoordinator.openDiskUtility()
            }
            if let onEject {
                Divider()
                Button("Eject “\(volume.name)”") { onEject() }
            }
        }
    }
}

private struct FolderSidebarRow: View {
    let url: URL
    let scanResult: ScanResult?
    let isScanningThis: Bool
    let onScan: () -> Void
    let onForget: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                .resizable()
                .frame(width: 22, height: 22)

            VStack(alignment: .leading, spacing: 1) {
                Text(url.lastPathComponent)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                if let scanResult {
                    Text(ByteFormatters.formatBytes(scanResult.root.physicalSize))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                } else {
                    Text(url.path)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 4)

            if isScanningThis {
                ProgressView()
                    .controlSize(.small)
            } else {
                Button {
                    onScan()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.caption)
                }
                .buttonStyle(.borderless)
                .help("Rescan folder")
            }
        }
        .padding(.vertical, 2)
        .contextMenu {
            Button("Rescan Folder") { onScan() }
            Button("Show in Finder") { QuickLookCoordinator.revealInFinder(url: url) }
            Divider()
            Button("Remove from Sidebar", role: .destructive) { onForget() }
        }
    }
}
