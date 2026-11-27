import SwiftUI
import UIKit
import simd

struct FocusDiePlayback {
    private let track: DieTrack
    private let markings: simd_quatf
    let startedAt = CACurrentMediaTime()

    init(face: Int, alternate: Bool) {
        track = alternate ? .crossTable : .downTable
        markings = DiceMesh.orientation(for: face, upward: track.topNormal)
    }

    private static let flight = 0.64
    private static let launchSpeed = 0.125
    private static let launchAcceleration = (1 - launchSpeed) / flight
    private static let distanceDuringFlight = flight * (1 + launchSpeed) / 2
    private static let flightExtension = flight - distanceDuringFlight
    private static let spinAxis = simd_normalize(SIMD3<Float>(0.30, 1, 0.22))
    private static let slowAt = 0.70
    private static let ramp = 0.32
    private static let landingSpeed = 0.625
    private static let deceleration = (1 - landingSpeed) / ramp
    private static let distanceDuringRamp = ramp * (1 + landingSpeed) / 2
    private static let stillBeat = 0.38

    var elapsed: Double { CACurrentMediaTime() - startedAt }
    var duration: Double { Self.playbackTime(track.end) + Self.stillBeat }
    var impacts: [Double] { track.impacts.map(Self.playbackTime) }

    fileprivate func pose(at elapsed: Double) -> DiePose {
        let raw = track.pose(at: Self.simulatedTime(elapsed))
        let flightProgress = Float(min(1, max(0, elapsed / Self.flight)))
        let phase = flightProgress * flightProgress * (3 - 2 * flightProgress)
        let spin = simd_quatf(angle: phase * 4 * .pi, axis: Self.spinAxis)
        let anticipation = SIMD3<Float>(0.72 * (1 - phase), 0, 0.21 * sin(.pi * phase))

        let sinceImpact = elapsed - Self.playbackTime(track.impacts[0])
        let squash = pulse(sinceImpact, center: 0.025, radius: 0.058)
        let stretch = pulse(sinceImpact, center: 0.11, radius: 0.067)
        return DiePose(position: raw.position + anticipation, orientation: spin * raw.orientation * markings,
                       heightScale: 1 - 0.23 * squash + 0.14 * stretch,
                       streak: sin(.pi * phase) * 0.72)
    }

    private func pulse(_ value: Double, center: Double, radius: Double) -> Float {
        let t = max(0, 1 - abs(value - center) / radius)
        return Float(t * t * (3 - 2 * t))
    }

    private static func simulatedTime(_ playbackTime: Double) -> Double {
        if playbackTime < flight {
            return playbackTime * (launchSpeed + launchAcceleration * playbackTime / 2)
        }
        let base = playbackTime - flightExtension
        let after = base - slowAt
        if after <= 0 { return base }
        if after < ramp { return slowAt + after * (1 - deceleration * after / 2) }
        return slowAt + distanceDuringRamp + (after - ramp) * landingSpeed
    }

    private static func playbackTime(_ simulatedTime: Double) -> Double {
        if simulatedTime < distanceDuringFlight {
            return 2 * simulatedTime / (launchSpeed + sqrt(launchSpeed * launchSpeed + 2 * launchAcceleration * simulatedTime))
        }
        let after = simulatedTime - slowAt
        if after <= 0 { return simulatedTime + flightExtension }
        if after < distanceDuringRamp {
            return slowAt + flightExtension + 2 * after / (1 + sqrt(1 - 2 * deceleration * after))
        }
        return slowAt + flightExtension + ramp + (after - distanceDuringRamp) / landingSpeed
    }
}

struct FocusRollStage: View, Animatable {
    let playback: FocusDiePlayback
    let destination: CGPoint
    var comparisonProgress: CGFloat
    let settled: Bool

    var animatableData: CGFloat {
        get { comparisonProgress }
        set { comparisonProgress = newValue }
    }

