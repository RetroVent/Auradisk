import CoreGraphics
import Foundation

/// Color assignment strategy for the sunburst chart.
public enum SunburstColorMode: String, CaseIterable, Sendable, Identifiable {
    case hierarchy = "Hierarchy Hue"
    case category = "File Category"

    public var id: String { rawValue }
}

/// RGBA color representation independent of SwiftUI/AppKit so `AuraDiskCore` stays UI-agnostic.
public struct RGBAColor: Hashable, Sendable {
    public let red: Double
    public let green: Double
    public let blue: Double
    public let alpha: Double

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1.0) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    /// Create an RGB color from HSB values (all 0.0...1.0).
    public static func hsb(hue: Double, saturation: Double, brightness: Double, alpha: Double = 1.0) -> RGBAColor {
        let h = ((hue.truncatingRemainder(dividingBy: 1.0)) + 1.0).truncatingRemainder(dividingBy: 1.0) * 6.0
        let s = max(0, min(1, saturation))
        let v = max(0, min(1, brightness))

        let i = Int(floor(h))
        let f = h - Double(i)
        let p = v * (1.0 - s)
        let q = v * (1.0 - s * f)
        let t = v * (1.0 - s * (1.0 - f))

        let (r, g, b): (Double, Double, Double) = switch i % 6 {
        case 0: (v, t, p)
        case 1: (q, v, p)
        case 2: (p, v, t)
        case 3: (p, q, v)
        case 4: (t, p, v)
        default: (v, p, q)
        }
        return RGBAColor(red: r, green: g, blue: b, alpha: alpha)
    }

    public static func forCategory(_ category: FileCategory, depth: Int) -> RGBAColor {
        let baseHue: Double
        let baseSat: Double
        let baseBri: Double

        switch category {
        case .applications:
            baseHue = 0.58; baseSat = 0.72; baseBri = 0.90
        case .media:
            baseHue = 0.92; baseSat = 0.74; baseBri = 0.92
        case .archives:
            baseHue = 0.09; baseSat = 0.78; baseBri = 0.94
        case .developer:
            baseHue = 0.45; baseSat = 0.68; baseBri = 0.84
        case .documents:
            baseHue = 0.74; baseSat = 0.62; baseBri = 0.88
        case .system:
            baseHue = 0.55; baseSat = 0.16; baseBri = 0.62
        case .folder:
            baseHue = 0.56; baseSat = 0.58; baseBri = 0.85
        case .other:
            baseHue = 0.14; baseSat = 0.45; baseBri = 0.80
        }

        let depthScale = max(0.0, Double(depth - 1))
        return .hsb(
            hue: baseHue,
            saturation: max(0.28, baseSat - depthScale * 0.07),
            brightness: min(0.96, baseBri + depthScale * 0.03)
        )
    }
}

/// A single rendered wedge in the concentric sunburst diagram.
public struct SunburstArc: Identifiable, Hashable, Sendable {
    public let id: String
    public let node: FileNode
    public let depth: Int
    public let startAngle: Double
    public let endAngle: Double
    public let fractionOfRoot: Double
    public let color: RGBAColor

    public var sweepAngle: Double { endAngle - startAngle }
    public var midAngle: Double { (startAngle + endAngle) * 0.5 }
}

/// Complete computed geometry for a sunburst chart rooted at a given `FileNode`.
public struct SunburstLayout: Sendable {
    public let root: FileNode
    public let totalBytes: Int64
    public let arcs: [SunburstArc]
    public let maxDepthPresent: Int

    /// Curated warm-to-cool harmonious palette for top-level slices.
    private static let branchHues: [Double] = [
        0.58, // Sapphire Blue
        0.94, // Coral Rose
        0.08, // Warm Amber
        0.44, // Emerald Mint
        0.75, // Violet Iris
        0.13, // Marigold
        0.51, // Cyan Teal
        0.84, // Magenta
        0.30  // Lime Leaf
    ]

