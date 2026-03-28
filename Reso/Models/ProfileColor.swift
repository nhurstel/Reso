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

    var id: String { rawValue }

    var color: Color {
        switch self {
        case .blue:   return .blue
        case .red:    return .red
        case .orange: return .orange
        case .yellow: return .yellow
        case .green:  return .green
        case .purple: return .purple
        case .pink:   return .pink
        case .teal:   return .teal
        case .indigo: return .indigo
        case .brown:  return .brown
        case .gray:   return .gray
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
