import SwiftUI

// MARK: - ProfileColor
// Predefined color palette for network profiles.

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

    /// Available colors. Red, orange, yellow and green are reserved for states.
    static let available: [ProfileColor] = [.blue, .indigo, .purple, .pink, .teal, .brown, .gray]

    var id: String { rawValue }

    var isAvailable: Bool { Self.available.contains(self) }

    /// A color reserved for states, saved by an earlier version, is shown in ink.
    var color: Color {
        switch self {
        case .blue:   return DashboardTheme.readable(.blue)
        case .purple: return DashboardTheme.readable(.purple)
        // Magenta: once darkened or lightened, the system pink looks like the critical state.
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
        case .blue:   return String(localized: "Blue")
        case .red:    return String(localized: "Red")
        case .orange: return String(localized: "Orange")
        case .yellow: return String(localized: "Yellow")
        case .green:  return String(localized: "Green")
        case .purple: return String(localized: "Purple")
        case .pink:   return String(localized: "Pink")
        case .teal:   return String(localized: "Teal")
        case .indigo: return String(localized: "Indigo")
        case .brown:  return String(localized: "Brown")
        case .gray:   return String(localized: "Gray")
        }
    }
}
