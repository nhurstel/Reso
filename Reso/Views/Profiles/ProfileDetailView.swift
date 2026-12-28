import SwiftUI

// MARK: - ProfileDetailView

struct ProfileDetailView: View {
    let profile: NetworkProfile
    @EnvironmentObject var profileVM: ProfileViewModel

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                ProfileHeaderView(profile: profile)
                    .glassCard(padding: 20, cornerRadius: 20)
                    .padding(.horizontal, DashboardTheme.contentPadding)

                DetailSection(title: "Configuration IPv4") {
                    DetailRow(label: "Mode", value: profile.ipMode.rawValue, copyable: false)
                    if profile.ipMode == .staticIP {
                        DetailRow(label: "Adresse IP", value: profile.ipAddress, mono: true)
                        DetailRow(label: "Masque", value: profile.subnetDisplay, mono: true)
                        DetailRow(label: "Passerelle", value: profile.gateway.isEmpty ? "—" : profile.gateway, mono: true)
                    }
                }

                DetailSection(title: "DNS") {
                    if profile.dnsServers.isEmpty {
                        DetailRow(label: "Serveurs", value: "Automatique (DHCP)", copyable: false)
                    } else {
                        ForEach(Array(profile.dnsServers.enumerated()), id: \.offset) { idx, server in
                            DetailRow(label: idx == 0 ? "Primaire" : "Secondaire", value: server, mono: true)
                        }
                    }
                    if !profile.searchDomains.isEmpty {
                        DetailRow(label: "Domaines", value: profile.searchDomains.joined(separator: ", "))
                    }
                }

                if profile.proxy.isEnabled {
                    DetailSection(title: "Proxy") {
                        DetailRow(label: "Statut", value: profile.proxyDisplay, copyable: false)
                        if profile.proxy.hasHTTP {
                            DetailRow(label: "HTTP", value: "\(profile.proxy.httpHost):\(profile.proxy.httpPort)", mono: true)
                        }
                        if profile.proxy.hasHTTPS {
                            DetailRow(label: "HTTPS", value: "\(profile.proxy.effectiveHTTPSHost):\(profile.proxy.effectiveHTTPSPort)", mono: true)
                        }
                        if profile.proxy.hasSOCKS {
                            DetailRow(label: "SOCKS", value: "\(profile.proxy.socksHost):\(profile.proxy.socksPort)", mono: true)
                        }
                        if profile.proxy.hasPAC {
                            DetailRow(label: "PAC URL", value: profile.proxy.pacURL, mono: true)
                        }
                        if profile.proxy.hasBypass {
                            DetailRow(label: "Contournement", value: profile.proxy.bypassDomains)
                        }
                    }
                }

                DetailSection(title: "Informations") {
                    DetailRow(label: "Interface", value: profile.interfaceDisplayName, copyable: false)
                    DetailRow(label: "BSD Name", value: profile.interfaceName, mono: true)
                    DetailRow(label: "IPv6", value: profile.ipv6Mode.rawValue, copyable: false)
                    if profile.ipv6Mode == .manual {
                        DetailRow(label: "Adresse IPv6", value: profile.ipv6Address, mono: true)
                        DetailRow(label: "Préfixe", value: "/\(profile.ipv6PrefixLength)", mono: true)
                    }
                    if !profile.groupName.isEmpty {
                        DetailRow(label: "Groupe", value: profile.groupName, copyable: false)
                    }
                    if !profile.notes.isEmpty {
                        DetailRow(label: "Notes", value: profile.notes, copyable: false)
                    }
                    DetailRow(label: "Créé le", value: profile.createdAt.formatted(date: .abbreviated, time: .shortened), copyable: false)
                    DetailRow(label: "Modifié le", value: profile.updatedAt.formatted(date: .abbreviated, time: .shortened), copyable: false)
                }

