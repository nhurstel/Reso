import SwiftUI

// MARK: - Glassmorphism Card Modifier

/// Glassmorphism adaptatif : material blur + overlay lumineux + bordure glow + ombre chaude.
/// S'adapte automatiquement au mode clair/sombre.
struct GlassCardModifier: ViewModifier {
    var padding: CGFloat = DashboardTheme.contentPadding
    var cornerRadius: CGFloat = DashboardTheme.cardRadius
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background {
                if colorScheme == .dark {
                    // Dark mode : glassmorphism classique
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .fill(.ultraThinMaterial)
                } else {
                    // Light mode : fond solide blanc légèrement transparent + ombre douce
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .fill(Color.white.opacity(0.85))
                }
            }
            .overlay {
                if colorScheme == .dark {
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .fill(
                            LinearGradient(
                                colors: [Color.white.opacity(0.08), Color.white.opacity(0.02)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .allowsHitTesting(false)
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius)
                    .strokeBorder(
                        LinearGradient(
                            colors: colorScheme == .dark
                                ? [Color.white.opacity(0.18), Color.white.opacity(0.04)]
                                : [Color.black.opacity(0.06), Color.black.opacity(0.03)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: colorScheme == .dark ? 0.5 : 1
                    )
                    .allowsHitTesting(false)
            }
            .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.25 : 0.06), radius: colorScheme == .dark ? 8 : 3, x: 0, y: colorScheme == .dark ? 4 : 2)
            .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.1 : 0.02), radius: 1, x: 0, y: 1)
    }
}

/// Legacy compat — redirects to GlassCardModifier
struct DashboardCardModifier: ViewModifier {
    var padding: CGFloat = DashboardTheme.contentPadding

    func body(content: Content) -> some View {
        content
            .modifier(GlassCardModifier(padding: padding))
    }
}

extension View {
    func dashboardCard(padding: CGFloat = 24) -> some View {
        modifier(GlassCardModifier(padding: padding))
    }

    func glassCard(padding: CGFloat = 24, cornerRadius: CGFloat = DashboardTheme.cardRadius) -> some View {
        modifier(GlassCardModifier(padding: padding, cornerRadius: cornerRadius))
    }

    /// Surface de fond glass subtile (pour sidebar, panels).
    func glassSurface() -> some View {
        self
            .background {
                Rectangle()
                    .fill(DashboardTheme.surfaceBase.opacity(0.8))
                    .background(.ultraThinMaterial)
            }
    }
}

// MARK: - Glow Accent Border

/// Bordure accent glow pour les éléments sélectionnés/actifs.
struct GlowBorderModifier: ViewModifier {
    var color: Color = DashboardTheme.accent
    var cornerRadius: CGFloat = DashboardTheme.cardRadius
    var lineWidth: CGFloat = 1

    func body(content: Content) -> some View {
        content
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius)
                    .strokeBorder(color.opacity(0.4), lineWidth: lineWidth)
            }
            .shadow(color: color.opacity(0.15), radius: 8, x: 0, y: 0)
    }
}

extension View {
    func glowBorder(color: Color = DashboardTheme.accent, cornerRadius: CGFloat = DashboardTheme.cardRadius) -> some View {
        modifier(GlowBorderModifier(color: color, cornerRadius: cornerRadius))
    }
}

// MARK: - Dashboard TextField

/// TextField avec fond glass et bordure subtile — adaptatif.
struct DashboardTextField: View {
    let placeholder: String
    @Binding var text: String
    var icon: String? = nil
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 8) {
            if let icon {
                Image(systemName: icon)
                    .foregroundStyle(DashboardTheme.textTertiary)
                    .font(.caption)
            }
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .foregroundStyle(DashboardTheme.textPrimary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background {
            if colorScheme == .dark {
                RoundedRectangle(cornerRadius: DashboardTheme.inputRadius)
                    .fill(.ultraThinMaterial)
            } else {
                RoundedRectangle(cornerRadius: DashboardTheme.inputRadius)
                    .fill(Color.white.opacity(0.9))
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: DashboardTheme.inputRadius)
                .strokeBorder(DashboardTheme.subtleBorder, lineWidth: 0.5)
        )
    }
}

// MARK: - Button Styles

