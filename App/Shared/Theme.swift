import SwiftUI
import AnchorCore

enum ValuePalette {
    static let colors: [Color] = [.pink, .blue, .orange, .purple, .green, .teal, .indigo, .mint]

    static func color(_ index: Int) -> Color {
        colors[((index % colors.count) + colors.count) % colors.count]
    }

    static func color(for value: PersonalValue?) -> Color {
        guard let value else { return .gray }
        return color(value.colorIndex)
    }
}

/// Values offered during onboarding. Users can also type their own.
struct SuggestedValue: Hashable, Identifiable {
    let label: String
    let symbol: String
    var id: String { label }

    static let all: [SuggestedValue] = [
        .init(label: "Health", symbol: "heart.fill"),
        .init(label: "Learning", symbol: "book.fill"),
        .init(label: "Connection", symbol: "person.2.fill"),
        .init(label: "Rest", symbol: "moon.zzz.fill"),
        .init(label: "Discipline", symbol: "target"),
        .init(label: "Creativity", symbol: "paintpalette.fill"),
        .init(label: "Family", symbol: "house.fill"),
        .init(label: "Faith", symbol: "sparkles"),
        .init(label: "Growth", symbol: "leaf.fill"),
        .init(label: "Adventure", symbol: "mountain.2.fill"),
        .init(label: "Service", symbol: "hand.raised.fill"),
        .init(label: "Craft", symbol: "hammer.fill")
    ]
}

/// A ring showing a 0…1 fraction.
struct ProgressRing: View {
    var fraction: Double
    var color: Color = .accentColor
    var lineWidth: CGFloat = 8

    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.18), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.001, min(fraction, 1)))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.snappy, value: fraction)
        }
    }
}

/// A thin horizontal bar showing a 0…1 fraction.
struct ProgressBar: View {
    var fraction: Double
    var color: Color

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(color.opacity(0.18))
                Capsule()
                    .fill(color)
                    .frame(width: max(6, proxy.size.width * min(fraction, 1)))
                    .animation(.snappy, value: fraction)
            }
        }
        .frame(height: 8)
    }
}

extension Completion {
    var label: String { "\(completed)/\(scheduled)" }
    var percent: String { "\(Int((fraction * 100).rounded()))%" }
}

struct CardBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(16)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

extension View {
    func card() -> some View { modifier(CardBackground()) }
}