    var body: some View {
        TimelineView(.animation(paused: settled)) { _ in
            let pose = playback.pose(at: settled ? playback.duration : playback.elapsed)
            Canvas { context, size in
                DiceMesh.draw(pose, in: context, size: size, destination: destination,
                              comparisonProgress: comparisonProgress)
            }
        }
        .accessibilityHidden(true)
        .task(id: playback.startedAt) {
            let firstHit = UIImpactFeedbackGenerator(style: .rigid)
            let taps = UIImpactFeedbackGenerator(style: .soft)
            firstHit.prepare()
            taps.prepare()
            for (index, time) in playback.impacts.enumerated() {
                do { try await Task.sleep(for: .seconds(max(0, time - playback.elapsed))) }
                catch { return }
                guard UIApplication.shared.applicationState == .active else { continue }
                guard playback.elapsed - time < 0.09 else { continue }
                if index == 0 { firstHit.impactOccurred(intensity: 0.8) }
                else { taps.impactOccurred(intensity: max(0.22, 0.56 - 0.1 * Double(index))) }
            }
        }
    }
}

struct FocusDieFace: View {
    let number: Int
    let highlighted: Bool
    let angle: Angle

    var body: some View {
        let shadowMargin: CGFloat = 12
        Canvas { context, size in
            let dieSize = CGSize(width: max(0, size.width - shadowMargin * 2),
                                 height: max(0, size.height - shadowMargin * 2))
            var tabletop = context
            tabletop.translateBy(x: shadowMargin, y: shadowMargin)
            DiceMesh.drawResting(face: number, angle: angle, highlighted: highlighted, in: tabletop, size: dieSize)
        }
        .padding(-shadowMargin)
        .accessibilityHidden(true)
    }
}

private struct DiePose {
    // The third component stores the gap to the table from the simulation.
    let position: SIMD3<Float>
    let orientation: simd_quatf
    var heightScale: Float = 1
    var streak: Float = 0
}

private struct DieTrack {
    let samples: [DiePose]
    let topNormal: SIMD3<Float>
    let impacts: [Double]
    private static let sampleRate: Double = 40

    var end: Double { Double(samples.count - 1) / Self.sampleRate }

    init(poses: String, topNormal: SIMD3<Float>, impacts: [Double]) {
        self.topNormal = topNormal
        self.impacts = impacts
        samples = poses.split(separator: "\n").map { row in
            let values = row.split(separator: " ").compactMap { Float($0) }
            return DiePose(position: SIMD3(values[0], values[1], values[2]),
                           orientation: simd_normalize(simd_quatf(vector: SIMD4(values[3], values[4], values[5], values[6]))))
        }
    }

    func pose(at time: Double) -> DiePose {
        let sample = max(0, min(time * Self.sampleRate, Double(samples.count - 1)))
        let lower = Int(sample)
        let a = samples[lower]
        let b = samples[min(lower + 1, samples.count - 1)]
        let fraction = Float(sample - Double(lower))
        return DiePose(position: a.position + (b.position - a.position) * fraction,
                       orientation: simd_slerp(a.orientation, b.orientation, fraction))
    }
}

private enum DiceMesh {
    private typealias Point = SIMD3<Float>

    private struct Facet {
        let points: [Point]
        let normal: Point
        var pips: [[Point]] = []
    }

    // Opposite faces total seven. Every marking lives on its own physical face.
    private static let faceNormals: [Point] = [
        SIMD3(0, 0, 1), SIMD3(0, 1, 0), SIMD3(1, 0, 0),
        SIMD3(-1, 0, 0), SIMD3(0, -1, 0), SIMD3(0, 0, -1)
    ]
    private static let pips = [
        [4], [0, 8], [0, 4, 8], [0, 2, 6, 8], [0, 2, 4, 6, 8], [0, 2, 3, 5, 6, 8]
    ]
    private static let viewDirection = simd_normalize(Point(0, -0.72, 1))
    private static let viewUp = Point(0, viewDirection.z, -viewDirection.y)
    // Light is behind the left edge, casting consistently toward the near right.
    private static let sceneLight = simd_normalize(Point(-0.60, 0.33, 1))
    private static let shadowInk = Color(red: 0.29, green: 0.16, blue: 0.06)
    private static let bevelInset: Float = 0.452
    private static let halfSide: Float = 0.5
    private static let corners: [Point] = [-halfSide, halfSide].flatMap { x in
        [-halfSide, halfSide].flatMap { y in
            [-halfSide, halfSide].map { z in Point(x, y, z) }
        }
    }

