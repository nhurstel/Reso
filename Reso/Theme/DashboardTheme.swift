import AppKit
import SwiftUI

// MARK: - DashboardTheme
// Values of the style guide, version 4.7. A color carries information,
// mostly a state, and always comes with a symbol or a text.

enum DashboardTheme {

    // MARK: - Background and ink

    private static let light = "#FAFBFB"
    private static let dark = "#111316"

    static let background = adaptive(light: light, dark: dark, contrastLight: "#FFFFFF", contrastDark: "#000000")
    static let ink = adaptive(light: dark, dark: light, contrastLight: "#000000", contrastDark: "#FFFFFF")

    /// Caption, note, outdated data.
    static let secondary = adaptive(
        light: "#404144", dark: "#CBCDCD", contrastLight: "#000000", contrastDark: "#FFFFFF")
    /// Rule without a function. Never the frame of a button or a field.
    static let separation = adaptive(
        light: "#C0C1C2", dark: "#4B4D4F", contrastLight: "#000000", contrastDark: "#FFFFFF")
    /// Card, callout, selected row.
    static let surface = adaptive(light: "#ECEDED", dark: "#1F2124")

    // MARK: - States

    /// Text and frame of a critical state.
    static let critical = adaptive(light: "#8F1D1D", dark: "#FF958C")
    /// Solid background of a critical state, in both modes.
    static let criticalFill = adaptive(light: "#C62828", dark: "#C62828")
    /// Text on a critical background or on the connection lost notice.
    static let onFill = adaptive(light: light, dark: light, contrastLight: "#FFFFFF", contrastDark: "#FFFFFF")
    static let alert = adaptive(light: dark, dark: "#FFB300", contrastLight: "#000000")
    /// Amber label, on a light background only.
    static let alertFill = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.isDark ? .clear : NSColor(hex: "#FFB300")
    })
    /// Symbol of the OK state. The text keeps the ink color.
    static let ok = adaptive(light: "#1C5434", dark: "#88C19B")
    static let lostFill = adaptive(light: dark, dark: "#4B4D4F")

    /// Variant of a category color readable on the background and on a selected row (7:1).
    static func readable(_ color: Color) -> Color {
        let source = NSColor(color)
        return Color(nsColor: NSColor(name: nil) { appearance in
            appearance.isDark
                ? Contrast.adjusted(source, on: NSColor(hex: "#1F2124"), towards: .white)
                : Contrast.adjusted(source, on: NSColor(hex: "#ECEDED"), towards: .black)
        })
    }

    private static func adaptive(
        light: String, dark: String, contrastLight: String? = nil, contrastDark: String? = nil
    ) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isHigh = appearance.isHighContrast
            return NSColor(hex: appearance.isDark
                ? (isHigh ? contrastDark : nil) ?? dark
                : (isHigh ? contrastLight : nil) ?? light)
        })
    }

    // MARK: - Strokes

    /// The stroke width shows the importance.
    enum Stroke {
        static let normal: CGFloat = 1
        /// Focus, link hover, frame of the main button.
        static let focus: CGFloat = 2
        /// Table header, active tab, error, main curve.
        static let strong: CGFloat = 3
        /// Typing in progress, tick mark reached.
        static let filled: CGFloat = 4
        static let selected: CGFloat = 5
    }

    // MARK: - Corners

    /// Button, message, table row.
    static let radius: CGFloat = 6
    /// Card, dialog.
    static let blockRadius: CGFloat = 12

    // MARK: - Typography

    static let titleFont = helvetica(18).bold()
    static let bodyFont = helvetica(13)
    /// Minimum text size.
    static let captionFont = helvetica(12)
    static let valueFont = helvetica(18)
    /// Addresses, versions and code. 13 px minimum.
    static let dataFont = Font.custom("Menlo", fixedSize: 13)
    /// Completes the natural height of the font to reach a line height of 1.5.
    static let lineSpacing: CGFloat = 4

    private static func helvetica(_ size: CGFloat) -> Font {
        Font.custom("Helvetica Neue", fixedSize: size)
    }

    // MARK: - Spacing

    static let margin: CGFloat = 20
    /// Between the edge and a rounded row. The content of the row stays aligned with `margin`.
    static let rowInset: CGFloat = 8
    static let rowSpacing: CGFloat = 7
    static let titleSpacing: CGFloat = 10
    static let paragraphSpacing: CGFloat = 13
    static let sectionSpacing: CGFloat = 26
    /// Between two neighboring links or tabs.
    static let linkSpacing: CGFloat = 21

    static let sidebarWidth: CGFloat = 200
    static let listWidth: CGFloat = 300
    /// Maximum width of running text: 36 em.
    static let textWidth: CGFloat = 468

    static let disabledOpacity: Double = 0.5
}

// MARK: - Surface

/// Color placed under a component. It determines the ink of texts, frames and symbols.
enum Support {
    case page, card, critical, lost

    var fill: Color {
        switch self {
        case .page:     return DashboardTheme.background
        case .card:     return DashboardTheme.surface
        case .critical: return DashboardTheme.criticalFill
        case .lost:     return DashboardTheme.lostFill
        }
    }

    var ink: Color { isFilled ? DashboardTheme.onFill : DashboardTheme.ink }

    /// Frame of a button at rest. On a solid background, the full ink keeps a 3:1 contrast.
    var frame: Color { isFilled ? ink : ink.opacity(0.55) }

    var isFilled: Bool { self == .critical || self == .lost }
}

private struct SupportKey: EnvironmentKey {
    static let defaultValue = Support.page
}

extension EnvironmentValues {
    var support: Support {
        get { self[SupportKey.self] }
        set { self[SupportKey.self] = newValue }
    }
}

// MARK: - Contrast (WCAG 2)

enum Contrast {

    /// Minimum contrast of a text, from the style guide.
    static let text: CGFloat = 7

    static func adjusted(
        _ color: NSColor, on background: NSColor, towards extreme: NSColor, target: CGFloat = text
    ) -> NSColor {
        guard let base = color.usingColorSpace(.sRGB) else { return color }
        for step in stride(from: 0.0, through: 1.0, by: 0.04) {
            if let candidate = base.blended(withFraction: step, of: extreme),
               ratio(candidate, background) >= target { return candidate }
        }
        return extreme
    }

    static func ratio(_ a: NSColor, _ b: NSColor) -> CGFloat {
        let (la, lb) = (luminance(a), luminance(b))
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    private static func luminance(_ color: NSColor) -> CGFloat {
        guard let c = color.usingColorSpace(.sRGB) else { return 0 }
        func linear(_ v: CGFloat) -> CGFloat { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(c.redComponent) + 0.7152 * linear(c.greenComponent) + 0.0722 * linear(c.blueComponent)
    }
}

// MARK: - NSAppearance

extension NSAppearance {
    /// Returns `true` if the appearance is dark.
    var isDark: Bool {
        bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    /// "Increase contrast" system setting.
    var isHighContrast: Bool {
        let high: [NSAppearance.Name] = [.accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua]
        return bestMatch(from: [.aqua, .darkAqua] + high).map(high.contains) ?? false
    }
}

// MARK: - NSColor(hex:)

extension NSColor {
    /// Creates a color from a #RRGGBB or RRGGBB code.
    convenience init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
        var rgb: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&rgb)
        self.init(
            srgbRed: CGFloat((rgb >> 16) & 0xFF) / 255,
            green: CGFloat((rgb >> 8) & 0xFF) / 255,
            blue: CGFloat(rgb & 0xFF) / 255,
            alpha: 1)
    }
}
