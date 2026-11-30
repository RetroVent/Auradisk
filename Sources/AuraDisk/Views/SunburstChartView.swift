import AuraDiskCore
import SwiftUI

struct SunburstChartView: View {
    @ObservedObject var viewModel: WorkspaceViewModel
    let layout: SunburstLayout

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hoveredArc: SunburstArc?
    @State private var isHubPressed = false

    private let innerRadiusRatio: CGFloat = 0.24

    var body: some View {
        VStack(spacing: 10) {
            // Top Visualization Controls
            HStack(spacing: 12) {
                Picker("Color Mode", selection: $viewModel.colorMode) {
                    ForEach(SunburstColorMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 240)

                Spacer()

                if viewModel.currentVolume != nil && viewModel.navigationStack.count <= 1 {
                    Toggle("Show Free Space", isOn: $viewModel.includeFreeSpace)
                        .toggleStyle(.checkbox)
                        .font(.caption)
                }

                Toggle("Show Hidden", isOn: $viewModel.showHiddenFiles)
                    .toggleStyle(.checkbox)
                    .font(.caption)
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)

            // Sunburst Canvas + Center Hub + Floating Inspector
            GeometryReader { geo in
                let side = min(geo.size.width, geo.size.height) - 24
                let radius = max(120, side * 0.5)
                let innerRadius = radius * innerRadiusRatio
                let rings = max(3, min(5, layout.maxDepthPresent))
                let ringWidth = (radius - innerRadius) / CGFloat(rings)
                let center = CGPoint(x: geo.size.width * 0.5, y: geo.size.height * 0.5)

                ZStack {
                    Canvas(rendersAsynchronously: false) { context, size in
                        let c = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
                        let activeHoverID = hoveredArc?.node.id ?? viewModel.hoveredNodeID
                        let separatorColor = colorScheme == .dark
                            ? Color.black.opacity(0.45)
                            : Color.white.opacity(0.82)

                        for arc in layout.arcs {
                            let r0 = innerRadius + CGFloat(arc.depth - 1) * ringWidth
                            let r1 = r0 + ringWidth - 1.5
                            guard r1 > r0 else { continue }

                            var path = Path()
                            path.addArc(
                                center: c,
                                radius: r1,
                                startAngle: .radians(arc.startAngle),
                                endAngle: .radians(arc.endAngle),
                                clockwise: false
                            )
                            path.addArc(
                                center: c,
                                radius: r0,
                                startAngle: .radians(arc.endAngle),
                                endAngle: .radians(arc.startAngle),
                                clockwise: true
                            )
                            path.closeSubpath()

                            let isHovered = activeHoverID == arc.node.id
                            let isAnyHovered = activeHoverID != nil
                            let baseColor = Color(
                                red: arc.color.red,
                                green: arc.color.green,
                                blue: arc.color.blue,
                                opacity: arc.color.alpha
                            )
                            let displayOpacity: Double = if isHovered {
                                1.0
                            } else if isAnyHovered {
                                0.52
                            } else {
                                0.94
                            }

                            context.fill(path, with: .color(baseColor.opacity(displayOpacity)))
                            context.stroke(
                                path,
                                with: .color(isHovered ? Color.primary.opacity(0.85) : separatorColor),
                                lineWidth: isHovered ? 2.0 : 1.1
                            )

                            // Draw crisp label inside wide segments (depth 1-2)
                            if arc.depth <= 2 && arc.sweepAngle >= 0.30 && r1 - r0 >= 22 {
                                let midRadius = (r0 + r1) * 0.5
                                let labelPoint = CGPoint(
                                    x: c.x + CGFloat(cos(arc.midAngle)) * midRadius,
                                    y: c.y + CGFloat(sin(arc.midAngle)) * midRadius
                                )
                                let maxChars = arc.sweepAngle > 0.65 ? 14 : 9
                                let label = truncateLabel(arc.node.name, limit: maxChars)
                                let text = Text(label)
                                    .font(.system(size: arc.depth == 1 ? 11 : 10, weight: .semibold))
                                    .foregroundStyle(Color.white.opacity(0.95))
                                context.draw(text, at: labelPoint, anchor: .center)
                            }
                        }
                    }
                    .contentShape(Rectangle())
                    .onContinuousHover { phase in
                        switch phase {
                        case .active(let pt):
                            let hit = SunburstLayout.hitTest(
                                point: pt,
                                center: center,
                                innerRadius: innerRadius,
                                ringWidth: ringWidth,
                                arcs: layout.arcs
                            )
                            if hoveredArc?.id != hit?.id {
                                hoveredArc = hit
                                viewModel.hoveredNodeID = hit?.node.id
                            }
                        case .ended:
                            hoveredArc = nil
                            viewModel.hoveredNodeID = nil
                        }
                    }
                    .gesture(
                        SpatialTapGesture()
                            .onEnded { value in
                                guard let hit = SunburstLayout.hitTest(
                                    point: value.location,
                                    center: center,
                                    innerRadius: innerRadius,
                                    ringWidth: ringWidth,
                                    arcs: layout.arcs
                                ) else {
                                    return
                                }
                                handleArcTap(hit)
                            }
                    )
                    .animation(
                        reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.88),
                        value: layout.root.id
                    )

                    // Center Interactive Hub
                    centerHub(diameter: innerRadius * 1.92)
                        .position(center)

                    // Floating Hover HUD
                    if let activeNode = hoveredNodeForHUD {
                        hoverInspectorCard(node: activeNode)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                            .padding(14)
                            .allowsHitTesting(false)
                            .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .bottomLeading)))
                    }

                    // Selected Leaf Quick-Action Pill
                    if let selectedID = viewModel.selectedNodeID,
                       let selected = viewModel.currentNode?.children.first(where: { $0.id == selectedID }),
                       !selected.isVirtual {
                        selectedActionPill(node: selected)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                            .padding(14)
                            .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .bottomTrailing)))
                    }
                }
            }
            .padding(.bottom, 6)
        }
    }

    @ViewBuilder
    private func selectedActionPill(node: FileNode) -> some View {
        HStack(spacing: 8) {
            Text(node.name)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .frame(maxWidth: 140, alignment: .leading)

            Button {
                QuickLookCoordinator.shared.preview(url: node.url)
            } label: {
                Image(systemName: "eye")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help("Quick Look")

            Button {
                viewModel.stageInCollector(node)
            } label: {
                Label("Stage", systemImage: "plus.circle.fill")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .help("Stage in Collector")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(Color.primary.opacity(0.1), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
    }

    private var hoveredNodeForHUD: FileNode? {
        if let hoveredArc {
            return hoveredArc.node
        }
        if let id = viewModel.hoveredNodeID {
            return layout.arcs.first(where: { $0.node.id == id })?.node
        }
        return nil
    }

    @ViewBuilder
    private func centerHub(diameter: CGFloat) -> some View {
        let canGoUp = viewModel.navigationStack.count > 1
        Button {
            if canGoUp {
                withAnimation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.88)) {
                    viewModel.navigateUp()
                }
            }
        } label: {
            ZStack {
                Circle()
                    .fill(.regularMaterial)
                    .shadow(color: .black.opacity(0.14), radius: 10, y: 3)
                    .overlay(
                        Circle()
                            .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
                    )

                VStack(spacing: 3) {
                    if canGoUp {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.secondary)
                    } else {
                        Image(nsImage: QuickLookCoordinator.icon(for: layout.root))
                            .resizable()
                            .frame(width: 24, height: 24)
                    }

                    Text(layout.root.name)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                        .truncationMode(.middle)
                        .padding(.horizontal, 10)

                    Text(ByteFormatters.formatBytes(layout.root.physicalSize))
                        .font(.system(size: 14, weight: .bold, design: .rounded).monospacedDigit())
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                        .padding(.horizontal, 8)

                    if layout.root.fileCount > 0 {
                        Text(ByteFormatters.formatCount(layout.root.fileCount, singular: "file"))
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(8)
            }
            .frame(width: diameter, height: diameter)
            .scaleEffect(isHubPressed ? 0.96 : 1.0)
        }
        .buttonStyle(.plain)
        .help(canGoUp ? "Go up to parent folder (⌘↑)" : layout.root.name)
        .onLongPressGesture(minimumDuration: 0, pressing: { pressing in
            withAnimation(.easeOut(duration: 0.12)) {
                isHubPressed = pressing
            }
        }, perform: {})
    }

    @ViewBuilder
    private func hoverInspectorCard(node: FileNode) -> some View {
        let pct = layout.totalBytes > 0 ? Double(node.physicalSize) / Double(layout.totalBytes) : 0
        HStack(spacing: 10) {
            Image(nsImage: QuickLookCoordinator.icon(for: node))
                .resizable()
                .frame(width: 28, height: 28)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(node.name)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Text(node.category.rawValue)
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(.quaternary, in: Capsule())
                }
                HStack(spacing: 8) {
                    Text(ByteFormatters.formatBytes(node.physicalSize))
                        .font(.caption.weight(.bold).monospacedDigit())
                    Text("• \(ByteFormatters.formatPercent(pct))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    if node.isDirectory && !node.children.isEmpty {
                        Text("• Click to open")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.1), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
    }

    private func handleArcTap(_ arc: SunburstArc) {
        if arc.node.isDirectory && !arc.node.children.isEmpty {
            withAnimation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.88)) {
                viewModel.drillDown(to: arc.node)
            }
        } else {
            viewModel.selectedNodeID = arc.node.id
        }
    }

    private func truncateLabel(_ text: String, limit: Int) -> String {
        guard text.count > limit else { return text }
        let prefixCount = max(3, limit - 1)
        return String(text.prefix(prefixCount)) + "…"
    }
}