    public static func compute(
        root: FileNode,
        freeSpaceBytes: Int64 = 0,
        maxDepth: Int = 5,
        minSweepRadians: Double = 0.015,
        colorMode: SunburstColorMode = .hierarchy
    ) -> SunburstLayout {
        let usedBytes = max(0, root.physicalSize)
        let effectiveTotal = usedBytes + max(0, freeSpaceBytes)
        guard effectiveTotal > 0 else {
            return SunburstLayout(root: root, totalBytes: 0, arcs: [], maxDepthPresent: 0)
        }

        var childrenToRender = root.children.filter { $0.physicalSize > 0 }
        if freeSpaceBytes > 0 {
            let freeNode = FileNode(
                id: "__virtual__free__\(root.id)",
                name: "Free Space",
                url: root.url,
                isDirectory: false,
                isVirtual: true,
                virtualKind: .freeSpace,
                physicalSize: freeSpaceBytes,
                logicalSize: freeSpaceBytes,
                fileCount: 0,
                category: .system
            )
            childrenToRender.append(freeNode)
        }

        var arcs: [SunburstArc] = []
        var maxObservedDepth = 0

        layoutRing(
            nodes: childrenToRender,
            parentID: root.id,
            parentPathName: root.name,
            depth: 1,
            maxDepth: maxDepth,
            startAngle: -.pi / 2.0,
            totalSweep: 2.0 * .pi,
            parentBytes: effectiveTotal,
            rootBytes: effectiveTotal,
            branchHue: nil,
            colorMode: colorMode,
            minSweepRadians: minSweepRadians,
            arcs: &arcs,
            maxObservedDepth: &maxObservedDepth
        )

        return SunburstLayout(
            root: root,
            totalBytes: effectiveTotal,
            arcs: arcs,
            maxDepthPresent: maxObservedDepth
        )
    }

    private static func layoutRing(
        nodes: [FileNode],
        parentID: String,
        parentPathName: String,
        depth: Int,
        maxDepth: Int,
        startAngle: Double,
        totalSweep: Double,
        parentBytes: Int64,
        rootBytes: Int64,
        branchHue: Double?,
        colorMode: SunburstColorMode,
        minSweepRadians: Double,
        arcs: inout [SunburstArc],
        maxObservedDepth: inout Int
    ) {
        guard depth <= maxDepth, parentBytes > 0, !nodes.isEmpty else { return }

        var majorNodes: [FileNode] = []
        var minorNodes: [FileNode] = []

        for node in nodes where node.physicalSize > 0 {
            let sweep = totalSweep * (Double(node.physicalSize) / Double(parentBytes))
            if sweep >= minSweepRadians || majorNodes.isEmpty {
                majorNodes.append(node)
            } else {
                minorNodes.append(node)
            }
        }

        var renderList = majorNodes
        if minorNodes.count == 1, let single = minorNodes.first {
            let sweep = totalSweep * (Double(single.physicalSize) / Double(parentBytes))
            if sweep >= minSweepRadians * 0.4 {
                renderList.append(single)
                minorNodes.removeAll()
            }
        }

        if !minorNodes.isEmpty {
            let combinedPhysical = minorNodes.reduce(Int64(0)) { $0 + $1.physicalSize }
            let combinedLogical = minorNodes.reduce(Int64(0)) { $0 + $1.logicalSize }
            let combinedCount = minorNodes.reduce(0) { $0 + max(1, $1.fileCount) }
            let combinedSweep = totalSweep * (Double(combinedPhysical) / Double(parentBytes))
            if combinedSweep >= minSweepRadians * 0.35 {
                let groupedNode = FileNode(
                    id: "__virtual__smaller__\(parentID)__d\(depth)",
                    name: "Smaller Objects (\(minorNodes.count))",
                    url: nodes.first?.url.deletingLastPathComponent() ?? URL(fileURLWithPath: "/"),
                    isDirectory: true,
                    isVirtual: true,
                    virtualKind: .smallerObjects,
                    physicalSize: combinedPhysical,
                    logicalSize: combinedLogical,
                    fileCount: combinedCount,
                    category: .other,
                    children: minorNodes
                )
                renderList.append(groupedNode)
            }
        }

        let childrenSum = renderList.reduce(Int64(0)) { $0 + $1.physicalSize }
        let safeParentBytes = max(parentBytes, childrenSum)
        let safeRootBytes = max(rootBytes, childrenSum)

        var currentAngle = startAngle
        for (index, node) in renderList.enumerated() {
            let proportion = Double(node.physicalSize) / Double(safeParentBytes)
            let sweep = totalSweep * proportion
            let endAngle = currentAngle + sweep
            guard sweep > 0.001 else {
                currentAngle = endAngle
                continue
            }

            maxObservedDepth = max(maxObservedDepth, depth)

            let assignedHue: Double
            if let branchHue {
                // Gently shift hue for sibling differentiation at deeper rings
                let jitter = (Double(index % 5) - 2.0) * 0.012
                assignedHue = branchHue + jitter
            } else {
                assignedHue = branchHues[index % branchHues.count]
            }

            let color = resolveColor(
                node: node,
                depth: depth,
                branchHue: assignedHue,
                colorMode: colorMode
            )

            let arc = SunburstArc(
                id: "\(node.id)#d\(depth)",
                node: node,
                depth: depth,
                startAngle: currentAngle,
                endAngle: endAngle,
                fractionOfRoot: Double(node.physicalSize) / Double(safeRootBytes),
                color: color
            )
            arcs.append(arc)

            if node.isDirectory && !node.isVirtual && !node.children.isEmpty && sweep >= minSweepRadians * 1.4 {
                layoutRing(
                    nodes: node.children,
                    parentID: node.id,
                    parentPathName: node.name,
                    depth: depth + 1,
                    maxDepth: maxDepth,
                    startAngle: currentAngle,
                    totalSweep: sweep,
                    parentBytes: node.physicalSize,
                    rootBytes: safeRootBytes,
                    branchHue: assignedHue,
                    colorMode: colorMode,
                    minSweepRadians: minSweepRadians,
                    arcs: &arcs,
                    maxObservedDepth: &maxObservedDepth
                )
            }

            currentAngle = endAngle
        }
    }

