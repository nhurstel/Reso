import SwiftUI

// MARK: - DiagnosticView
// Outils de diagnostic réseau : Ping, DNS Lookup, IP Externe

struct DiagnosticView: View {
    @StateObject private var vm = DiagnosticViewModel()

    var body: some View {
        VStack(spacing: 0) {
            // Header + sélecteur
            HStack {
                Text("Diagnostic")
                    .font(.title3.bold())
                    .foregroundStyle(DashboardTheme.textPrimary)
                Spacer()
            }
            .padding(.horizontal, DashboardTheme.contentPadding)
            .padding(.vertical, 12)

            // Tab bar glass
            HStack(spacing: 4) {
                ForEach(DiagnosticViewModel.DiagnosticTab.allCases) { tab in
                    DiagnosticTabButton(
                        tab: tab,
                        isSelected: vm.selectedTab == tab
                    ) {
                        withAnimation(DashboardTheme.prefersReducedMotion ? nil : .spring(response: 0.3, dampingFraction: 0.8)) {
                            vm.selectedTab = tab
                        }
                    }
                }
            }
            .padding(.horizontal, DashboardTheme.contentPadding)
            .padding(.bottom, 12)

            DashboardDivider()

            // Contenu de l'onglet
            switch vm.selectedTab {
            case .ping:
                PingView(vm: vm)
            case .traceroute:
                TracerouteView(vm: vm)
            case .dns:
                DNSLookupView(vm: vm)
            case .externalIP:
                ExternalIPView(vm: vm)
            case .speedTest:
                SpeedTestView()
            }
        }
        .background(DashboardTheme.background)
    }
}

// MARK: - Tab Button

struct DiagnosticTabButton: View {
    let tab: DiagnosticViewModel.DiagnosticTab
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: tab.icon)
                    .font(.caption)
                Text(tab.rawValue)
                    .font(.callout.weight(isSelected ? .semibold : .regular))
            }
            .foregroundStyle(isSelected ? DashboardTheme.accentText : DashboardTheme.textSecondary)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: DashboardTheme.buttonRadius)
                    .fill(isSelected ? DashboardTheme.accentDim : (isHovered ? DashboardTheme.hoverFill : .clear))
            )
            .overlay(
                RoundedRectangle(cornerRadius: DashboardTheme.buttonRadius)
                    .strokeBorder(isSelected ? DashboardTheme.accent.opacity(0.3) : .clear, lineWidth: 0.5)
            )
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

// MARK: - PingView

struct PingView: View {
    @ObservedObject var vm: DiagnosticViewModel

    var body: some View {
        VStack(spacing: 12) {
            // Description
            HStack(spacing: 8) {
                Image(systemName: "info.circle")
                    .font(.caption)
                    .foregroundStyle(DashboardTheme.accentText)
                Text("Envoi de paquets ICMP vers un hôte. Mesure de la latence et des pertes de paquets.")
                    .font(.caption)
                    .foregroundStyle(DashboardTheme.textSecondary)
                Spacer()
            }
            .padding(.horizontal, DashboardTheme.contentPadding)

            // Barre de contrôle
            HStack(spacing: 8) {
                DashboardTextField(placeholder: "Nom d’hôte ou adresse IP (exemples : google.com, 8.8.8.8)", text: $vm.pingHost)
                    .onSubmit { vm.startPing() }

                Stepper("x\(vm.pingCount)", value: $vm.pingCount, in: 1...100)
                    .foregroundStyle(DashboardTheme.textSecondary)
                    .frame(width: 100)
                    .help("Nombre de paquets à envoyer")

                if vm.isPinging {
                    Button("Arrêter") { vm.stopPing() }
                        .buttonStyle(DashboardDestructiveButtonStyle())
                        .help("Arrêter le ping en cours")
                } else {
                    Button("Lancer") { vm.startPing() }
                        .buttonStyle(DashboardPrimaryButtonStyle())
                        .disabled(vm.pingHost.trimmingCharacters(in: .whitespaces).isEmpty)
                        .help("Lancer le ping vers l’hôte indiqué")
                }
            }
            .padding(.horizontal, DashboardTheme.contentPadding)

            // Sortie temps réel
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(vm.pingOutput.enumerated()), id: \.offset) { idx, line in
                            Text(line)
                                .font(.system(.caption, design: .monospaced))
                                .textSelection(.enabled)
                                .foregroundStyle(pingLineColor(line))
                                .id(idx)
                        }
                    }
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .glassCard(padding: 0)
                .padding(.horizontal, DashboardTheme.contentPadding)
                .onChange(of: vm.pingOutput.count) { _ in
                    if let last = vm.pingOutput.indices.last {
                        withAnimation(DashboardTheme.prefersReducedMotion ? nil : .easeOut(duration: 0.15)) {
                            proxy.scrollTo(last, anchor: .bottom)
                        }
                    }
                }
            }

            if vm.isPinging {
                ProgressView()
                    .controlSize(.small)
                    .tint(DashboardTheme.accent)
                    .padding(.bottom, 8)
            }
        }
        .padding(.vertical)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func pingLineColor(_ line: String) -> Color {
        if line.hasPrefix("---") { return DashboardTheme.textTertiary }
        if line.contains("timeout") || line.contains("Unreachable") { return DashboardTheme.destructive }
        return DashboardTheme.textPrimary
    }
}