    private static let facets: [Facet] = {
        var mesh: [Facet] = []
        let signs: [Float] = [-1, 1]
        let t = bevelInset
        let h = halfSide

        for (index, normal) in faceNormals.enumerated() {
            let (u, v) = axes(for: normal)
            let points = [(-t, -t), (t, -t), (t, t), (-t, t)].map { x, y in normal * h + u * x + v * y }
            let radius: Float = index == 0 ? 0.094 : 0.072
            let hollows = pips[index].map { pip -> [Point] in
                let column = Float(pip % 3 - 1) * 0.237
                let row = Float(1 - pip / 3) * 0.237
                let base = normal * h + u * column + v * row
                return (0..<20).map { corner in
                    let angle = Float(corner) * (Float.pi / 10)
                    let horizontal = u * (cos(angle) * radius)
                    let vertical = v * (sin(angle) * radius)
                    return base + horizontal + vertical
                }
            }
            mesh.append(Facet(points: points, normal: normal, pips: hollows))
        }
        // Chamfer each of the twelve edges and close the eight corners.
        for a in 0..<2 {
            for b in (a + 1)..<3 {
                let c = 3 - a - b
                for sa in signs {
                    for sb in signs {
                        var p = Point.zero
                        p[a] = sa * h
                        p[b] = sb * t
                        p[c] = -t
                        var q = p
                        q[a] = sa * t
                        q[b] = sb * h
                        var r = q
                        r[c] = t
                        var s = p
                        s[c] = t
                        var normal = Point.zero
                        normal[a] = sa
                        normal[b] = sb
                        mesh.append(Facet(points: [p, q, r, s], normal: simd_normalize(normal)))
                    }
                }
            }
        }
        for x in signs {
            for y in signs {
                for z in signs {
                    let normal = simd_normalize(Point(x, y, z))
                    mesh.append(Facet(points: [Point(x*h, y*t, z*t), Point(x*t, y*h, z*t), Point(x*t, y*t, z*h)],
                                      normal: normal))
                }
            }
        }
        return mesh
    }()

    private static func axes(for normal: Point) -> (Point, Point) {
        (abs(normal.x) > 0.5 ? Point(0, 1, 0) : Point(1, 0, 0),
         abs(normal.z) > 0.5 ? Point(0, 1, 0) : Point(0, 0, 1))
    }

    // Rotate the whole die so the requested number lands on top, preserving its neighbors.
    static func orientation(for number: Int, upward: SIMD3<Float>) -> simd_quatf {
        let normal = faceNormals[number - 1]
        if simd_dot(normal, upward) < -0.99 {
            let axis = normal.z == 0 ? Point(0, 0, 1) : Point(1, 0, 0)
            return simd_quatf(angle: .pi, axis: axis)
        }
        return simd_quatf(from: normal, to: upward)
    }

    static func drawResting(face: Int, angle: Angle, highlighted: Bool, in context: GraphicsContext, size: CGSize) {
        let up = Point(0, 0, 1)
        let turn = simd_quatf(angle: Float(angle.radians), axis: up)
        let pose = DiePose(position: .zero, orientation: turn * orientation(for: face, upward: up))
        let scale = min(size.width / 1.41, size.height / 1.76)
        let origin = CGPoint(x: size.width / 2, y: size.height / 2 + scale * CGFloat(viewUp.z) / 2)
        draw(pose, in: context, scale: scale, origin: origin, direction: 1,
             outline: max(1.1, scale * 0.054), highlighted: highlighted)
    }