                if profile.isAutoSwitchEnabled && !profile.autoSwitchSSIDs.isEmpty {
                    DetailSection(title: "AutoSwitch") {
                        DetailRow(label: "Statut", value: "Actif", copyable: false)
                        ForEach(Array(profile.autoSwitchSSIDs.enumerated()), id: \.offset) { idx, ssid in
                            DetailRow(label: idx == 0 ? "SSID" : "SSID \(idx + 1)", value: ssid)
                        }
                    }
                }

                ProfileActionsView(profile: profile)
                    .padding(.horizontal, DashboardTheme.contentPadding)
            }
            .padding(.vertical, DashboardTheme.contentPadding)
        }
        .background(DashboardTheme.background)
    }
}

// MARK: - Header

struct ProfileHeaderView: View {
    let profile: NetworkProfile

    var body: some View {
        HStack(spacing: 16) {
            ZStack {
                RoundedRectangle(cornerRadius: 16)
                    .fill(profile.profileColor.color.opacity(0.12))
                    .frame(width: 56, height: 56)
                Image(systemName: profile.icon)
                    .font(.system(size: 24, weight: .medium))
                    .foregroundStyle(profile.profileColor.color)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(profile.name)
                        .font(.title3.bold())
                        .foregroundStyle(DashboardTheme.textPrimary)
                    if profile.isDefault {
                        PillBadge(text: "Par défaut", color: DashboardTheme.brandPeach)
                    }
                    if profile.isAutoSwitchEnabled {
                        PillBadge(text: "AutoSwitch", color: DashboardTheme.accent)
                    }
                }
                Text("\(profile.interfaceDisplayName) · \(profile.summary)")
                    .font(.callout)
                    .foregroundStyle(DashboardTheme.textSecondary)
                if !profile.groupName.isEmpty {
                    PillBadge(text: profile.groupName, color: DashboardTheme.textSecondary)
                }
            }

            Spacer()
        }
    }
}

// MARK: - Actions

struct ProfileActionsView: View {
    let profile: NetworkProfile
    @EnvironmentObject var profileVM: ProfileViewModel
    @State private var showDeleteConfirmation = false

    var body: some View {
        HStack(spacing: 12) {
            Button {
                profileVM.applyProfile(profile)
            } label: {
                if profileVM.isApplying {
                    ProgressView().controlSize(.small)
                    Text("Application…")
                } else {
                    Label("Appliquer", systemImage: "bolt.fill")
                }
            }
            .buttonStyle(DashboardPrimaryButtonStyle())
            .disabled(profileVM.isApplying)
            .help("Applique ce profil à l'interface \(profile.interfaceName)")

            Button {
                profileVM.editProfile(profile)
            } label: {
                Label("Modifier", systemImage: "pencil")
            }
            .buttonStyle(DashboardSecondaryButtonStyle())
            .help("Ouvrir le formulaire de modification de ce profil")

            Button {
                profileVM.duplicateProfile(profile)
            } label: {
                Label("Dupliquer", systemImage: "doc.on.doc")
            }
            .buttonStyle(DashboardSecondaryButtonStyle())
            .help("Créer une copie de ce profil")

            Button {
                profileVM.exportProfile(profile)
            } label: {
                Label("Exporter", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(DashboardSecondaryButtonStyle())
            .help("Exporter ce profil en fichier JSON")

            Spacer()

            Button {
                showDeleteConfirmation = true
            } label: {
                Label("Supprimer", systemImage: "trash")
            }
            .buttonStyle(DashboardDestructiveButtonStyle())
            .help("Supprimer définitivement ce profil")
        }
        .confirmationDialog(
            "Supprimer « \(profile.name) » ?",
            isPresented: $showDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("Supprimer", role: .destructive) {
                profileVM.deleteProfile(profile)
            }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Cette action est irréversible.")
        }
    }
}

// MARK: - Preview

#Preview {
    ProfileDetailView(
        profile: NetworkProfile(name: "Bureau", interfaceName: "en0", interfaceDisplayName: "Wi-Fi")
    )
    .environmentObject(ProfileViewModel(profileStore: ProfileStore(storage: .ephemeral()), historyStore: HistoryStore(storage: .ephemeral()), applier: .preview(), networkService: NetworkService()))
    .frame(width: 600, height: 700)
}
