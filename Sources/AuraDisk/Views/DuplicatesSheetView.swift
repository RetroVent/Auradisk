import AuraDiskCore
import SwiftUI

struct DuplicatesSheetView: View {
    @ObservedObject var viewModel: WorkspaceViewModel
    @Environment(\.dismiss) private var dismiss

    var totalWastedBytes: Int64 {
        viewModel.duplicateGroups.reduce(0) { $0 + $1.wastedBytes }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Duplicate File Inspector")
                        .font(.title3.weight(.semibold))
                    if viewModel.isScanningDuplicates {
                        Text("Comparing file sizes, 4 KB boundary hashes, and SHA-256 checksums…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("\(viewModel.duplicateGroups.count) duplicate groups • \(ByteFormatters.formatBytes(totalWastedBytes)) reclaimable")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button("Close") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(16)

            Divider()

            if viewModel.isScanningDuplicates {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("Scanning candidate files (\(viewModel.duplicateProgress.0)/\(max(1, viewModel.duplicateProgress.1)))…")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if viewModel.duplicateGroups.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.largeTitle)
                        .foregroundStyle(.green)
                    Text("No Duplicate Files Found")
                        .font(.headline)
                    Text("No exact byte-for-byte duplicates (512 KB+) were detected in this folder.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(viewModel.duplicateGroups) { group in
                        Section {
                            ForEach(group.files) { file in
                                HStack(spacing: 10) {
                                    Image(nsImage: QuickLookCoordinator.icon(for: file))
                                        .resizable()
                                        .frame(width: 18, height: 18)

                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(file.name)
                                            .font(.subheadline.weight(.medium))
                                        Text(file.url.path)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                            .truncationMode(.head)
                                    }

                                    Spacer()

                                    if let date = file.modificationDate {
                                        Text(date, style: .date)
                                            .font(.caption2)
                                            .foregroundStyle(.tertiary)
                                    }

                                    Button("Quick Look") {
                                        QuickLookCoordinator.shared.preview(url: file.url)
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.mini)

                                    Button("Stage") {
                                        viewModel.stageInCollector(file)
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.mini)
                                }
                            }
                        } header: {
                            HStack {
                                Text("\(group.files.count) identical copies • \(ByteFormatters.formatBytes(group.fileSize)) each")
                                Spacer()
                                Text("Wasted: \(ByteFormatters.formatBytes(group.wastedBytes))")
                                    .foregroundStyle(.orange)
                            }
                            .font(.caption.weight(.semibold).monospacedDigit())
                        }
                    }
                }

                Divider()

                HStack {
                    Text("One copy is always preserved automatically when staging.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Stage Duplicates (Keep Oldest)") {
                        viewModel.stageDuplicates(keepNewest: false)
                    }
                    .buttonStyle(.bordered)

                    Button("Stage Duplicates (Keep Newest)") {
                        viewModel.stageDuplicates(keepNewest: true)
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(14)
            }
        }
        .frame(width: 700, height: 480)
    }
}
