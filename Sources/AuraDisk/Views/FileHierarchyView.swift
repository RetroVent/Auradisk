import AuraDiskCore
import SwiftUI

struct FileHierarchyView: View {
    @ObservedObject var viewModel: WorkspaceViewModel
    @FocusState private var isSearchFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            // Breadcrumb Path Bar
            breadcrumbBar
            Divider()

            // Search + Filter Pills
            filterToolbar
            Divider()

            // Category Distribution Mini-Bar
            if let current = viewModel.currentNode {
                categoryBreakdownBar(for: current)
                Divider()
            }

            // File & Folder List
            let rows = viewModel.filteredChildren
            if rows.isEmpty {
                emptyState
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(rows) { node in
                            FileRowView(
                                node: node,
                                parentBytes: max(1, viewModel.currentNode?.physicalSize ?? 1),
                                arcColor: colorForNode(node),
                                isSelected: viewModel.selectedNodeID == node.id,
                                isHovered: viewModel.hoveredNodeID == node.id,
                                isCollected: viewModel.collector.contains(id: node.id),
                                onSelect: { viewModel.selectedNodeID = node.id },
                                onDrillDown: { viewModel.drillDown(to: node) },
                                onCollect: { viewModel.stageInCollector(node) },
                                onQuickLook: {
                                    if !node.isVirtual {
                                        QuickLookCoordinator.shared.preview(url: node.url)
                                    }
                                },
                                onReveal: {
                                    if !node.isVirtual {
                                        QuickLookCoordinator.revealInFinder(url: node.url)
                                    }
                                }
                            )
                            .onHover { inside in
                                viewModel.hoveredNodeID = inside ? node.id : nil
                            }
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                }
            }
        }
    }

    private var breadcrumbBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(Array(viewModel.navigationStack.enumerated()), id: \.element.id) { index, node in
                    if index > 0 {
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    Button {
                        viewModel.navigateToBreadcrumb(index: index)
                    } label: {
                        HStack(spacing: 4) {
                            Image(nsImage: QuickLookCoordinator.icon(for: node))
                                .resizable()
                                .frame(width: 14, height: 14)
                            Text(node.name)
                                .font(.caption.weight(index == viewModel.navigationStack.count - 1 ? .semibold : .regular))
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(
                            index == viewModel.navigationStack.count - 1
                                ? Color.accentColor.opacity(0.14)
                                : Color.clear,
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
        }
    }

    private var filterToolbar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .font(.caption)
                TextField("Search files & folders in current view…", text: $viewModel.searchQuery)
                    .textFieldStyle(.plain)
                    .font(.subheadline)
                    .focused($isSearchFocused)
                if !viewModel.searchQuery.isEmpty {
                    Button {
                        viewModel.searchQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(.quaternary.opacity(0.55), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(BrowserFilter.allCases) { filter in
                        Button {
                            viewModel.activeFilter = filter
                        } label: {
                            Text(filter.rawValue)
                                .font(.caption.weight(viewModel.activeFilter == filter ? .semibold : .regular))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(
                                    viewModel.activeFilter == filter
                                        ? Color.accentColor
                                        : Color.primary.opacity(0.07),
                                    in: Capsule()
                                )
                                .foregroundStyle(viewModel.activeFilter == filter ? .white : .primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private func categoryBreakdownBar(for node: FileNode) -> some View {
        let breakdown = node.categoryBreakdown()
        let total = max(1, breakdown.reduce(Int64(0)) { $0 + $1.bytes })

        VStack(alignment: .leading, spacing: 5) {
            GeometryReader { geo in
                HStack(spacing: 1.5) {
                    ForEach(breakdown, id: \.category) { entry in
                        let width = geo.size.width * (Double(entry.bytes) / Double(total))
                        let c = RGBAColor.forCategory(entry.category, depth: 1)
                        Rectangle()
                            .fill(Color(red: c.red, green: c.green, blue: c.blue))
                            .frame(width: max(2, width))
                            .help("\(entry.category.rawValue): \(ByteFormatters.formatBytes(entry.bytes))")
                    }
                }
                .clipShape(Capsule())
            }
            .frame(height: 6)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(breakdown.prefix(5), id: \.category) { entry in
                        let c = RGBAColor.forCategory(entry.category, depth: 1)
                        HStack(spacing: 4) {
                            Circle()
                                .fill(Color(red: c.red, green: c.green, blue: c.blue))
                                .frame(width: 7, height: 7)
                            Text("\(entry.category.rawValue) \(ByteFormatters.formatBytes(entry.bytes))")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "tray")
                .font(.title2)
                .foregroundStyle(.tertiary)
            Text(viewModel.searchQuery.isEmpty ? "This folder is empty" : "No matching files found")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
            if !viewModel.searchQuery.isEmpty || viewModel.activeFilter != .all {
                Button("Clear Filters") {
                    viewModel.searchQuery = ""
                    viewModel.activeFilter = .all
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func colorForNode(_ node: FileNode) -> Color {
        if let arc = viewModel.currentSunburstLayout?.arcs.first(where: { $0.node.id == node.id }) {
            return Color(red: arc.color.red, green: arc.color.green, blue: arc.color.blue, opacity: arc.color.alpha)
        }
        let c = RGBAColor.forCategory(node.category, depth: 1)
        return Color(red: c.red, green: c.green, blue: c.blue)
    }
}

private struct FileRowView: View {
    let node: FileNode
    let parentBytes: Int64
    let arcColor: Color
    let isSelected: Bool
    let isHovered: Bool
    let isCollected: Bool
    let onSelect: () -> Void
    let onDrillDown: () -> Void
    let onCollect: () -> Void
    let onQuickLook: () -> Void
    let onReveal: () -> Void

    var body: some View {
        let fraction = parentBytes > 0 ? min(1.0, Double(node.physicalSize) / Double(parentBytes)) : 0

        HStack(spacing: 9) {
            Circle()
                .fill(arcColor)
                .frame(width: 9, height: 9)

            Image(nsImage: QuickLookCoordinator.icon(for: node))
                .resizable()
                .interpolation(.high)
                .frame(width: 20, height: 20)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(node.name)
                        .font(.subheadline.weight(node.isDirectory ? .medium : .regular))
                        .lineLimit(1)
                        .truncationMode(.middle)

                    if node.isRestricted {
                        Image(systemName: "lock.fill")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                            .help("Restricted permissions — grant Full Disk Access to scan")
                    }
                    if node.isHardLinkDuplicate {
                        Text("Hard link")
                            .font(.system(size: 9, weight: .semibold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(.quaternary, in: Capsule())
                    }
                    if isCollected {
                        Text("Staged")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.red)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.red.opacity(0.12), in: Capsule())
                    }
                }

                // Inline size bar
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.primary.opacity(0.06))
                        Capsule()
                            .fill(arcColor.opacity(0.82))
                            .frame(width: max(2, geo.size.width * fraction))
                    }
                }
                .frame(height: 3)
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 1) {
                Text(ByteFormatters.formatBytes(node.physicalSize))
                    .font(.subheadline.weight(.medium).monospacedDigit())
                Text(ByteFormatters.formatPercent(fraction))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .frame(minWidth: 74, alignment: .trailing)

            HStack(spacing: 4) {
                if !node.isVirtual {
                    Button(action: onCollect) {
                        Image(systemName: isCollected ? "checkmark.circle.fill" : "plus.circle")
                            .foregroundStyle(isCollected ? Color.red : Color.secondary)
                    }
                    .buttonStyle(.borderless)
                    .help(isCollected ? "Already in Collector" : "Stage in Collector")

                    Button(action: onQuickLook) {
                        Image(systemName: "eye")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                    .help("Quick Look (Space)")
                }

                if node.isDirectory && !node.children.isEmpty {
                    Button(action: onDrillDown) {
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.borderless)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(
                    isSelected
                        ? Color.accentColor.opacity(0.16)
                        : (isHovered ? Color.primary.opacity(0.06) : Color.clear)
                )
        )
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            if node.isDirectory && !node.children.isEmpty {
                onDrillDown()
            } else if !node.isVirtual {
                onQuickLook()
            }
        }
        .onTapGesture {
            onSelect()
        }
        .onDrag {
            guard !node.isVirtual else { return NSItemProvider() }
            return NSItemProvider(object: node.url as NSURL)
        }
        .contextMenu {
            if node.isDirectory && !node.children.isEmpty {
                Button("Open Folder") { onDrillDown() }
            }
            if !node.isVirtual {
                Button("Stage in Collector") { onCollect() }
                Button("Quick Look") { onQuickLook() }
                Button("Show in Finder") { onReveal() }
                Divider()
                Button("Copy Path") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(node.url.path, forType: .string)
                }
            }
        }
    }
}
