import SwiftUI

// MARK: - StatusLevel

/// États de la charte, du plus grave au moins grave. Le symbole accompagne toujours un texte.
enum StatusLevel: Int, Comparable {
    case critical, lost, alert, stale, unknown, empty, normal

    /// Couleur du symbole hors d'un fond plein.
    var symbolColor: Color {
        switch self {
        case .critical:               return DashboardTheme.critical
        case .alert:                  return DashboardTheme.alert
        case .stale:                  return DashboardTheme.secondary
        case .normal:                 return DashboardTheme.ok
        case .lost, .unknown, .empty: return DashboardTheme.ink
        }
    }

    /// Couleur du texte hors d'un fond plein. L'état OK ne colore que son symbole.
    var textColor: Color { self == .normal ? DashboardTheme.ink : symbolColor }

    var isEmphasized: Bool { self <= .alert }

    static func < (lhs: StatusLevel, rhs: StatusLevel) -> Bool { lhs.rawValue < rhs.rawValue }
}

// MARK: - StatusSymbol

/// ■ critique, × connexion perdue, ▲ alerte, ◇ périmé, ? inconnu, ○ aucune donnée, ● OK.
/// Formes dessinées : les caractères correspondants n'ont pas la même taille.
struct StatusSymbol: View {
    let level: StatusLevel
    @Environment(\.support) private var support

    private static let size: CGFloat = 9
    private static let outline: CGFloat = 1.25

    var body: some View {
        Group {
            switch level {
            case .critical: Rectangle()
            case .lost:     Cross().stroke(lineWidth: 2)
            case .alert:    Triangle()
            case .stale:    Diamond().stroke(lineWidth: Self.outline)
            case .unknown:  Text("?").bold().fixedSize()
            case .empty:    Circle().strokeBorder(lineWidth: Self.outline)
            case .normal:   Circle()
            }
        }
        .foregroundStyle(support.isFilled ? support.ink : level.symbolColor)
        .frame(width: Self.size, height: Self.size)
        .alignmentGuide(.firstTextBaseline) { $0[.bottom] }
        .accessibilityHidden(true)
    }
}

// MARK: - StatusLabel

/// Symbole et texte d'un état. L'alerte est une étiquette ambre sur fond clair.
struct StatusLabel: View {
    let level: StatusLevel
    let text: String
    @Environment(\.support) private var support

    init(_ level: StatusLevel, _ text: String) {
        self.level = level
        self.text = text
    }

    private var hasTag: Bool { level == .alert && !support.isFilled }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            StatusSymbol(level: level)
            Text(text)
        }
        .foregroundStyle(support.isFilled ? support.ink : level.textColor)
        .fontWeight(level.isEmphasized ? .bold : nil)
        .background {
            if hasTag {
                RoundedRectangle(cornerRadius: 2).fill(DashboardTheme.alertFill).padding(-3)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Formes

private struct Triangle: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.midX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.closeSubpath()
        }
    }
}

private struct Diamond: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.midX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.midY))
            path.closeSubpath()
        }
    }
}

private struct Cross: Shape {
    func path(in rect: CGRect) -> Path {
        let area = rect.insetBy(dx: 1, dy: 1)
        return Path { path in
            path.move(to: CGPoint(x: area.minX, y: area.minY))
            path.addLine(to: CGPoint(x: area.maxX, y: area.maxY))
            path.move(to: CGPoint(x: area.maxX, y: area.minY))
            path.addLine(to: CGPoint(x: area.minX, y: area.maxY))
        }
    }
}
