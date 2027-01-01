import SwiftUI

// MARK: - StatusLevel

/// States of the style guide, from the most to the least serious. The symbol always comes with a text.
enum StatusLevel: Int, Comparable {
    case critical, lost, alert, stale, unknown, empty, normal

    /// Color of the symbol outside a solid background.
    var symbolColor: Color {
        switch self {
        case .critical:               return DashboardTheme.critical
        case .alert:                  return DashboardTheme.alert
        case .stale:                  return DashboardTheme.secondary
        case .normal:                 return DashboardTheme.ok
        case .lost, .unknown, .empty: return DashboardTheme.ink
        }
    }

    /// Color of the text outside a solid background. The OK state only colors its symbol.
    var textColor: Color { self == .normal ? DashboardTheme.ink : symbolColor }

    var isEmphasized: Bool { self <= .alert }

    static func < (lhs: StatusLevel, rhs: StatusLevel) -> Bool { lhs.rawValue < rhs.rawValue }
}

// MARK: - StatusSymbol

/// ■ critical, × connection lost, ▲ warning, ◇ outdated, ? unknown, ○ no data, ● OK.
/// Drawn shapes: the matching characters do not have the same size.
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

/// Symbol and text of a state. The warning is an amber label on a light background.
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

// MARK: - Shapes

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
