import SwiftUI

/// Faint depth contours behind every screen, like a nautical chart.
///
/// A smooth seabed is built from two shoals (one off the top-right corner, one off the bottom-left),
/// then lines of equal depth are traced with marching squares. Because every line comes from one depth
/// field, lines never cross, the two shoals merge with a saddle between them, and spacing varies with slope.
struct ChartContours: View {
    var body: some View {
        GeometryReader { proxy in
            let chart = ContourChart.cached(for: proxy.size)
            Canvas { context, size in
                draw(chart, in: &context, size: size)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func draw(_ chart: ContourChart, in context: inout GraphicsContext, size: CGSize) {
        for line in chart.lines {
            context.stroke(
                line.path,
                with: .color(Theme.ink.opacity(line.major ? 0.10 : 0.06)),
                style: StrokeStyle(lineWidth: line.major ? 1.1 : 0.8, lineCap: .round, lineJoin: .round)
            )
        }
        for label in chart.labels {
            let text = Text(label.text)
                .font(.system(size: 9, design: .serif).italic())
                .foregroundStyle(Theme.ink.opacity(0.18))
            let resolved = context.resolve(text)
            let box = resolved.measure(in: size)
            // Knock a gap in the line under the label, as charts do.
            let gap = CGRect(
                x: label.point.x - box.width / 2 - 2, y: label.point.y - box.height / 2,
                width: box.width + 4, height: box.height
            )
            context.fill(Path(roundedRect: gap, cornerRadius: 2), with: .color(Theme.page))
            context.draw(resolved, at: label.point, anchor: .center)
        }
    }
}

/// The traced contours for one screen size. Built once per size and cached.
@MainActor
private struct ContourChart {
    struct Line {
        let path: Path
        let major: Bool
    }

    struct Label {
        let point: CGPoint
        let text: String
    }

    let lines: [Line]
    let labels: [Label]

    private static var cache: [String: ContourChart] = [:]

    static func cached(for size: CGSize) -> ContourChart {
        let key = "\(size.width)x\(size.height)"
        if let chart = cache[key] { return chart }
        let chart = ContourChart(size: size)
        cache[key] = chart
        return chart
    }

    /// Design space is 290 points wide; everything scales to the real width.
    private static let designWidth: Double = 290
    /// Depth of the first line and the spacing between lines, in design points of "distance from the shoal".
    private static let firstLevel: Double = 40
    private static let levelStep: Double = 30
    private static let cell: Double = 5

    private init(size: CGSize) {
        guard size.width > 0, size.height > 0 else {
            lines = []
            labels = []
            return
        }
        let seabed = Seabed(scale: size.width / Self.designWidth, height: size.height)
        let columns = Int((size.width / Self.cell).rounded(.up)) + 1
        let rows = Int((size.height / Self.cell).rounded(.up)) + 1
        var depth = [Double](repeating: 0, count: columns * rows)
        for row in 0..<rows {
            for column in 0..<columns {
                depth[row * columns + column] = seabed.depth(at: CGPoint(x: Double(column) * Self.cell, y: Double(row) * Self.cell))
            }
        }
        let deepest = depth.max() ?? 0
        var lines: [Line] = []
        var labels: [Label] = []
        var level = 0
        while Self.firstLevel + Double(level) * Self.levelStep < deepest {
            let value = Self.firstLevel + Double(level) * Self.levelStep
            let segments = Self.trace(value, depth: depth, columns: columns, rows: rows)
            var path = Path()
            for (start, end) in segments {
                path.move(to: start)
                path.addLine(to: end)
            }
            let major = level % 3 == 0
            lines.append(Line(path: path, major: major))
            if major, level > 0, let spot = Self.labelSpot(segments, size: size, index: level / 3) {
                labels.append(Label(point: spot, text: "\(level * 2)"))
            }
            level += 1
        }
        self.lines = lines
        self.labels = labels
    }

    /// Marching squares: the line segments where the depth field crosses `value`.
    private static func trace(_ value: Double, depth: [Double], columns: Int, rows: Int) -> [(CGPoint, CGPoint)] {
        var segments: [(CGPoint, CGPoint)] = []
        for row in 0..<(rows - 1) {
            for column in 0..<(columns - 1) {
                let corners = [
                    depth[row * columns + column], depth[row * columns + column + 1],
                    depth[(row + 1) * columns + column + 1], depth[(row + 1) * columns + column]
                ]
                segments += cellSegments(corners, value: value, origin: CGPoint(x: Double(column) * cell, y: Double(row) * cell))
            }
        }
        return segments
    }

    /// Segments inside one cell. Corners are top-left, top-right, bottom-right, bottom-left.
    private static func cellSegments(_ corners: [Double], value: Double, origin: CGPoint) -> [(CGPoint, CGPoint)] {
        let positions = [
            CGPoint(x: origin.x, y: origin.y), CGPoint(x: origin.x + cell, y: origin.y),
            CGPoint(x: origin.x + cell, y: origin.y + cell), CGPoint(x: origin.x, y: origin.y + cell)
        ]
        // Where the line crosses each edge (top, right, bottom, left), if it does.
        var crossings: [Int: CGPoint] = [:]
        for edge in 0..<4 {
            let first = corners[edge], second = corners[(edge + 1) % 4]
            guard (first < value) != (second < value) else { continue }
            let amount = (value - first) / (second - first)
            let start = positions[edge], end = positions[(edge + 1) % 4]
            crossings[edge] = CGPoint(x: start.x + (end.x - start.x) * amount, y: start.y + (end.y - start.y) * amount)
        }
        let edges = crossings.keys.sorted()
        if edges.count == 2, let start = crossings[edges[0]], let end = crossings[edges[1]] {
            return [(start, end)]
        }
        guard edges.count == 4, let top = crossings[0], let right = crossings[1],
              let bottom = crossings[2], let left = crossings[3] else { return [] }
        // Saddle: decide the pairing from the cell centre.
        let centre = corners.reduce(0, +) / 4
        let topLeftBelow = corners[0] < value
        return (centre < value) == topLeftBelow ? [(top, right), (bottom, left)] : [(top, left), (bottom, right)]
    }

    /// A point on the line for its depth label, kept away from the screen edges and spread down the screen.
    private static func labelSpot(_ segments: [(CGPoint, CGPoint)], size: CGSize, index: Int) -> CGPoint? {
        let targets = [CGPoint(x: size.width * 0.72, y: size.height * 0.08),
                       CGPoint(x: size.width * 0.55, y: size.height * 0.30),
                       CGPoint(x: size.width * 0.30, y: size.height * 0.62),
                       CGPoint(x: size.width * 0.20, y: size.height * 0.85)]
        let target = targets[min(index - 1, targets.count - 1)]
        let inset = size.width * 0.12
        return segments
            .map { CGPoint(x: ($0.0.x + $0.1.x) / 2, y: ($0.0.y + $0.1.y) / 2) }
            .filter { $0.x > inset && $0.x < size.width - inset && $0.y > 40 && $0.y < size.height - 40 }
            .min { hypot($0.x - target.x, $0.y - target.y) < hypot($1.x - target.x, $1.y - target.y) }
    }
}

/// Depth at any point: distance from the nearer shoal, blended smoothly where the two meet.
private struct Seabed {
    let scale: Double
    let height: Double

    /// Top-right shoal, in design points. Its rings keep the original look: 15% wider than tall, gently wobbling.
    private let topCentre = CGPoint(x: 300, y: -30)
    private let topPhases: [Double] = [1.7, 4.2, 0.9]
    /// Bottom-left shoal, measured up from the bottom edge. Steeper, so its lines sit closer together.
    private let bottomOffset = CGPoint(x: -30, y: -40)
    private let bottomPhases: [Double] = [5.1, 2.3, 3.6]
    private let bottomSteepness = 1.3
    /// How softly the two shoals merge; bigger means a wider saddle.
    private let blend: Double = 45

    func depth(at point: CGPoint) -> Double {
        let design = CGPoint(x: point.x / scale, y: point.y / scale)
        let top = shoalDepth(design, centre: topCentre, phases: topPhases)
        let bottomCentre = CGPoint(x: bottomOffset.x, y: height / scale - bottomOffset.y)
        let bottom = shoalDepth(design, centre: bottomCentre, phases: bottomPhases) * bottomSteepness
        return smoothMin(top, bottom)
    }

    /// The ring number a point sits on, as a continuous depth. Matches the original wobbling rings exactly.
    private func shoalDepth(_ point: CGPoint, centre: CGPoint, phases: [Double]) -> Double {
        let across = (point.x - centre.x) / 1.15, down = point.y - centre.y
        let distance = hypot(across, down)
        let theta = atan2(down, across)
        var depth = distance
        for _ in 0..<4 {
            let ring = (depth - 40) / 30
            let wobble = 1
                + 0.09 * sin(3 * theta + phases[0] + ring * 0.25)
                + 0.06 * sin(5 * theta + phases[1] - ring * 0.18)
                + 0.04 * sin(8 * theta + phases[2])
            depth = distance / wobble
        }
        return depth
    }

    private func smoothMin(_ first: Double, _ second: Double) -> Double {
        let mix = max(0, min(1, 0.5 + 0.5 * (second - first) / blend))
        return second + (first - second) * mix - blend * mix * (1 - mix)
    }
}

/// The sailcloth page with chart contours, filling the screen behind content.
struct PageBackground: View {
    var body: some View {
        ZStack(alignment: .top) {
            Theme.page
            ChartContours()
        }
        .ignoresSafeArea()
    }
}