    static func draw(_ pose: DiePose, in context: GraphicsContext, size: CGSize, destination: CGPoint,
                     comparisonProgress: CGFloat) {
        let sceneScale = min(size.width / 6.3, size.height / 3.6)
        let sceneOrigin = CGPoint(x: size.width * 0.45, y: size.height * 0.66)
        let comparisonScale = 56 * 1.17 / 1.76
        let progress = min(1, max(0, comparisonProgress))
        // Move the resting die in screen space, retaining its landed orientation and shadow.
        let restingCenter = Point(pose.position.x, pose.position.y, 0.5)
        let targetOrigin = CGPoint(
            x: destination.x + CGFloat(restingCenter.x) * comparisonScale,
            y: destination.y + CGFloat(simd_dot(restingCenter, viewUp)) * comparisonScale
        )
        let scale = sceneScale + (comparisonScale - sceneScale) * progress
        let origin = CGPoint(x: sceneOrigin.x + (targetOrigin.x - sceneOrigin.x) * progress,
                             y: sceneOrigin.y + (targetOrigin.y - sceneOrigin.y) * progress)
        let outline = 2.7 + (comparisonScale * 0.054 - 2.7) * progress
        draw(pose, in: context, scale: scale, origin: origin, direction: -1, outline: outline, highlighted: false)
    }

    private static func draw(_ pose: DiePose, in context: GraphicsContext, scale: CGFloat, origin: CGPoint,
                             direction: Float, outline: CGFloat, highlighted: Bool) {
        guard scale > 0 else { return }
        let light = Point(sceneLight.x * direction, sceneLight.y, sceneLight.z)
        let halfVector = simd_normalize(light + viewDirection)

        func project(_ point: Point) -> CGPoint {
            CGPoint(x: origin.x + CGFloat(point.x * direction) * scale,
                    y: origin.y - CGFloat(simd_dot(point, viewUp)) * scale)
        }

        let stretch = Point(1 / sqrt(pose.heightScale), 1 / sqrt(pose.heightScale), pose.heightScale)
        func transform(_ point: Point) -> Point {
            pose.orientation.act(point) * stretch
        }
        let transformed = facets.map { facet in facet.points.map(transform) }
        let floor = transformed.lazy.flatMap { $0 }.map(\.z).min() ?? -halfSide
        let gap = max(pose.position.z, 0)
        let center = Point(pose.position.x, pose.position.y, gap - floor)

        let vertices = corners.map { transform($0) + center }
        drawShadow(of: vertices, clearance: gap, light: light, scale: scale, in: context, project: project)

        if pose.streak > 0.01 {
            let midpoint = project(center)
            let lines = Path { path in
                for row in 0...1 {
                    let y = midpoint.y + scale * (0.20 + CGFloat(row) * 0.22)
                    let trail = scale * CGFloat(direction)
                    path.move(to: CGPoint(x: midpoint.x - trail * (1.13 + CGFloat(row) * 0.12), y: y + 4))
                    path.addQuadCurve(to: CGPoint(x: midpoint.x - trail * 0.58, y: y),
                                      control: CGPoint(x: midpoint.x - trail * 0.84, y: y - 2))
                }
            }
            context.stroke(lines, with: .color(Color.ink.opacity(Double(pose.streak))),
                           style: StrokeStyle(lineWidth: 2.1, lineCap: .round))
        }

        let visibleFacets = facets.indices.compactMap { index -> (Int, Point, Path)? in
            let normal = simd_normalize(pose.orientation.act(facets[index].normal) / stretch)
            guard simd_dot(normal, viewDirection) > 0.002 else { return nil }
            let polygon = closedPath(transformed[index].map { project($0 + center) })
            return (index, normal, polygon)
        }
        for (_, _, polygon) in visibleFacets {
            context.stroke(polygon, with: .color(.ink), style: StrokeStyle(lineWidth: outline, lineJoin: .round))
        }
        for (index, normal, polygon) in visibleFacets {
            let isBevel = facets[index].pips.isEmpty
            let diffuse = Double(max(0, simd_dot(normal, light)))
            let sheen = pow(Double(max(0, simd_dot(normal, halfVector))), 18) * (isBevel ? 0.17 : 0.07)
            let illumination = 0.17 + 0.83 * diffuse + sheen
            let bounds = polygon.boundingRect
            let start = CGPoint(x: bounds.minX, y: bounds.minY)
            let end = CGPoint(x: bounds.maxX, y: bounds.maxY)
            let rim = faceColor(illumination, highlighted: highlighted)
            let shade = Gradient(stops: [
                .init(color: faceColor(illumination + (isBevel ? 0.20 : 0.16), highlighted: highlighted), location: 0),
                .init(color: rim, location: 0.45),
                .init(color: faceColor(illumination - 0.16, highlighted: highlighted), location: 1)
            ])
            context.stroke(polygon, with: .color(rim), lineWidth: 0.40)
            context.fill(polygon, with: .linearGradient(shade, startPoint: start, endPoint: end))

            for pip in facets[index].pips {
                let hollow = closedPath(pip.map { project(transform($0) + center) })
                let inset = hollow.boundingRect
                let litRim = Color(red: 1, green: 0.93, blue: 0.68).opacity(0.47)
                context.stroke(hollow, with: .color(litRim), lineWidth: max(0.48, scale * 0.020))
                context.fill(hollow, with: .linearGradient(Gradient(colors: [
                    Color(red: 0.07, green: 0.05, blue: 0.035),
                    Color(red: 0.26, green: 0.17, blue: 0.095)
                ]), startPoint: CGPoint(x: inset.minX, y: inset.minY),
                    endPoint: CGPoint(x: inset.maxX, y: inset.maxY)))
            }
        }
    }

