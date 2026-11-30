import CoreGraphics
import Foundation
import Testing
@testable import AuraDiskCore

@Suite("SunburstLayout Tests")
struct SunburstLayoutTests {
    @Test("Builds proportional concentric rings and folds tiny tail items into Smaller Objects")
    func buildsRingsAndSmallerObjects() {
        let bigA = FileNode(
            name: "Video.mov",
            url: URL(fileURLWithPath: "/tmp/root/Video.mov"),
            isDirectory: false,
            physicalSize: 600,
            logicalSize: 600,
            fileCount: 1
        )
        let bigB = FileNode(
            name: "Projects",
            url: URL(fileURLWithPath: "/tmp/root/Projects"),
            isDirectory: true,
            physicalSize: 390,
            logicalSize: 390,
            fileCount: 2,
            children: [
                FileNode(
                    name: "Code.swift",
                    url: URL(fileURLWithPath: "/tmp/root/Projects/Code.swift"),
                    isDirectory: false,
                    physicalSize: 390,
                    logicalSize: 390,
                    fileCount: 1
                )
            ]
        )

        let tinyItems = (0..<10).map { i in
            FileNode(
                name: "tiny_\(i).txt",
                url: URL(fileURLWithPath: "/tmp/root/tiny_\(i).txt"),
                isDirectory: false,
                physicalSize: 1,
                logicalSize: 1,
                fileCount: 1
            )
        }

        let root = FileNode(
            name: "root",
            url: URL(fileURLWithPath: "/tmp/root"),
            isDirectory: true,
            physicalSize: 1000,
            logicalSize: 1000,
            fileCount: 12,
            children: [bigA, bigB] + tinyItems
        )

        let layout = SunburstLayout.compute(
            root: root,
            maxDepth: 4,
            minSweepRadians: 0.02,
            colorMode: .hierarchy
        )

        let depth1Arcs = layout.arcs.filter { $0.depth == 1 }
        #expect(depth1Arcs.count == 3) // Video.mov, Projects, Smaller Objects…
        let smaller = depth1Arcs.first { $0.node.virtualKind == .smallerObjects }
        #expect(smaller != nil)
        #expect(smaller?.node.children.count == 10)
        #expect(smaller?.node.physicalSize == 10)

        let depth2Arcs = layout.arcs.filter { $0.depth == 2 }
        #expect(depth2Arcs.count == 1)
        #expect(depth2Arcs.first?.node.name == "Code.swift")
    }

    @Test("Polar hit testing resolves exact arc at angle and radius")
    func polarHitTesting() {
        let left = FileNode(
            name: "Left",
            url: URL(fileURLWithPath: "/tmp/r/Left"),
            isDirectory: false,
            physicalSize: 500,
            logicalSize: 500,
            fileCount: 1
        )
        let right = FileNode(
            name: "Right",
            url: URL(fileURLWithPath: "/tmp/r/Right"),
            isDirectory: false,
            physicalSize: 500,
            logicalSize: 500,
            fileCount: 1
        )
        let root = FileNode(
            name: "r",
            url: URL(fileURLWithPath: "/tmp/r"),
            isDirectory: true,
            physicalSize: 1000,
            logicalSize: 1000,
            fileCount: 2,
            children: [left, right]
        )

        let layout = SunburstLayout.compute(root: root, maxDepth: 3, minSweepRadians: 0.01, colorMode: .hierarchy)
        let center = CGPoint(x: 200, y: 200)
        let innerRadius: CGFloat = 50
        let ringWidth: CGFloat = 30

        // Center hub should return nil
        #expect(SunburstLayout.hitTest(point: center, center: center, innerRadius: innerRadius, ringWidth: ringWidth, arcs: layout.arcs) == nil)

        // Top-right quadrant (startAngle is -pi/2 clockwise, so 0 radians is right side inside first 50% arc)
        let hitRight = SunburstLayout.hitTest(
            point: CGPoint(x: 265, y: 200),
            center: center,
            innerRadius: innerRadius,
            ringWidth: ringWidth,
            arcs: layout.arcs
        )
        #expect(hitRight?.node.name == "Left")

        // Left side (-x) is in second half (pi/2 to 3pi/2)
        let hitLeft = SunburstLayout.hitTest(
            point: CGPoint(x: 135, y: 200),
            center: center,
            innerRadius: innerRadius,
            ringWidth: ringWidth,
            arcs: layout.arcs
        )
        #expect(hitLeft?.node.name == "Right")
    }
}
