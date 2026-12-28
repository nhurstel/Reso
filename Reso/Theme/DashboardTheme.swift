import SwiftUI
import AppKit

// MARK: - DashboardTheme
// Palette centralisée — identité visuelle RESO (tons chauds, corail/pêche/rouge doux).
// Supporte les modes clair et sombre via NSColor dynamicProvider.

enum DashboardTheme {

    // MARK: - Couleurs principales (adaptives)

    /// Fond principal de l'app
    static let background = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.isDark ? NSColor(hex: "#2B2024") : NSColor(hex: "#FFF5F0")
    })

    /// Fond sidebar & surfaces élevées
    static let surfaceBase = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.isDark ? NSColor(hex: "#362D30") : NSColor(hex: "#FAF0EB")
    })

    /// Fond glassmorphism (cards, sections)
    static let surfaceLight = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.isDark ? NSColor.white.withAlphaComponent(0.06) : NSColor.black.withAlphaComponent(0.03)
    })

    /// Bordure subtile
    static let borderGlow = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.isDark ? NSColor(hex: "#4A3E42") : NSColor(hex: "#E0D0CC")
    })

    // MARK: - Accent (corail chaud — identique dans les 2 modes)

    /// Accent principal (corail)
    static let accent         = Color(hex: "#FF9A76")
    /// Accent atténué pour fonds/hover
    static let accentDim      = Color(hex: "#FF9A76").opacity(0.15)
    /// Accent hover (pêche clair)
    static let accentHover    = Color(hex: "#FFCBA4")
    /// Accent pour le texte et les icônes : le corail seul est illisible en mode clair
    static let accentText     = readable(accent)
    /// Texte posé sur un fond accent
    static let onAccent       = Color(hex: "#2B2024")

    // MARK: - Logo / Marque

    /// Corail (cercle haut gauche)
    static let brandCorail    = Color(hex: "#FF9A76")
    /// Pêche (cercle haut droit)
    static let brandPeach     = Color(hex: "#FFDBC1")
    /// Rouge doux (cercle bas)
    static let brandRed       = Color(hex: "#F76E6E")

    // MARK: - Texte (adaptatif)

    static let textPrimary = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.isDark ? NSColor(hex: "#F7F5F2") : NSColor(hex: "#2B2024")
    })

    static let textSecondary = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.isDark ? NSColor(hex: "#C9BFBF") : NSColor(hex: "#5A4F4F")
    })

    static let textTertiary = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.isDark ? NSColor(hex: "#B9AEB0") : NSColor(hex: "#665B5B")
    })

    // MARK: - Interactions (adaptives)

    /// Fond hover léger (lignes, boutons)
    static let hoverFill = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.isDark ? NSColor.white.withAlphaComponent(0.04) : NSColor.black.withAlphaComponent(0.04)
    })

    /// Fond input / subtle control
    static let inputFill = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.isDark ? NSColor.white.withAlphaComponent(0.08) : NSColor.black.withAlphaComponent(0.05)
    })

    /// Bordure subtile
    static let subtleBorder = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.isDark ? NSColor.white.withAlphaComponent(0.06) : NSColor.black.withAlphaComponent(0.06)
    })

    // MARK: - Sémantique

    static let destructive    = readable(Color(hex: "#EF5350"))
    static let success        = readable(Color(hex: "#66BB6A"))
    static let warning        = readable(Color(hex: "#FFD54F"))

    // MARK: - Lisibilité

    /// Variante d'une couleur lisible comme texte : assombrie en mode clair, éclaircie en
    /// mode sombre, juste assez pour atteindre le contraste WCAG AA.
    static func readable(_ color: Color) -> Color {
        let source = NSColor(color)
        return Color(nsColor: NSColor(name: nil) { appearance in
            Contrast.adjusted(source, isDark: appearance.isDark)
        })
    }

    // MARK: - Graphiques

    /// Bleu doux pour les courbes DNS et autres métriques réseau (complément chaud de la palette corail).
    static let chartBlue = Color(hex: "#64B5F6")

    // MARK: - Métriques (charte graphique RESO)

    static let cardRadius: CGFloat     = 16
    static let buttonRadius: CGFloat   = 10
    static let inputRadius: CGFloat    = 8
    static let sidebarWidth: CGFloat   = 220
    static let contentPadding: CGFloat = 24
    static let sectionSpacing: CGFloat = 32
    static let componentSpacing: CGFloat = 16

    // MARK: - Ombres

    static func cardShadow() -> some View {
        Color.clear
            .shadow(color: Color.black.opacity(0.3), radius: 1.5, x: 0, y: 1)
            .shadow(color: Color.black.opacity(0.2), radius: 6, x: 0, y: 4)
    }

    // MARK: - Accessibilité

    /// Vérifie si le mode mouvement réduit est actif au niveau système.
    static var prefersReducedMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    /// Durée d'animation standard (0 si mouvement réduit).
    static var animationDuration: Double {
        prefersReducedMotion ? 0 : 0.3
    }
}

// MARK: - Contrast (WCAG 2)

enum Contrast {

    /// Fonds les plus défavorables : surfaces de carte, un peu plus denses que `background`.
    private static let lightSurface = NSColor(hex: "#EDE4DF")
    private static let darkSurface = NSColor(hex: "#463E41")

    static func adjusted(_ color: NSColor, isDark: Bool, target: CGFloat = 4.5) -> NSColor {
        let surface = isDark ? darkSurface : lightSurface
        let extreme: NSColor = isDark ? .white : .black
        guard let base = color.usingColorSpace(.sRGB) else { return color }
        for step in stride(from: 0.0, through: 1.0, by: 0.04) {
            if let candidate = base.blended(withFraction: step, of: extreme),
               ratio(candidate, surface) >= target { return candidate }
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

// MARK: - NSAppearance helper

extension NSAppearance {
    /// Retourne `true` si l'apparence est sombre.
    var isDark: Bool {
        bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }
}

// MARK: - NSColor(hex:)

extension NSColor {
    convenience init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
        var rgb: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&rgb)
        let r = CGFloat((rgb >> 16) & 0xFF) / 255.0
        let g = CGFloat((rgb >> 8) & 0xFF) / 255.0
        let b = CGFloat(rgb & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b, alpha: 1.0)
    }
}

// MARK: - Color(hex:)

extension Color {
    /// Initialise une Color SwiftUI depuis un code hex (#RRGGBB ou RRGGBB).
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
        var rgb: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&rgb)
        let r = Double((rgb >> 16) & 0xFF) / 255.0
        let g = Double((rgb >> 8) & 0xFF) / 255.0
        let b = Double(rgb & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }
}
