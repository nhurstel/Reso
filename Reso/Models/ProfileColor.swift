import SwiftUI

// MARK: - ProfileColor
// Palette de couleurs prédéfinies pour les profils réseau.

enum ProfileColor: String, CaseIterable, Codable, Identifiable {
    case blue    = "blue"
    case red     = "red"
    case orange  = "orange"
    case yellow  = "yellow"
    case green   = "green"
    case purple  = "purple"
    case pink    = "pink"
    case teal    = "teal"
    case indigo  = "indigo"
    case brown   = "brown"
    case gray    = "gray"

    /// Couleurs proposées. Rouge, orange, jaune et vert sont réservés aux états.
    static let available: [ProfileColor] = [.blue, .indigo, .purple, .pink, .teal, .brown, .gray]

    var id: String { rawValue }

    var isAvailable: Bool { Self.available.contains(self) }

    /// Une couleur réservée aux états, enregistrée par une version antérieure, est affichée à l'encre.
    var color: Color {
        switch self {
        case .blue:   return DashboardTheme.readable(.blue)
        case .purple: return DashboardTheme.readable(.purple)
        // Magenta : assombri ou éclairci, le rose du système se confond avec l'état critique.
        case .pink:   return DashboardTheme.readable(Color(red: 0.85, green: 0.1, blue: 0.75))
        case .teal:   return DashboardTheme.readable(Color(red: 0, green: 0.55, blue: 0.7))
        case .indigo: return DashboardTheme.readable(.indigo)
        case .brown:  return DashboardTheme.readable(.brown)
        case .gray:   return DashboardTheme.readable(.gray)
        case .red, .orange, .yellow, .green: return DashboardTheme.ink
        }
    }

    var label: String {
        switch self {
        case .blue:   return "Bleu"
        case .red:    return "Rouge"
        case .orange: return "Orange"
        case .yellow: return "Jaune"
        case .green:  return "Vert"
        case .purple: return "Violet"
        case .pink:   return "Rose"
        case .teal:   return "Turquoise"
        case .indigo: return "Indigo"
        case .brown:  return "Marron"
        case .gray:   return "Gris"
        }
    }
}
