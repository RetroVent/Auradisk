import AuraDiskCore
import SwiftUI
import UniformTypeIdentifiers

struct CollectorDockView: View {
    @ObservedObject var viewModel: WorkspaceViewModel
    @ObservedObject var collector: CollectorStore

    @State private var isExpanded = false
    @State private var isDropTargeted = false
    @State private var deletionMode: DeletionMode = .moveToTrash
    @State private var showDeleteConfirmation = false
    @State private var countdownRemaining: Int?
    @State private var countdownTask: Task<Void, Never>?

    var body: some View {
        VStack(spacing: 0) {
            if isExpanded && !collector.items.isEmpty {
                expandedDrawer
                Divider()
            }

            HStack(spacing: 14) {
                // Drop Zone / Summary Pill
                HStack(spacing: 10) {
                    ZStack {
                        Circle()
                            .fill(
                                isDropTargeted
                                    ? Color.accentColor.opacity(0.25)
                                    : (collector.items.isEmpty ? Color.primary.opacity(0.07) : Color.red.opacity(0.16))
                            )
                            .frame(width: 34, height: 34)
                        Image(systemName: collector.items.isEmpty ? "tray.and.arrow.down" : "trash.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(isDropTargeted ? Color.accentColor : (collector.items.isEmpty ? Color.secondary : Color.red))
                    }

                    if collector.items.isEmpty {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Collector Basket")
                                .font(.subheadline.weight(.semibold))
                            Text("Drag files here or click + to stage items for safe cleanup")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("\(ByteFormatters.formatCount(collector.items.count, singular: "item")) staged — \(ByteFormatters.formatBytes(collector.totalBytes))")
                                .font(.subheadline.weight(.semibold).monospacedDigit())
                            Text(deletionMode == .moveToTrash ? "Will move safely to Trash" : "Permanent deletion (irreversible)")
                                .font(.caption)
                                .foregroundStyle(deletionMode == .permanentDelete ? .red : .secondary)
                        }
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    if !collector.items.isEmpty {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.88)) {
                            isExpanded.toggle()
                        }
                    }
                }

                Spacer()

                if let remaining = countdownRemaining {
                    // 5-second safety countdown for permanent deletion
                    HStack(spacing: 10) {
                        ProgressView(value: Double(5 - remaining), total: 5.0)
                            .frame(width: 110)
                            .tint(.red)
                        Text("Deleting forever in \(remaining)s…")
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.red)
                        Button("Stop") {
                            cancelCountdown()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.secondary)
                        .controlSize(.regular)
                    }
                } else if collector.isDeleting {
                    HStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Removing staged items…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                } else if !collector.items.isEmpty {
                    Picker("Deletion Mode", selection: $deletionMode) {
                        ForEach(DeletionMode.allCases, id: \.self) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 240)

                    Button {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.88)) {
                            isExpanded.toggle()
                        }
                    } label: {
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.up")
                    }
                    .buttonStyle(.bordered)
                    .help(isExpanded ? "Collapse Collector" : "Review staged items")

                    Button("Clear") {
                        collector.clear()
                        isExpanded = false
                    }
                    .buttonStyle(.bordered)

                    Button(role: .destructive) {
                        showDeleteConfirmation = true
                    } label: {
                        Label(
                            deletionMode == .moveToTrash ? "Move to Trash" : "Delete Permanently",
                            systemImage: deletionMode == .moveToTrash ? "trash" : "flame.fill"
                        )
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(
                isDropTargeted
                    ? AnyShapeStyle(Color.accentColor.opacity(0.12))
                    : AnyShapeStyle(.ultraThinMaterial)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 0)
                    .strokeBorder(isDropTargeted ? Color.accentColor : Color.clear, lineWidth: 2)
            )
        }
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            handleDrop(providers: providers)
        }
        .confirmationDialog(
            deletionMode == .moveToTrash
                ? "Move \(collector.items.count) staged item(s) to the Trash?"
                : "Permanently delete \(collector.items.count) staged item(s)?",
            isPresented: $showDeleteConfirmation,
            titleVisibility: .visible
        ) {
            if deletionMode == .moveToTrash {
                Button("Move \(ByteFormatters.formatBytes(collector.totalBytes)) to Trash", role: .destructive) {
                    Task {
                        await viewModel.executeCollectorDeletion(mode: .moveToTrash)
                        isExpanded = false
                    }
                }
            } else {
                Button("Start 5-Second Permanent Delete", role: .destructive) {
                    startPermanentDeleteCountdown()
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(
                deletionMode == .moveToTrash
                    ? "Items totaling \(ByteFormatters.formatBytes(collector.totalBytes)) will be moved to macOS Trash and can be restored from Trash."
                    : "Items totaling \(ByteFormatters.formatBytes(collector.totalBytes)) will be permanently erased after a 5-second countdown."
            )
        }
    }

    private var expandedDrawer: some View {
        ScrollView {
            LazyVStack(spacing: 4) {
                ForEach(collector.items) { item in
                    HStack(spacing: 10) {
                        Image(nsImage: QuickLookCoordinator.icon(for: item))
                            .resizable()
                            .frame(width: 18, height: 18)

                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.name)
                                .font(.subheadline.weight(.medium))
                                .lineLimit(1)
                            Text(item.url.path)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.head)
                        }

                        Spacer()

                        Text(ByteFormatters.formatBytes(item.physicalSize))
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(.secondary)

                        Button {
                            QuickLookCoordinator.revealInFinder(url: item.url)
                        } label: {
                            Image(systemName: "magnifyingglass")
                                .font(.caption)
                        }
                        .buttonStyle(.borderless)
                        .help("Show in Finder")

                        Button {
                            collector.remove(id: item.id)
                            if collector.items.isEmpty {
                                isExpanded = false
                            }
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.borderless)
                        .help("Remove from Collector")
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 5)
                }
            }
            .padding(.vertical, 6)
        }
        .frame(maxHeight: 190)
        .background(.regularMaterial)
    }

    private func startPermanentDeleteCountdown() {
        countdownTask?.cancel()
        countdownRemaining = 5

        countdownTask = Task {
            for tick in stride(from: 4, through: 0, by: -1) {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                if tick == 0 {
                    countdownRemaining = nil
                    await viewModel.executeCollectorDeletion(mode: .permanentDelete)
                    isExpanded = false
                    return
                } else {
                    countdownRemaining = tick
                }
            }
        }
    }

    private func cancelCountdown() {
        countdownTask?.cancel()
        countdownTask = nil
        countdownRemaining = nil
        viewModel.showToast("Permanent deletion cancelled", style: .info)
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        var handled = false
        for provider in providers where provider.canLoadObject(ofClass: NSURL.self) {
            handled = true
            _ = provider.loadObject(ofClass: NSURL.self) { object, _ in
                guard let url = object as? URL else { return }
                Task { @MainActor in
                    let standardized = url.standardizedFileURL
                    if let existing = viewModel.currentScanResult?.root.findNode(id: standardized.path) {
                        viewModel.stageInCollector(existing)
                    } else {
                        let isDir = (try? standardized.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                        let size = Int64((try? standardized.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .fileSizeKey]).totalFileAllocatedSize) ?? 0)
                        let adHoc = FileNode(
                            name: standardized.lastPathComponent,
                            url: standardized,
                            isDirectory: isDir,
                            physicalSize: size,
                            logicalSize: size,
                            fileCount: isDir ? 0 : 1
                        )
                        viewModel.stageInCollector(adHoc)
                    }
                }
            }
        }
        return handled
    }
}