    private static func faceColor(_ illumination: Double, highlighted: Bool) -> Color {
        let light = min(1, max(0, illumination))
        if highlighted {
            return Color(red: 0.60 + 0.40 * light, green: 0.34 + 0.57 * light, blue: 0.095 + 0.31 * light)
        }
        return Color(red: 0.58 + 0.42 * light, green: 0.41 + 0.56 * light, blue: 0.25 + 0.65 * light)
    }

    private static func drawShadow(of vertices: [Point], clearance: Float, light: Point, scale: CGFloat,
                                   in context: GraphicsContext, project: (Point) -> CGPoint) {
        let cast = vertices.map { point -> CGPoint in
            let height = max(0, point.z)
            return project(Point(point.x - height * light.x / light.z,
                                 point.y - height * light.y / light.z, 0))
        }
        let silhouette = hull(of: cast)
        let bounds = closedPath(silhouette).boundingRect
        let penumbra = 0.15 + CGFloat(clearance) * 0.14
        let opacity = 1 / Double(1 + clearance * 0.48)

        // Soft edges from nested world-space silhouettes avoid a per-frame blur.
        for (expansion, density) in [(1.0, 0.07), (0.72, 0.09), (0.46, 0.11), (0.22, 0.14), (0.0, 0.15)] {
            let spread = 1 + expansion * penumbra
            let layer = closedPath(silhouette.map { point in
                CGPoint(x: bounds.midX + (point.x - bounds.midX) * spread,
                        y: bounds.midY + (point.y - bounds.midY) * spread)
            })
            context.fill(layer, with: .color(shadowInk.opacity(density * opacity)))
        }

        let pressure = Double(max(0, 1 - clearance * 7))
        guard pressure > 0 else { return }
        let floor = vertices.map(\.z).min() ?? 0
        let supports = vertices.filter { $0.z <= floor + 0.065 }
        let foot = supports.reduce(Point.zero, +) / Float(supports.count)
        let point = project(Point(foot.x, foot.y, 0))
        var contact = context
        contact.translateBy(x: point.x + scale * 0.08, y: point.y + scale * 0.10)
        contact.scaleBy(x: scale * 0.70, y: scale * 0.42)
        contact.fill(Path(ellipseIn: CGRect(x: -1, y: -1, width: 2, height: 2)), with: .radialGradient(
            Gradient(stops: [
                .init(color: shadowInk.opacity(pressure * 0.60), location: 0),
                .init(color: shadowInk.opacity(pressure * 0.38), location: 0.60),
                .init(color: .clear, location: 1)
            ]), center: .zero, startRadius: 0, endRadius: 1
        ))
    }