/// Réactions communes aux trois styles : survol, pression, état désactivé.
private struct ButtonInteraction: ViewModifier {
    let isPressed: Bool
    @Binding var isHovered: Bool
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        let isStill = DashboardTheme.prefersReducedMotion
        content
            .opacity(isEnabled ? 1 : 0.45)
            .scaleEffect(isPressed && !isStill ? 0.97 : 1)
            .animation(isStill ? nil : .easeOut(duration: 0.15), value: isPressed)
            .animation(isStill ? nil : .easeOut(duration: 0.2), value: isHovered)
            .onHover { isHovered = $0 }
    }
}

/// Bouton principal corail : fond gradient accent, texte foncé, glow subtil.
struct DashboardPrimaryButtonStyle: ButtonStyle {
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.callout.weight(.semibold))
            .foregroundStyle(DashboardTheme.onAccent)
            .padding(.horizontal, 18)
            .padding(.vertical, 9)
            .background(
                LinearGradient(
                    colors: configuration.isPressed
                        ? [DashboardTheme.accent.opacity(0.85), DashboardTheme.accent.opacity(0.75)]
                        : (isHovered
                            ? [DashboardTheme.accentHover, DashboardTheme.accent]
                            : [DashboardTheme.accent, DashboardTheme.accent.opacity(0.85)]),
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                in: RoundedRectangle(cornerRadius: DashboardTheme.buttonRadius)
            )
            .shadow(color: DashboardTheme.accent.opacity(isHovered ? 0.35 : 0.2), radius: isHovered ? 8 : 4, x: 0, y: 2)
            .modifier(ButtonInteraction(isPressed: configuration.isPressed, isHovered: $isHovered))
    }
}

/// Bouton secondaire glass : fond transparent glass, bordure accent.
struct DashboardSecondaryButtonStyle: ButtonStyle {
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.callout.weight(.medium))
            .foregroundStyle(DashboardTheme.accentText)
            .padding(.horizontal, 18)
            .padding(.vertical, 9)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: DashboardTheme.buttonRadius))
            .overlay(
                RoundedRectangle(cornerRadius: DashboardTheme.buttonRadius)
                    .strokeBorder(
                        DashboardTheme.accent.opacity(isHovered ? 0.5 : 0.25),
                        lineWidth: 0.5
                    )
            )
            .shadow(color: DashboardTheme.accent.opacity(isHovered ? 0.15 : 0), radius: 6, x: 0, y: 0)
            .modifier(ButtonInteraction(isPressed: configuration.isPressed, isHovered: $isHovered))
    }
}

/// Bouton destructif : fond rouge glass, texte rouge.
struct DashboardDestructiveButtonStyle: ButtonStyle {
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.callout.weight(.medium))
            .foregroundStyle(DashboardTheme.destructive)
            .padding(.horizontal, 18)
            .padding(.vertical, 9)
            .background(
                DashboardTheme.destructive.opacity(isHovered ? 0.18 : 0.10),
                in: RoundedRectangle(cornerRadius: DashboardTheme.buttonRadius)
            )
            .overlay(
                RoundedRectangle(cornerRadius: DashboardTheme.buttonRadius)
                    .strokeBorder(DashboardTheme.destructive.opacity(0.3), lineWidth: 0.5)
            )
            .modifier(ButtonInteraction(isPressed: configuration.isPressed, isHovered: $isHovered))
    }
}

// MARK: - Status Dot (animated glow)

/// Point d'état réseau avec pulse glow.
struct StatusDot: View {
    let color: Color
    var isActive: Bool = true
    var size: CGFloat = 8
    /// Nil = masqué de VoiceOver. Fournir un label uniquement aux call sites
    /// qui portent une sémantique utile (ex: statut d'interface réseau).
    var accessibilityLabel: String? = nil
    /// Mettre à false dans les contextes MenuBarExtra : l'animation répétée
    /// cause un drift de sizing du NSPanel et produit une oscillation visible.
    var animated: Bool = true

    @State private var glowPulse = false

    var body: some View {
        let dot = Circle()
            .fill(color)
            .frame(width: size, height: size)
            .shadow(color: isActive ? color.opacity(glowPulse ? 0.65 : 0.15) : .clear, radius: isActive ? 5 : 0)
        Group {
            if let label = accessibilityLabel {
                dot.accessibilityLabel(label)
            } else {
                dot.accessibilityHidden(true)
            }
        }
        .onAppear {
            guard isActive && animated && !DashboardTheme.prefersReducedMotion else { return }
            withAnimation(.easeInOut(duration: 1.5).repeatForever(autoreverses: true)) {
                glowPulse = true
            }
        }
    }
}

// MARK: - Dashboard Divider

/// Divider adaptatif — gradient subtil.
struct DashboardDivider: View {
    var vertical: Bool = false
    @Environment(\.colorScheme) private var colorScheme

