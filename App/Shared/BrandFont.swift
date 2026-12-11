import SwiftUI
import UIKit

/// Fraunces, the display face: a soft, slightly wonky serif for titles, habit names and main buttons.
/// Body and small text stay in the system font. Bundled as a variable font (SIL OFL, App/Resources/Fonts).
enum BrandFont {
    /// Fraunces at `size` points before Dynamic Type scaling, with the soft and wonky axes turned up.
    static func uiFont(size: CGFloat, weight: CGFloat = 600, style: UIFont.TextStyle,
                       traits: UITraitCollection? = nil) -> UIFont {
        let base = UIFont(name: "Fraunces", size: size) ?? .systemFont(ofSize: size, weight: .semibold)
        let scaled = UIFontMetrics(forTextStyle: style).scaledValue(for: size, compatibleWith: traits)
        let axes: [UInt32: CGFloat] = [
            tag("wght"): weight,
            tag("opsz"): min(max(scaled, 9), 144),
            tag("SOFT"): 100,
            tag("WONK"): 1
        ]
        let descriptor = base.fontDescriptor.addingAttributes([
            UIFontDescriptor.AttributeName(rawValue: kCTFontVariationAttribute as String): axes
        ])
        return UIFont(descriptor: descriptor, size: scaled)
    }

    private static func tag(_ code: String) -> UInt32 {
        code.unicodeScalars.reduce(0) { ($0 << 8) | UInt32($1.value) }
    }

    /// Point sizes matching the system text styles they stand in for.
    static func size(for style: UIFont.TextStyle) -> CGFloat {
        switch style {
        case .largeTitle: 34
        case .title1: 28
        case .title2: 22
        case .title3: 20
        case .headline, .body: 17
        case .subheadline: 15
        default: 17
        }
    }
}

private struct BrandFontModifier: ViewModifier {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let style: UIFont.TextStyle
    let weight: CGFloat

    func body(content: Content) -> some View {
        // Reading dynamicTypeSize re-renders this when the user changes text size.
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(dynamicTypeSize))
        content.font(Font(BrandFont.uiFont(size: BrandFont.size(for: style), weight: weight,
                                           style: style, traits: traits)))
    }
}

extension View {
    /// Set text in Fraunces at a system text style's size, scaled with Dynamic Type.
    func brandFont(_ style: UIFont.TextStyle, weight: CGFloat = 600) -> some View {
        modifier(BrandFontModifier(style: style, weight: weight))
    }
}

private extension UIContentSizeCategory {
    private static let byDynamicType: [DynamicTypeSize: UIContentSizeCategory] = [
        .xSmall: .extraSmall, .small: .small, .medium: .medium, .large: .large,
        .xLarge: .extraLarge, .xxLarge: .extraExtraLarge, .xxxLarge: .extraExtraExtraLarge,
        .accessibility1: .accessibilityMedium, .accessibility2: .accessibilityLarge,
        .accessibility3: .accessibilityExtraLarge, .accessibility4: .accessibilityExtraExtraLarge,
        .accessibility5: .accessibilityExtraExtraExtraLarge
    ]

    init(_ size: DynamicTypeSize) {
        self = Self.byDynamicType[size] ?? .large
    }
}