// MARK: - DNSLookupView

struct DNSLookupView: View {
    @ObservedObject var vm: DiagnosticViewModel

    var body: some View {
        VStack(spacing: 12) {
            // Description
            HStack(spacing: 8) {
                Image(systemName: "info.circle")
                    .font(.caption)
                    .foregroundStyle(DashboardTheme.accentText)
                Text("Interrogation des serveurs DNS sur un nom de domaine. Types d’enregistrement : A, AAAA, MX, etc.")
                    .font(.caption)
                    .foregroundStyle(DashboardTheme.textSecondary)
                Spacer()
            }
            .padding(.horizontal, DashboardTheme.contentPadding)

            // Barre de contrôle
            HStack(spacing: 8) {
                DashboardTextField(placeholder: "Nom de domaine (exemple : apple.com)", text: $vm.dnsHost)
                    .onSubmit { vm.performDNSLookup() }

                Picker("Type", selection: $vm.dnsRecordType) {
                    ForEach(DiagnosticViewModel.recordTypes, id: \.self) { type in
                        Text(type).tag(type)
                    }
                }
                .frame(width: 90)
                .help("Type d’enregistrement DNS recherché")

                Button("Rechercher") { vm.performDNSLookup() }
                    .buttonStyle(DashboardPrimaryButtonStyle())
                    .disabled(vm.dnsHost.trimmingCharacters(in: .whitespaces).isEmpty || vm.isLookingUp)
                    .help("Lancer la recherche DNS")
            }
            .padding(.horizontal, DashboardTheme.contentPadding)

            if vm.isLookingUp {
                Spacer()
                ProgressView("Recherche en cours…")
                    .tint(DashboardTheme.accent)
                    .foregroundStyle(DashboardTheme.textSecondary)
                Spacer()
            } else if !vm.dnsResult.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            RoundedRectangle(cornerRadius: 1)
                                .fill(DashboardTheme.accent.opacity(0.5))
                                .frame(width: 2, height: 10)
                            Text("RÉSULTAT — \(vm.dnsRecordType)")
                                .font(.caption.weight(.bold))
                                .tracking(1.2)
                                .foregroundStyle(DashboardTheme.textTertiary)
                        }

                        Text(vm.dnsResult)
                            .font(.system(.body, design: .monospaced))
                            .foregroundStyle(DashboardTheme.textPrimary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding()
                }
                .glassCard(padding: 0)
                .padding(.horizontal, DashboardTheme.contentPadding)
            } else {
                Spacer()
                VStack(spacing: 16) {
                    ZStack {
                        Circle()
                            .fill(DashboardTheme.accent.opacity(0.08))
                            .frame(width: 80, height: 80)
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 32))
                            .foregroundStyle(DashboardTheme.accent.opacity(0.6))
                    }
                    Text("Saisir un nom de domaine et sélectionner le type d’enregistrement")
                        .foregroundStyle(DashboardTheme.textSecondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 300)
                }
                Spacer()

                // Légende des types DNS
                dnsRecordTypeLegend
                    .padding(.horizontal, DashboardTheme.contentPadding)
                    .padding(.bottom, 12)
            }
        }
        .padding(.vertical)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var dnsRecordTypeLegend: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 1)
                    .fill(DashboardTheme.accent.opacity(0.5))
                    .frame(width: 2, height: 10)
                Text("TYPES D’ENREGISTREMENT")
                    .font(.caption.weight(.bold))
                    .tracking(1.2)
                    .foregroundStyle(DashboardTheme.textTertiary)
            }

            LazyVGrid(columns: [
                GridItem(.flexible(), alignment: .leading),
                GridItem(.flexible(), alignment: .leading)
            ], spacing: 6) {
                dnsTypeRow("A", "Adresse IPv4 du domaine")
                dnsTypeRow("AAAA", "Adresse IPv6 du domaine")
                dnsTypeRow("MX", "Serveurs de messagerie")
                dnsTypeRow("NS", "Serveurs DNS faisant autorité")
                dnsTypeRow("TXT", "Texte libre (SPF, DKIM…)")
                dnsTypeRow("CNAME", "Alias vers un autre domaine")
                dnsTypeRow("SOA", "Autorité de la zone DNS")
                dnsTypeRow("PTR", "Nom associé à une adresse IP")
            }
            .glassCard(padding: 12, cornerRadius: 12)
        }
    }

    private func dnsTypeRow(_ type: String, _ desc: String) -> some View {
        HStack(spacing: 6) {
            Text(type)
                .font(.system(.caption, design: .monospaced).bold())
                .foregroundStyle(DashboardTheme.accentText)
                .frame(width: 48, alignment: .leading)
            Text(desc)
                .font(.caption)
                .foregroundStyle(DashboardTheme.textSecondary)
                .lineLimit(1)
        }
    }
}

