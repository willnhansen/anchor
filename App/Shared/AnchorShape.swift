import SwiftUI

/// A simple anchor, drawn as strokes in a square: ring, stock, shank, curved arms with flukes.
/// Stroke it with round caps at about 6% of its size.
struct AnchorShape: Shape {
    func path(in rect: CGRect) -> Path {
        let size = min(rect.width, rect.height)
        let origin = CGPoint(x: rect.midX - size / 2, y: rect.midY - size / 2)
        func point(_ across: CGFloat, _ down: CGFloat) -> CGPoint {
            CGPoint(x: origin.x + across * size, y: origin.y + down * size)
        }
        func polar(_ center: CGPoint, _ radius: CGFloat, _ degrees: CGFloat) -> CGPoint {
            CGPoint(x: center.x + radius * cos(degrees * .pi / 180), y: center.y + radius * sin(degrees * .pi / 180))
        }
        var path = Path()
        // Ring
        path.addEllipse(in: CGRect(origin: point(0.40, 0.02), size: CGSize(width: 0.20 * size, height: 0.20 * size)))
        // Stock
        path.move(to: point(0.30, 0.31))
        path.addLine(to: point(0.70, 0.31))
        // Shank
        path.move(to: point(0.5, 0.22))
        path.addLine(to: point(0.5, 0.93))
        // Arms
        let center = point(0.5, 0.57)
        let radius = 0.36 * size
        let left = polar(center, radius, 160)
        let right = polar(center, radius, 20)
        path.move(to: left)
        path.addArc(center: center, radius: radius, startAngle: .degrees(160), endAngle: .degrees(20), clockwise: true)
        // Flukes: arrowhead barbs at each tip
        let barb = 0.09 * size
        for (tip, sign) in [(left, CGFloat(-1)), (right, CGFloat(1))] {
            path.move(to: CGPoint(x: tip.x + sign * barb * 0.15, y: tip.y - barb))
            path.addLine(to: tip)
            path.addLine(to: CGPoint(x: tip.x - sign * barb, y: tip.y - barb * 0.25))
        }
        return path
    }
}

/// The anchor drawn in one colour, sized by its frame.
struct AnchorMark: View {
    var color: Color = Theme.accent

    var body: some View {
        GeometryReader { proxy in
            let size = min(proxy.size.width, proxy.size.height)
            AnchorShape()
                .stroke(color, style: StrokeStyle(lineWidth: size * 0.085, lineCap: .round, lineJoin: .round))
                .padding(size * 0.05)
        }
        .aspectRatio(1, contentMode: .fit)
    }
}