    private static func hull(of points: [CGPoint]) -> [CGPoint] {
        let sorted = points.sorted { $0.x == $1.x ? $0.y < $1.y : $0.x < $1.x }
        func boundary(_ order: [CGPoint]) -> [CGPoint] {
            var side: [CGPoint] = []
            for point in order {
                while side.count > 1 {
                    let a = side[side.count - 2]
                    let b = side[side.count - 1]
                    let turn = (b.x - a.x) * (point.y - b.y) - (b.y - a.y) * (point.x - b.x)
                    if turn > 0 { break }
                    side.removeLast()
                }
                side.append(point)
            }
            return side
        }
        return Array(boundary(sorted).dropLast()) + Array(boundary(Array(sorted.reversed())).dropLast())
    }

    private static func closedPath(_ points: [CGPoint]) -> Path {
        Path { path in
            path.addLines(points)
            path.closeSubpath()
        }
    }
}

// 40 Hz poses sampled from two Blender rigid-body throws against the same table.
// Fields are table x, y, clearance, and quaternion x, y, z, w.
private extension DieTrack {
    static let downTable = DieTrack(poses: """
        -3.2500 -0.4800 1.1967 0.1949 -0.2601 0.1916 0.9261
        -3.1425 -0.4745 1.1972 0.2581 -0.1379 0.2423 0.9250
        -3.0352 -0.4690 1.2249 0.3131 -0.0122 0.2840 0.9062
        -2.9282 -0.4635 1.2699 0.3612 0.1129 0.3196 0.8687
        -2.8216 -0.4581 1.2244 0.4017 0.2350 0.3484 0.8136
        -2.7153 -0.4526 1.1876 0.4338 0.3515 0.3700 0.7425
        -2.6093 -0.4472 1.1932 0.4571 0.4603 0.3841 0.6570
        -2.5037 -0.4418 1.1656 0.4712 0.5594 0.3905 0.5590
        -2.3984 -0.4364 1.0152 0.4761 0.6470 0.3893 0.4508
        -2.2935 -0.4311 0.9048 0.4717 0.7216 0.3806 0.3345
        -2.1889 -0.4257 0.8333 0.4584 0.7820 0.3647 0.2127
        -2.0846 -0.4204 0.6487 0.4366 0.8274 0.3421 0.0875
        -1.9807 -0.4151 0.4793 -0.4069 -0.8572 -0.3133 0.0384
        -1.8771 -0.4098 0.3277 -0.3699 -0.8711 -0.2789 0.1629
        -1.7738 -0.4045 0.1939 -0.3264 -0.8692 -0.2397 0.2837
        -1.6708 -0.3992 0.0761 -0.2774 -0.8518 -0.1964 0.3987
        -1.5657 -0.3879 0.0004 -0.2309 -0.8110 -0.1482 0.5167
        -1.4202 -0.3813 0.0162 -0.1962 -0.7385 -0.2015 0.6128
        -1.2740 -0.3783 0.0012 -0.1734 -0.6581 -0.2475 0.6896
        -1.1410 -0.3747 -0.0001 -0.1987 -0.6105 -0.2461 0.7261
        -1.0231 -0.3566 -0.0002 -0.1624 -0.6039 -0.2582 0.7363
        -0.9073 -0.3392 -0.0003 -0.1332 -0.5958 -0.2679 0.7453
        -0.7937 -0.3229 -0.0004 -0.1124 -0.5863 -0.2749 0.7537
        -0.6829 -0.3075 -0.0004 -0.1010 -0.5752 -0.2794 0.7621
        -0.5750 -0.2930 -0.0004 -0.0998 -0.5622 -0.2816 0.7712
        -0.4703 -0.2792 -0.0004 -0.1088 -0.5465 -0.2817 0.7811
        -0.3687 -0.2657 -0.0004 -0.1269 -0.5275 -0.2803 0.7919
        -0.2698 -0.2522 -0.0003 -0.1525 -0.5047 -0.2778 0.8030
        -0.1868 -0.2340 0.0009 -0.1567 -0.4794 -0.2782 0.8175
        -0.1207 -0.2114 -0.0004 -0.1332 -0.4538 -0.2814 0.8350
        -0.0558 -0.1904 -0.0004 -0.1171 -0.4265 -0.2810 0.8517
        0.0078 -0.1709 -0.0004 -0.1081 -0.3974 -0.2772 0.8681
        0.0702 -0.1528 -0.0004 -0.1060 -0.3662 -0.2704 0.8841
        0.1304 -0.1502 0.0075 -0.1077 -0.3461 -0.2716 0.8916
        0.1895 -0.1573 0.0136 -0.1088 -0.3345 -0.2794 0.8934
        0.2484 -0.1643 0.0069 -0.1100 -0.3230 -0.2871 0.8951
        0.3028 -0.1721 -0.0004 -0.1036 -0.3060 -0.2921 0.9002
        0.3497 -0.1846 -0.0004 -0.0907 -0.2803 -0.2928 0.9097
        0.3923 -0.2043 -0.0003 -0.0814 -0.2500 -0.2921 0.9195
        0.4336 -0.2285 -0.0003 -0.0698 -0.2196 -0.2917 0.9284
        0.4738 -0.2558 -0.0003 -0.0579 -0.1855 -0.2923 0.9364
        0.5154 -0.2845 -0.0002 -0.0463 -0.1485 -0.2943 0.9430
        0.5583 -0.3141 -0.0002 -0.0338 -0.1083 -0.2960 0.9484
        0.6023 -0.3446 -0.0001 -0.0202 -0.0646 -0.2973 0.9524
        0.6468 -0.3753 0.0000 -0.0053 -0.0170 -0.2979 0.9544
        0.6783 -0.3989 0.0151 0.0115 -0.0049 -0.3044 0.9525
        0.7010 -0.4178 0.0341 0.0226 -0.0213 -0.3163 0.9481
        0.7236 -0.4367 0.0409 0.0336 -0.0377 -0.3280 0.9433
        0.7461 -0.4556 0.0356 0.0445 -0.0539 -0.3394 0.9380
        0.7686 -0.4744 0.0184 0.0554 -0.0700 -0.3506 0.9323
        0.7895 -0.4932 -0.0002 0.0635 -0.0796 -0.3617 0.9267
        0.8061 -0.5123 -0.0002 0.0636 -0.0703 -0.3734 0.9228
        0.8233 -0.5316 -0.0002 0.0613 -0.0550 -0.3849 0.9193
        0.8444 -0.5511 -0.0001 0.0573 -0.0352 -0.3965 0.9156
        0.8727 -0.5670 -0.0001 0.0414 -0.0222 -0.3991 0.9157
        0.9058 -0.5774 0.0000 0.0137 -0.0160 -0.3934 0.9191
        0.9390 -0.5906 0.0059 0.0005 0.0006 -0.3921 0.9199
        0.9677 -0.6055 0.0000 0.0079 0.0103 -0.3941 0.9190
        0.9932 -0.6180 0.0000 0.0084 0.0167 -0.3992 0.9167
        1.0148 -0.6258 0.0000 0.0083 0.0180 -0.4030 0.9150
        1.0319 -0.6301 -0.0001 0.0067 0.0150 -0.4068 0.9134
        1.0443 -0.6314 0.0000 0.0035 0.0077 -0.4109 0.9116
        1.0518 -0.6290 -0.0003 -0.0015 0.0005 -0.4141 0.9102
        """, topNormal: SIMD3(0, 0, 1), impacts: [0.392, 0.450, 0.867, 1.233])

