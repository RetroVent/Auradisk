import AppKit
import AuraDiskCore
import SwiftUI

struct FullDiskAccessSheetView: View {
    @ObservedObject var viewModel: WorkspaceViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var copiedScript = false

    var body: some View {
        let scan = viewModel.currentScanResult
        let volume = viewModel.currentVolume
        let snapshots = scan?.snapshots ?? []
        let restricted = scan?.restrictedPaths ?? []

        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("APFS, Snapshots & Disk Access")
                        .font(.title3.weight(.semibold))
                    Text("Inspect macOS purgeable space, local APFS snapshots, and protected folder permissions.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Close") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(16)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // Full Disk Access Card
                    GroupBox {
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: viewModel.hasFullDiskAccess ? "checkmark.shield.fill" : "exclamationmark.shield.fill")
                                .font(.title2)
                                .foregroundStyle(viewModel.hasFullDiskAccess ? .green : .orange)

                            VStack(alignment: .leading, spacing: 6) {
                                Text(viewModel.hasFullDiskAccess ? "Full Disk Access Granted" : "Full Disk Access Not Granted")
                                    .font(.headline)
                                Text(
                                    viewModel.hasFullDiskAccess
                                        ? "AuraDisk can inspect protected user containers (Mail, Messages, Safari, Time Machine metadata)."
                                        : "macOS TCC restricts folders like Mail, Messages, Safari, and other user directories. Open System Settings ▸ Privacy & Security ▸ Full Disk Access, add AuraDisk, then rescan."
                                )
                                .font(.subheadline)
                                .foregroundStyle(.secondary)

                                HStack(spacing: 10) {
                                    Button("Open Full Disk Access Settings") {
                                        QuickLookCoordinator.openFullDiskAccessSettings()
                                    }
                                    .buttonStyle(.borderedProminent)

                                    Button("Re-check Access") {
                                        viewModel.refreshVolumes()
                                    }
                                    .buttonStyle(.bordered)
                                }
                                .padding(.top, 2)
                            }
                            Spacer()
                        }
                        .padding(6)
                    } label: {
                        Label("Permissions", systemImage: "lock.shield")
                    }

                    // APFS & Purgeable Space Card
                    if let volume {
                        GroupBox {
                            VStack(alignment: .leading, spacing: 8) {
                                LabeledContent("Volume Format", value: volume.fileSystemFormat)
                                LabeledContent("Total Capacity", value: ByteFormatters.formatBytes(volume.totalCapacity))
                                LabeledContent("Used on Disk", value: ByteFormatters.formatBytes(volume.usedBytes))
                                LabeledContent("Purgeable Space", value: ByteFormatters.formatBytes(volume.purgeableBytes))
                                LabeledContent("Truly Free Space", value: ByteFormatters.formatBytes(volume.availableCapacity))
                                Text("macOS automatically reclaims purgeable caches and local snapshots when apps request disk space.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .padding(.top, 2)
                            }
                            .padding(6)
                        } label: {
                            Label("APFS Storage Metrics (\(volume.name))", systemImage: "internaldrive")
                        }
                    }

                    // APFS Local Snapshots
                    GroupBox {
                        VStack(alignment: .leading, spacing: 10) {
                            if snapshots.isEmpty {
                                Text("No APFS local snapshots detected on the selected volume.")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            } else {
                                ForEach(snapshots) { snap in
                                    HStack {
                                        Image(systemName: "clock.arrow.circlepath")
                                            .foregroundStyle(.purple)
                                        Text(snap.name)
                                            .font(.caption.monospaced())
                                            .lineLimit(1)
                                        Spacer()
                                        if snap.isTimeMachine {
                                            Text("Time Machine")
                                                .font(.caption2)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(.quaternary, in: Capsule())
                                        }
                                    }
                                }

                                Divider()

                                Text("Safe Terminal Cleanup Script (requires admin confirmation in Terminal):")
                                    .font(.caption.weight(.semibold))
                                let script = SpecialSpaceAnalyzer.snapshotDeletionScript(for: snapshots)
                                Text(script)
                                    .font(.caption.monospaced())
                                    .textSelection(.enabled)
                                    .padding(8)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))

                                Button(copiedScript ? "Copied to Clipboard" : "Copy Script to Clipboard") {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(script, forType: .string)
                                    copiedScript = true
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                        .padding(6)
                    } label: {
                        Label("APFS Local Snapshots (\(snapshots.count))", systemImage: "camera.aperture")
                    }

                    // Restricted Paths encountered during scan
                    if !restricted.isEmpty {
                        GroupBox {
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(restricted.prefix(40), id: \.self) { path in
                                    Text(path)
                                        .font(.caption.monospaced())
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                                if restricted.count > 40 {
                                    Text("…and \(restricted.count - 40) more protected folders")
                                        .font(.caption)
                                        .foregroundStyle(.tertiary)
                                }
                            }
                            .padding(6)
                        } label: {
                            Label("Restricted Folders Skipped (\(restricted.count))", systemImage: "folder.badge.questionmark")
                        }
                    }
                }
                .padding(16)
            }
        }
        .frame(width: 620, height: 540)
    }
}
