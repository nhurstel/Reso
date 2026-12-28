import SwiftUI

// MARK: - SplashScreen

struct SplashScreen: View {
    let onDismiss: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var circlesReady  = false
    @State private var textReady     = false
    @State private var creditsReady  = false
    @State private var dismissing    = false

    var body: some View {
        ZStack {
            DashboardTheme.background
                .ignoresSafeArea()

            VStack(spacing: 0) {
                Spacer()

                // Logo animé
                SplashLogo(appeared: circlesReady, reduceMotion: reduceMotion)
                    .padding(.bottom, 32)

                // Nom de l'app
                Text("reso")
                    .font(.system(size: 52, weight: .semibold))
                    .tracking(9)
                    .foregroundStyle(
                        LinearGradient(
                            colors: [DashboardTheme.brandCorail, DashboardTheme.brandPeach],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .opacity(textReady ? 1 : 0)
                    .offset(y: textReady ? 0 : (reduceMotion ? 0 : 14))
                    .padding(.bottom, 48)

                // Version + crédits — lus depuis Info.plist (source unique)
                VStack(spacing: 5) {
                    Text("version : \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—")")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(DashboardTheme.textTertiary)
                    Text(Bundle.main.infoDictionary?["NSHumanReadableCopyright"] as? String ?? "")
                        .font(.system(size: 10, weight: .regular))
                        .foregroundStyle(DashboardTheme.textTertiary.opacity(0.6))
                }
                .opacity(creditsReady ? 1 : 0)

                Spacer()
            }
        }
        .opacity(dismissing ? 0 : 1)
        .scaleEffect(dismissing ? (reduceMotion ? 1 : 1.025) : 1)
        .onAppear { runSequence() }
    }

    // MARK: - Séquence d'animation

    /// Une seconde environ : l'écran masque l'app, il ne doit pas faire attendre.
    private func runSequence() {
        let fast = reduceMotion

        // Cercles
        after(fast ? 0 : 0.05) {
            withAnimation(fast ? .easeOut(duration: 0.15) : .spring(response: 0.6, dampingFraction: 0.68)) {
                circlesReady = true
            }
        }
        // Texte
        after(fast ? 0.05 : 0.2) {
            withAnimation(fast ? .easeOut(duration: 0.15) : .easeOut(duration: 0.45)) {
                textReady = true
            }
        }
        // Crédits
        after(fast ? 0.1 : 0.35) {
            withAnimation(fast ? .easeOut(duration: 0.15) : .easeOut(duration: 0.4)) {
                creditsReady = true
            }
        }
        // Départ
        after(fast ? 0.6 : 0.95) {
            withAnimation(fast ? .easeOut(duration: 0.2) : .easeInOut(duration: 0.35)) {
                dismissing = true
            }
        }
        after(fast ? 0.8 : 1.2) {
            onDismiss()
        }
    }

    private func after(_ delay: Double, _ block: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: block)
    }
}

// MARK: - SplashLogo
// Les trois cercles partent du centre (offset 0) et s'épanouissent
// vers leurs positions finales avec un spring staggeré.

struct SplashLogo: View {
    let appeared: Bool
    let reduceMotion: Bool

    private let size: CGFloat  = 100
    private var r: CGFloat     { size * 0.23 }

    var body: some View {
        ZStack {
            // Halo de fond
            Circle()
                .fill(DashboardTheme.brandCorail.opacity(0.1))
                .frame(width: size * 1.5, height: size * 1.5)
                .opacity(appeared ? 1 : 0)
                .animation(
                    reduceMotion ? .easeOut(duration: 0.2) : .easeOut(duration: 1.0).delay(0.25),
                    value: appeared
                )

            // Cercle corail — haut gauche
            Circle()
                .fill(DashboardTheme.brandCorail)
                .opacity(appeared ? 0.85 : 0)
                .frame(width: r * 2, height: r * 2)
                .offset(
                    x: appeared ? -size * 0.115 : 0,
                    y: appeared ? -size * 0.105 : 0
                )
                .shadow(
                    color: DashboardTheme.brandCorail.opacity(appeared ? 0.45 : 0),
                    radius: 12
                )
                .animation(
                    reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.55, dampingFraction: 0.66).delay(0.00),
                    value: appeared
                )

            // Cercle pêche — haut droit
            Circle()
                .fill(DashboardTheme.brandPeach)
                .opacity(appeared ? 0.9 : 0)
                .frame(width: r * 2, height: r * 2)
                .offset(
                    x: appeared ? size * 0.115 : 0,
                    y: appeared ? -size * 0.105 : 0
                )
                .animation(
                    reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.55, dampingFraction: 0.66).delay(0.10),
                    value: appeared
                )

            // Cercle rouge — bas
            Circle()
                .fill(DashboardTheme.brandRed)
                .opacity(appeared ? 0.7 : 0)
                .frame(width: r * 2, height: r * 2)
                .offset(
                    x: 0,
                    y: appeared ? size * 0.105 : 0
                )
                .animation(
                    reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.55, dampingFraction: 0.66).delay(0.20),
                    value: appeared
                )
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