    private var colors: [Color] {
        let base: Color = colorScheme == .dark ? .white : .black
        let opacity = colorScheme == .dark ? 0.08 : 0.1
        let edgeOpacity = colorScheme == .dark ? 0.02 : 0.03
        return [base.opacity(edgeOpacity), base.opacity(opacity), base.opacity(edgeOpacity)]
    }

    var body: some View {
        if vertical {
            Rectangle()
                .fill(LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom))
                .frame(width: 1)
        } else {
            Rectangle()
                .fill(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
                .frame(height: 1)
        }
    }
}

// MARK: - Section Header

/// Header de section en majuscules avec accent bar.
struct SectionHeader: View {
    let title: String

    init(_ title: String) {
        self.title = title
    }

    var body: some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 1)
                .fill(DashboardTheme.accent.opacity(0.5))
                .frame(width: 2, height: 10)
            Text(title.uppercased())
                .font(.caption.weight(.bold))
                .tracking(1.2)
                .foregroundStyle(DashboardTheme.textTertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, DashboardTheme.componentSpacing)
        .padding(.top, 20)
        .padding(.bottom, 4)
    }
}

// MARK: - Dashboard Search Bar

/// Barre de recherche glass — adaptative.
struct DashboardSearchBar: View {
    @Binding var text: String
    @FocusState private var isFocused: Bool
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(isFocused ? DashboardTheme.accentText : DashboardTheme.textTertiary)
                .font(.caption)
            TextField("Rechercher…", text: $text)
                .textFieldStyle(.plain)
                .foregroundStyle(DashboardTheme.textPrimary)
                .focused($isFocused)
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(DashboardTheme.textTertiary)
                        .font(.caption)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: DashboardTheme.inputRadius))
        .overlay(
            RoundedRectangle(cornerRadius: DashboardTheme.inputRadius)
                .strokeBorder(
                    isFocused
                        ? DashboardTheme.accent.opacity(0.4)
                        : (colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.08)),
                    lineWidth: 0.5
                )
        )
        .animation(DashboardTheme.prefersReducedMotion ? nil : .easeOut(duration: 0.2), value: isFocused)
    }
}

// MARK: - Reso Logo

/// Logo RESO : trois cercles superposés (corail, pêche, rouge doux).
struct ResoLogo: View {
    var size: CGFloat = 32

    private var radius: CGFloat { size * 0.23 }

    var body: some View {
        ZStack {
            Circle()
                .fill(DashboardTheme.brandCorail)
                .opacity(0.85)
                .frame(width: radius * 2, height: radius * 2)
                .offset(x: -size * 0.115, y: -size * 0.105)

            Circle()
                .fill(DashboardTheme.brandPeach)
                .opacity(0.9)
                .frame(width: radius * 2, height: radius * 2)
                .offset(x: size * 0.115, y: -size * 0.105)

            Circle()
                .fill(DashboardTheme.brandRed)
                .opacity(0.7)
                .frame(width: radius * 2, height: radius * 2)
                .offset(x: 0, y: size * 0.105)
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Logo Reso")
    }
}

// MARK: - Pill Badge

/// Badge capsule glass.
struct PillBadge: View {
    let text: String
    var color: Color = DashboardTheme.accent

    var body: some View {
        Text(text)
            .font(.caption2.weight(.bold))
            .foregroundStyle(DashboardTheme.readable(color))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.12), in: Capsule())
            .overlay(Capsule().strokeBorder(color.opacity(0.2), lineWidth: 0.5))
    }
}

// MARK: - Mono Text (for technical data)

/// Texte monospace pour IP, MAC, etc.
struct MonoText: View {
    let text: String
    var color: Color = DashboardTheme.textPrimary
    var size: CGFloat = 13

    var body: some View {
        Text(text)
            .font(.system(size: size, design: .monospaced))
            .foregroundStyle(color)
            .textSelection(.enabled)
    }
}

// MARK: - NSPasteboard helper

extension String {
    /// Copie cette chaîne dans le presse-papiers système.
    func copyToPasteboard() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(self, forType: .string)
    }
}

// MARK: - Symbol replace transition (macOS 14+)

/// Applique `.contentTransition(.symbolEffect(.replace))` sur macOS 14+,
/// sans transition visible sur macOS 13.
struct SymbolReplaceTransitionModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 14.0, *) {
            content.contentTransition(.symbolEffect(.replace))
        } else {
            content
        }
    }
}
