import AuraDiskCore
import SwiftUI
import UniformTypeIdentifiers

struct MainWorkspaceView: View {
    @ObservedObject var viewModel: WorkspaceViewModel
    @State private var isWindowDropTargeted = false

    var body: some View {
        NavigationSplitView {
            VolumeSidebarView(viewModel: viewModel)
                .navigationSplitViewColumnWidth(min: 240, ideal: 270, max: 320)
        } detail: {
            ZStack(alignment: .top) {
                VStack(spacing: 0) {
                    if viewModel.isScanning {
                        scanningView
                    } else if let layout = viewModel.currentSunburstLayout {
                        HSplitView {
                            SunburstChartView(viewModel: viewModel, layout: layout)
                                .frame(minWidth: 360, idealWidth: 480)
                            FileHierarchyView(viewModel: viewModel)
                                .frame(minWidth: 340, idealWidth: 440)
                        }
                    } else {
                        welcomeHeroView
                    }

                    Divider()

                    CollectorDockView(viewModel: viewModel, collector: viewModel.collector)
                }

                // Floating Toast Feedback Banner
                if let toast = viewModel.toast {
                    HStack(spacing: 8) {
                        Image(systemName: iconName(for: toast.style))
                            .foregroundStyle(iconColor(for: toast.style))
                        Text(toast.message)
                            .font(.subheadline.weight(.medium))
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay(
                        Capsule()
                            .strokeBorder(Color.primary.opacity(0.1), lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(0.14), radius: 10, y: 4)
                    .padding(.top, 12)
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .onDrop(of: [.fileURL], isTargeted: $isWindowDropTargeted) { providers in
                handleWindowDrop(providers: providers)
            }
            .overlay {
                if isWindowDropTargeted {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [8]))
                        .background(Color.accentColor.opacity(0.08))
                        .padding(12)
                        .overlay {
                            VStack(spacing: 8) {
                                Image(systemName: "folder.badge.plus")
                                    .font(.system(size: 38))
                                    .foregroundStyle(Color.accentColor)
                                Text("Drop folder to scan with AuraDisk")
                                    .font(.headline)
                            }
                            .padding(20)
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
                        }
                        .allowsHitTesting(false)
                }
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if viewModel.currentScanResult != nil && !viewModel.isScanning {
                    Button {
                        viewModel.navigateUp()
                    } label: {
                        Label("Up", systemImage: "arrow.up")
                    }
                    .disabled(viewModel.navigationStack.count <= 1)
                    .help("Go to parent folder (⌘↑)")

                    Button {
                        viewModel.rescanCurrentTarget()
                    } label: {
                        Label("Rescan", systemImage: "arrow.clockwise")
                    }
                    .help("Rescan current target (⌘R)")

                    Button {
                        viewModel.runDuplicateDetection()
                    } label: {
                        Label("Duplicates", systemImage: "doc.on.doc")
                    }
                    .help("Find exact duplicate files in current view")

                    Menu {
                        Button("Export CSV Report…") {
                            viewModel.exportReport(format: .commaSeparatedText)
                        }
                        Button("Export JSON Summary…") {
                            viewModel.exportReport(format: .json)
                        }
                    } label: {
                        Label("Export", systemImage: "square.and.arrow.up")
                    }
                    .help("Export scan results")
                }

                Button {
                    viewModel.showAPFSSheet = true
                } label: {
                    Label("APFS & Access", systemImage: viewModel.hasFullDiskAccess ? "shield.checkered" : "exclamationmark.shield")
                }
                .help("Inspect APFS Snapshots, Purgeable Space & Full Disk Access")
            }
        }
        .sheet(isPresented: $viewModel.showDuplicatesSheet) {
            DuplicatesSheetView(viewModel: viewModel)
        }
        .sheet(isPresented: $viewModel.showAPFSSheet) {
            FullDiskAccessSheetView(viewModel: viewModel)
        }
    }

    private var welcomeHeroView: some View {
        VStack(spacing: 22) {
            Spacer()

            ZStack {
                Circle()
                    .fill(
                        AngularGradient(
                            colors: [.blue, .cyan, .mint, .orange, .pink, .purple, .blue],
                            center: .center
                        )
                    )
                    .frame(width: 96, height: 96)
                    .mask(
                        Circle()
                            .strokeBorder(lineWidth: 22)
                    )
                    .shadow(color: .accentColor.opacity(0.25), radius: 16, y: 6)

                Image(systemName: "internaldrive.fill")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(.primary)
            }

            VStack(spacing: 6) {
                Text("Analyze Your Disk Space")
                    .font(.system(size: 24, weight: .bold))
                Text("Select a volume from the sidebar, choose a folder, or drop any directory here.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 420)
            }

            HStack(spacing: 12) {
                if let primary = viewModel.volumes.first {
                    Button {
                        viewModel.startScan(at: primary.mountURL, volumeInfo: primary)
                    } label: {
                        Label("Scan “\(primary.name)”", systemImage: "magnifyingglass.circle.fill")
                            .padding(.horizontal, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }

                Button {
                    viewModel.openFolderPicker()
                } label: {
                    Label("Scan Folder…", systemImage: "folder")
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }

            if let err = viewModel.scanErrorMessage {
                Text(err)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .padding(.top, 4)
            }

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(32)
    }

    private var scanningView: some View {
        VStack(spacing: 18) {
            Spacer()

            ProgressView()
                .scaleEffect(1.3)
                .padding(.bottom, 6)

            Text("Scanning Storage…")
                .font(.title2.weight(.semibold))

            if let p = viewModel.scanProgress {
                VStack(spacing: 8) {
                    HStack(spacing: 24) {
                        statPill(label: "Scanned", value: ByteFormatters.formatBytes(p.bytesScanned))
                        statPill(label: "Files", value: NumberFormatter.localizedString(from: NSNumber(value: p.filesScanned), number: .decimal))
                        statPill(label: "Speed", value: "\(Int(p.filesPerSecond).formatted()) files/s")
                        statPill(label: "Elapsed", value: ByteFormatters.formatDuration(p.elapsedTime))
                    }

                    Text(p.currentPath)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: 520)
                        .padding(.top, 4)
                }
            }

            Button("Cancel Scan", role: .cancel) {
                viewModel.cancelScan()
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)
            .padding(.top, 4)

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(32)
    }

    private func statPill(label: String, value: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.headline.monospacedDigit())
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
    }

    private func iconName(for style: ToastBanner.Style) -> String {
        switch style {
        case .info: "info.circle.fill"
        case .success: "checkmark.circle.fill"
        case .warning: "exclamationmark.triangle.fill"
        }
    }

    private func iconColor(for style: ToastBanner.Style) -> Color {
        switch style {
        case .info: .accentColor
        case .success: .green
        case .warning: .orange
        }
    }

    private func handleWindowDrop(providers: [NSItemProvider]) -> Bool {
        var didAccept = false
        for provider in providers where provider.canLoadObject(ofClass: NSURL.self) {
            didAccept = true
            _ = provider.loadObject(ofClass: NSURL.self) { object, _ in
                guard let url = object as? URL else { return }
                Task { @MainActor in
                    _ = viewModel.handleDroppedURLs([url])
                }
            }
        }
        return didAccept
    }
}
