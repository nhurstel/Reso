import AppKit
import SwiftUI

// MARK: - DashboardTheme
// Valeurs de la charte graphique, version 4.7. Une couleur porte une information,
// surtout un état, et accompagne toujours un symbole ou un texte.

enum DashboardTheme {

    // MARK: - Fond et encre

    private static let light = "#FAFBFB"
    private static let dark = "#111316"

    static let background = adaptive(light: light, dark: dark, contrastLight: "#FFFFFF", contrastDark: "#000000")
    static let ink = adaptive(light: dark, dark: light, contrastLight: "#000000", contrastDark: "#FFFFFF")

    /// Légende, note, donnée périmée.
    static let secondary = adaptive(
        light: "#404144", dark: "#CBCDCD", contrastLight: "#000000", contrastDark: "#FFFFFF")
    /// Filet sans fonction. Jamais le cadre d'un bouton ou d'un champ.
    static let separation = adaptive(
        light: "#C0C1C2", dark: "#4B4D4F", contrastLight: "#000000", contrastDark: "#FFFFFF")
    /// Carte, encadré, ligne sélectionnée.
    static let surface = adaptive(light: "#ECEDED", dark: "#1F2124")

    // MARK: - États

    /// Texte et cadre d'un état critique.
    static let critical = adaptive(light: "#8F1D1D", dark: "#FF958C")
    /// Fond plein d'un état critique, dans les deux modes.
    static let criticalFill = adaptive(light: "#C62828", dark: "#C62828")
    /// Texte sur fond critique ou sur le bandeau de connexion perdue.
    static let onFill = adaptive(light: light, dark: light, contrastLight: "#FFFFFF", contrastDark: "#FFFFFF")
    static let alert = adaptive(light: dark, dark: "#FFB300", contrastLight: "#000000")
    /// Étiquette ambre, sur fond clair uniquement.
    static let alertFill = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.isDark ? .clear : NSColor(hex: "#FFB300")
    })
    /// Symbole de l'état OK. Le texte reste de la couleur de l'encre.
    static let ok = adaptive(light: "#1C5434", dark: "#88C19B")
    static let lostFill = adaptive(light: dark, dark: "#4B4D4F")

    /// Variante d'une couleur de catégorie lisible sur le fond et sur une ligne sélectionnée (7:1).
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

    // MARK: - Traits

    /// L'épaisseur du trait indique l'importance.
    enum Stroke {
        static let normal: CGFloat = 1
        /// Focus, survol d'un lien, cadre du bouton principal.
        static let focus: CGFloat = 2
        /// En-tête de tableau, onglet actif, erreur, courbe principale.
        static let strong: CGFloat = 3
        /// Saisie en cours, graduation atteinte.
        static let filled: CGFloat = 4
        static let selected: CGFloat = 5
    }

    // MARK: - Coins

    /// Bouton, message, ligne de tableau.
    static let radius: CGFloat = 6
    /// Carte, boîte de dialogue.
    static let blockRadius: CGFloat = 12

    // MARK: - Typographie

    static let titleFont = helvetica(18).bold()
    static let bodyFont = helvetica(13)
    /// Taille minimale d'un texte.
    static let captionFont = helvetica(12)
    static let valueFont = helvetica(18)
    /// Adresses, versions et code. 13 px au minimum.
    static let dataFont = Font.custom("Menlo", fixedSize: 13)
    /// Complète la hauteur naturelle de la police pour un interligne de 1,5.
    static let lineSpacing: CGFloat = 4

    private static func helvetica(_ size: CGFloat) -> Font {
        Font.custom("Helvetica Neue", fixedSize: size)
    }

    // MARK: - Espacements

    static let margin: CGFloat = 20
    /// Entre le bord et une ligne arrondie. Le contenu de la ligne reste aligné sur `margin`.
    static let rowInset: CGFloat = 8
    static let rowSpacing: CGFloat = 7
    static let titleSpacing: CGFloat = 10
    static let paragraphSpacing: CGFloat = 13
    static let sectionSpacing: CGFloat = 26
    /// Entre deux liens ou deux onglets voisins.
    static let linkSpacing: CGFloat = 21

    static let sidebarWidth: CGFloat = 200
    static let listWidth: CGFloat = 300
    /// Largeur maximale d'un texte suivi : 36 em.
    static let textWidth: CGFloat = 468

    static let disabledOpacity: Double = 0.5
}

// MARK: - Support

/// Couleur placée sous un composant. Elle détermine l'encre des textes, des cadres et des symboles.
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

    /// Cadre d'un bouton au repos. Sur un fond plein, l'encre entière conserve un contraste de 3:1.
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

    /// Contraste minimal d'un texte, d'après la charte.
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
    /// Retourne `true` si l'apparence est sombre.
    var isDark: Bool {
        bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    /// Réglage système « Augmenter le contraste ».
    var isHighContrast: Bool {
        let high: [NSAppearance.Name] = [.accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua]
        return bestMatch(from: [.aqua, .darkAqua] + high).map(high.contains) ?? false
    }
}

// MARK: - NSColor(hex:)

extension NSColor {
    /// Initialise une couleur depuis un code #RRGGBB ou RRGGBB.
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
