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
        appearance.isDark ? NSColor(hex: "#A89E9E") : NSColor(hex: "#7A6E6E")
    })

    static let textTertiary = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.isDark ? NSColor(hex: "#6B6165") : NSColor(hex: "#857A7A")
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

    static let destructive    = Color(hex: "#EF5350")
    static let success        = Color(hex: "#66BB6A")
    static let warning        = Color(hex: "#FFD54F")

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
