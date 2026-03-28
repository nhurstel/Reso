# Reso — macOS Network Configuration Manager

## Projet

App macOS native (SwiftUI) pour gérer les configurations réseau : profils IP/DNS/Proxy, monitoring temps réel, diagnostic, Wake-on-LAN, scanner LAN, widgets.

**Pas de Developer ID / App Store.** L'app est signée ad-hoc (`CODE_SIGN_IDENTITY: "-"`). Pas d'App Groups — le partage widget utilise `UserDefaults(suiteName: "com.reso.shared")`.

## Stack technique

- **Langage :** Swift 5.9, SwiftUI
- **Target :** macOS 13.0+ (widget macOS 14.0+)
- **Build :** XcodeGen (`project.yml` → `Reso.xcodeproj`)
- **Architecture :** MVVM + ServiceContainer (injection de dépendances)
- **UI :** Glassmorphism custom (DashboardTheme, pas de librairie externe)
- **Chiffrement :** AES-256-GCM via CryptoKit + Keychain pour les données persistées
- **Zéro dépendance externe**

## Commandes

```bash
# Régénérer le projet Xcode après ajout/suppression de fichiers
xcodegen generate

# Build
xcodebuild build -project Reso.xcodeproj -scheme Reso -configuration Debug -destination 'platform=macOS' CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO

# Tests (168 tests)
xcodebuild test -project Reso.xcodeproj -scheme Reso -configuration Debug -destination 'platform=macOS' CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO
```

## Architecture

```
Reso/
├── App/                    # Point d'entrée (ResoApp.swift)
├── Models/                 # Modèles de données
│   ├── NetworkProfile.swift      # Profil réseau (IPv4, IPv6, DNS, Proxy, AutoSwitch)
│   ├── NetworkInterface.swift    # Interface réseau active
│   ├── NetworkConfigSnapshot.swift # Entrée d'historique
│   ├── MonitoringSample.swift    # Échantillon monitoring + MonitoringStats
│   ├── TracerouteHop.swift       # Hop traceroute parsé
│   ├── WoLDevice.swift           # Appareil Wake-on-LAN
│   ├── LANHost.swift             # Hôte réseau scanné
│   └── ProfileColor.swift        # Enum 11 couleurs
├── Services/               # Logique métier
│   ├── ServiceContainer.swift    # DI container (possède tous les services)
│   ├── NetworkService.swift      # Détection interfaces (getifaddrs, SCDynamicStore)
│   ├── NetworkApplier.swift      # Application profils (networksetup via sudo)
│   ├── ProfileStore.swift        # Persistance profils (JSON chiffré)
│   ├── HistoryStore.swift        # Historique des applications
│   ├── MonitoringService.swift   # Monitoring temps réel (1Hz sampling)
│   ├── DiagnosticService.swift   # Ping, DNS lookup, IP externe, traceroute
│   ├── AutoSwitchService.swift   # Switch auto par SSID
│   ├── WoLService.swift          # Envoi magic packets UDP
│   ├── WoLStore.swift            # Persistance appareils WoL
│   ├── LANScannerService.swift   # Scan ARP du réseau local
│   ├── EncryptionService.swift   # AES-256-GCM
│   ├── KeychainService.swift     # Stockage clés
│   └── SudoersManager.swift      # Configuration sudoers
├── ViewModels/             # Coordinateurs UI
│   ├── MainViewModel.swift       # Navigation sidebar + SidebarItem enum
│   ├── ProfileViewModel.swift    # CRUD profils
│   ├── ProfileFormViewModel.swift # Formulaire création/édition
│   ├── DiagnosticViewModel.swift # État outils diagnostic
│   ├── LANScannerViewModel.swift # Scanner LAN
│   └── PrivilegeViewModel.swift  # Gestion privilèges sudo
├── Views/                  # Vues SwiftUI
│   ├── Main/MainView.swift       # Layout principal (sidebar + detail)
│   ├── Profiles/                 # Liste, détail, formulaire, comparaison
│   ├── Interfaces/               # Liste interfaces réseau
│   ├── History/                  # Historique (timeline + liste)
│   ├── Diagnostics/              # Ping, traceroute, DNS, IP externe
│   ├── Monitoring/               # Dashboard monitoring temps réel
│   ├── Scanner/                  # Scanner LAN
│   ├── MenuBar/                  # MenuBarExtra (menu bar)
│   ├── Settings/                 # Préférences
│   └── Onboarding/               # Écran de bienvenue
└── Theme/                  # Design system
    ├── DashboardTheme.swift      # Couleurs, métriques, accessibilité
    └── DashboardComponents.swift # Composants réutilisables (glassCard, buttons, etc.)

ResoWidget/                 # Extension WidgetKit (macOS 14+)
├── ResoWidget.swift              # TimelineProvider + configuration
├── SmallWidgetView.swift         # Widget petit (IP + status)
├── MediumWidgetView.swift        # Widget moyen (+ sparkline débit)
├── LargeWidgetView.swift         # Widget grand (+ profils favoris)
└── WidgetResoLogo.swift          # Logo adapté widget

Shared/                     # Code partagé app ↔ widget
├── WidgetData.swift              # Modèle données widget
└── ResoHelperProtocol.swift      # Protocole helper XPC

ResoTests/                  # Tests unitaires (168 tests)
```

## Conventions

- **Langue UI :** Français (labels, messages, commentaires)
- **Langue code :** Anglais (noms de variables, fonctions, types)
- **Style :** MARK sections, pas de `!` force unwrap, pas de `fatalError` en production
- **Thème :** Tons chauds corail/pêche (#FF9A76, #FFDBC1, #F76E6E), glassmorphism
- **Composants :** Toujours utiliser `DashboardTheme.*` pour couleurs/métriques et les composants de `DashboardComponents.swift` (glassCard, PillBadge, MonoText, SectionHeader, etc.)
- **Accessibilité :** Respecter `accessibilityReduceMotion` via `DashboardTheme.prefersReducedMotion`
- **Sécurité :** Échapper les arguments shell avec POSIX single-quoting, jamais d'interpolation directe

## Points d'attention

- Après ajout/suppression de fichiers Swift, toujours lancer `xcodegen generate`
- Le widget ne peut pas utiliser App Groups (pas de provisioning) → `UserDefaults(suiteName:)`
- Les commandes réseau (`networksetup`) nécessitent sudo → `NetworkApplier` gère l'escalade
- L'app n'est pas sandboxée (nécessaire pour l'accès réseau bas niveau)
- Le scheme par défaut dans `project.yml` est "Reso" (pas le widget)