    private static func resolveColor(
        node: FileNode,
        depth: Int,
        branchHue: Double,
        colorMode: SunburstColorMode
    ) -> RGBAColor {
        if node.isVirtual {
            switch node.virtualKind {
            case .freeSpace:
                return RGBAColor(red: 0.45, green: 0.48, blue: 0.54, alpha: 0.25)
            case .purgeableSpace:
                return .hsb(hue: 0.11, saturation: 0.55, brightness: 0.78, alpha: 0.85)
            case .snapshots, .snapshotEntry:
                return .hsb(hue: 0.78, saturation: 0.48, brightness: 0.76, alpha: 0.88)
            case .hiddenSpace:
                return .hsb(hue: 0.58, saturation: 0.20, brightness: 0.55, alpha: 0.85)
            case .smallerObjects, .none:
                return .hsb(hue: branchHue, saturation: 0.30, brightness: 0.68, alpha: 0.85)
            }
        }

        if colorMode == .category {
            return RGBAColor.forCategory(node.category, depth: depth)
        }

        let depthStep = Double(depth - 1)
        return .hsb(
            hue: branchHue,
            saturation: max(0.32, 0.78 - depthStep * 0.09),
            brightness: min(0.95, 0.84 + depthStep * 0.03)
        )
    }

    /// Hit-test a 2D point in the chart's coordinate space against computed `arcs`.
    public static func hitTest(
        point: CGPoint,
        center: CGPoint,
        innerRadius: CGFloat,
        ringWidth: CGFloat,
        arcs: [SunburstArc]
    ) -> SunburstArc? {
        let dx = Double(point.x - center.x)
        let dy = Double(point.y - center.y)
        let distance = hypot(dx, dy)
        guard distance >= Double(innerRadius), ringWidth > 0 else { return nil }

        let targetDepth = Int(floor((distance - Double(innerRadius)) / Double(ringWidth))) + 1
        var angle = atan2(dy, dx)
        // Normalize angle into [-pi/2, 3*pi/2) to match startAngle = -pi/2 clockwise sweep
        if angle < -.pi / 2.0 {
            angle += 2.0 * .pi
        }

        return arcs.first { arc in
            arc.depth == targetDepth && angle >= arc.startAngle && angle <= arc.endAngle
        }
    }
}