    static let crossTable = DieTrack(poses: """
        -3.2500 -0.4800 1.1967 0.1949 -0.2601 0.1916 0.9261
        -3.1425 -0.4745 1.1855 0.2672 -0.1630 0.1622 0.9358
        -3.0352 -0.4690 1.2154 0.3387 -0.0664 0.1246 0.9302
        -2.9282 -0.4635 1.2812 0.4045 0.0307 0.0852 0.9100
        -2.8216 -0.4581 1.1968 0.4636 0.1267 0.0447 0.8758
        -2.7153 -0.4526 1.1345 0.5152 0.2201 0.0038 0.8283
        -2.6093 -0.4472 1.1079 0.5587 0.3096 -0.0369 0.7685
        -2.5037 -0.4418 1.0995 0.5935 0.3940 -0.0767 0.6976
        -2.3984 -0.4364 0.9368 0.6194 0.4719 -0.1153 0.6167
        -2.2935 -0.4311 0.8078 0.6360 0.5425 -0.1518 0.5274
        -2.1889 -0.4257 0.7139 0.6433 0.6049 -0.1860 0.4310
        -2.0846 -0.4204 0.6538 0.6414 0.6582 -0.2173 0.3290
        -1.9807 -0.4151 0.5601 0.6304 0.7019 -0.2454 0.2230
        -1.8771 -0.4098 0.3595 0.6108 0.7355 -0.2698 0.1146
        -1.7738 -0.4045 0.1903 0.5828 0.7589 -0.2904 0.0052
        -1.6708 -0.3992 0.0527 -0.5472 -0.7718 0.3070 0.1035
        -1.5561 -0.4261 0.0001 -0.5098 -0.7737 0.3147 0.2062
        -1.4629 -0.4021 0.0768 -0.4926 -0.7589 0.3509 0.2412
        -1.3720 -0.3726 0.1636 -0.4757 -0.7414 0.3883 0.2707
        -1.2815 -0.3432 0.2447 -0.4575 -0.7219 0.4242 0.2993
        -1.1913 -0.3140 0.3199 -0.4381 -0.7005 0.4588 0.3269
        -1.1013 -0.2848 0.3888 -0.4177 -0.6773 0.4919 0.3534
        -1.0116 -0.2557 0.4511 -0.3962 -0.6523 0.5235 0.3788
        -0.9222 -0.2267 0.5063 -0.3738 -0.6258 0.5534 0.4030
        -0.8331 -0.1978 0.5142 -0.3505 -0.5977 0.5817 0.4260
        -0.7443 -0.1690 0.4525 -0.3265 -0.5683 0.6083 0.4477
        -0.6558 -0.1403 0.3842 -0.3017 -0.5376 0.6331 0.4682
        -0.5675 -0.1116 0.3097 -0.2764 -0.5057 0.6561 0.4873
        -0.4795 -0.0831 0.2293 -0.2505 -0.4727 0.6774 0.5050
        -0.3919 -0.0547 0.1432 -0.2241 -0.4387 0.6968 0.5214
        -0.3044 -0.0263 0.0515 -0.1973 -0.4038 0.7144 0.5364
        -0.2251 0.0133 -0.0005 -0.1787 -0.3615 0.7329 0.5479
        -0.1567 0.0683 -0.0005 -0.1680 -0.3092 0.7522 0.5571
        -0.0896 0.1244 -0.0004 -0.1565 -0.2550 0.7688 0.5652
        -0.0231 0.1802 -0.0007 -0.1449 -0.1981 0.7828 0.5718
        0.0460 0.2357 0.0018 -0.1004 -0.1486 0.7895 0.5870
        0.1149 0.2909 0.0037 -0.0559 -0.0987 0.7925 0.5993
        0.1835 0.3460 0.0044 -0.0113 -0.0487 0.7918 0.6087
        0.2517 0.4032 0.0116 0.0055 -0.0057 0.7906 0.6123
        0.3074 0.4580 0.0092 -0.0163 0.0119 0.7979 0.6024
        0.3567 0.5023 0.0148 -0.0256 0.0140 0.8037 0.5944
        0.4059 0.5466 0.0077 -0.0349 0.0160 0.8092 0.5862
        0.4534 0.5899 -0.0001 -0.0377 0.0213 0.8165 0.5758
        0.4969 0.6251 0.0035 -0.0320 0.0206 0.8243 0.5649
        0.5389 0.6556 0.0001 -0.0259 0.0131 0.8311 0.5554
        0.5788 0.6831 0.0009 -0.0119 0.0075 0.8395 0.5432
        0.6141 0.7043 -0.0003 0.0001 0.0019 0.8458 0.5336
        0.6357 0.7233 0.0109 0.0016 -0.0009 0.8501 0.5265
        0.6572 0.7422 0.0040 0.0030 -0.0038 0.8544 0.5195
        0.6747 0.7587 0.0013 0.0000 0.0008 0.8559 0.5172
        0.6832 0.7726 0.0002 -0.0001 0.0000 0.8582 0.5133
        """, topNormal: SIMD3(0, 0, 1), impacts: [0.392, 0.767, 1.017])
}
