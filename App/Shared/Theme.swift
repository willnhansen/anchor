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

/// The app's own colours (light nautical): harbour green accent, sage, navy ink, sailcloth page.
/// Each value keeps its own colour from `ValuePalette`; these are for the app around them.
/// Light and dark variants live in the asset catalog.
enum Theme {
    /// #234f31 harbour green (seafoam #7fbfa4 in dark mode). Set as the app's tint at the root, so `.tint`/`.accentColor` follow it.
    static let accent = Color("AccentColor")
    /// #5c8265 sage, for tracks, chips and quiet fills. Too light for small text on white.
    static let sage = Color("Sage")
    /// #050d36 navy, for titles and big numbers.
    static let ink = Color("Ink")
    /// Warm off-white page behind the cards (deep sea blue-green in dark mode).
    static let page = Color("Page")
    static let card = Color("Card")

    /// Side margin and gap between cards, shared by every tab so they line up.
    static let margin: CGFloat = 12
    static let spacing: CGFloat = 12
    /// Extra room between the large title and the first card.
    static let titleGap: CGFloat = 10
}

/// A ring showing a 0…1 fraction.
struct ProgressRing: View {
    var fraction: Double
    var color: Color = Theme.accent
    var lineWidth: CGFloat = 8
    /// The unfilled part; defaults to a tint of `color`.
    var track: Color?

    var body: some View {
        ZStack {
            Circle().stroke(track ?? color.opacity(0.18), lineWidth: lineWidth)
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
            let width = proxy.size.width
            let filled = max(6, width * min(fraction, 1))
            ZStack(alignment: .leading) {
                Capsule().fill(color.opacity(0.18))
                // Slide a full-width fill in from the left. Only the offset animates,
                // so the bar moves with its card instead of trailing behind it.
                Capsule()
                    .fill(color)
                    .animation(.snappy) { $0.offset(x: filled - width) }
            }
            .clipShape(Capsule())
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
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .shadow(color: Theme.ink.opacity(0.05), radius: 8, y: 2)
    }
}

extension View {
    func card() -> some View { modifier(CardBackground()) }

    /// Sailcloth page (with chart contours) behind a scrolling screen of cards.
    func themedScreen() -> some View {
        background(PageBackground())
            .contentMargins(.top, Theme.titleGap, for: .scrollContent)
    }

    /// Sailcloth page behind a List or Form. Pair with `themedRows()` on the content.
    func themedList() -> some View {
        scrollContentBackground(.hidden)
            .background(PageBackground())
            .contentMargins(.top, Theme.titleGap, for: .scrollContent)
            .modifier(ListMargins())
    }

    /// Card-coloured rows; apply to a List's or Form's content (a Group of sections works).
    func themedRows() -> some View {
        listRowBackground(Theme.card)
    }
}

/// Lists use the same side margin as the card screens (iOS 26 and later; earlier versions keep the system inset).
private struct ListMargins: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.listSectionMargins(.horizontal, Theme.margin)
        } else {
            content
        }
    }
}