// MARK: - ExternalIPView

struct ExternalIPView: View {
    @ObservedObject var vm: DiagnosticViewModel

    var body: some View {
        VStack(spacing: 24) {
            // Description
            HStack(spacing: 8) {
                Image(systemName: "info.circle")
                    .font(.caption)
                    .foregroundStyle(DashboardTheme.accentText)
                Text("Adresse IP visible depuis Internet, obtenue auprès d’un service externe.")
                    .font(.caption)
                    .foregroundStyle(DashboardTheme.textSecondary)
                Spacer()
            }
            .padding(.horizontal, DashboardTheme.contentPadding)
            .padding(.top, 12)

            Spacer()

            ZStack {
                Circle()
                    .fill(DashboardTheme.accent.opacity(0.08))
                    .frame(width: 100, height: 100)
                Image(systemName: "globe")
                    .font(.system(size: 42))
                    .foregroundStyle(DashboardTheme.accent.opacity(0.6))
                    .symbolRenderingMode(.hierarchical)
            }

            if vm.isFetchingIP {
                ProgressView("Recherche de l’adresse IP publique…")
                    .tint(DashboardTheme.accent)
                    .foregroundStyle(DashboardTheme.textSecondary)
            } else if !vm.externalIP.isEmpty {
                VStack(spacing: 12) {
                    Text("Adresse IP publique")
                        .font(.headline)
                        .foregroundStyle(DashboardTheme.textSecondary)

                    MonoText(text: vm.externalIP, color: DashboardTheme.accent, size: 28)

                    Button {
                        vm.externalIP.copyToPasteboard()
                    } label: {
                        Label("Copier", systemImage: "doc.on.doc")
                    }
                    .buttonStyle(DashboardSecondaryButtonStyle())
                    .help("Copier l’adresse IP dans le presse-papiers")
                }
                .glassCard(padding: 24, cornerRadius: 20)
                .padding(.horizontal, 80)
            } else {
                Text("Adresse IP publique non déterminée")
                    .foregroundStyle(DashboardTheme.textSecondary)
            }

            Button(vm.externalIP.isEmpty ? "Obtenir l’adresse IP publique" : "Actualiser") {
                vm.fetchExternalIP()
            }
            .buttonStyle(DashboardPrimaryButtonStyle())
            .disabled(vm.isFetchingIP)
            .help("Obtenir l’adresse IP publique auprès d’un service externe")

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Preview

#Preview {
    DiagnosticView()
        .frame(width: 700, height: 500)
}
