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
- **Dépendance externe :** Sparkle uniquement (mises à jour)

## Commandes

```bash
# Régénérer le projet Xcode après ajout/suppression de fichiers
xcodegen generate

# Build
xcodebuild build -project Reso.xcodeproj -scheme Reso -configuration Debug -destination 'platform=macOS' CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO

# Tests
xcodebuild test -project Reso.xcodeproj -scheme Reso -configuration Debug -destination 'platform=macOS' CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO
```

## Architecture

```
Reso/
├── App/                    # Point d'entrée (ResoApp.swift), AppEnvironment (détection des tests)
├── Models/                 # Modèles de données
│   ├── NetworkProfile.swift      # Profil réseau (IPv4, IPv6, DNS, Proxy, AutoSwitch)
│   ├── NetworkInterface.swift    # Interface réseau active
│   ├── ActiveProfiles.swift      # Déduit le profil actif de chaque interface
│   ├── NetworkConfigSnapshot.swift # Entrée d'historique
│   ├── MonitoringSample.swift    # Échantillon monitoring + MonitoringStats
│   ├── TracerouteHop.swift       # Hop traceroute parsé
│   ├── WoLDevice.swift           # Appareil Wake-on-LAN
│   ├── LANHost.swift             # Hôte réseau scanné
│   └── ProfileColor.swift        # Enum 11 couleurs
├── Services/               # Logique métier
│   ├── ServiceContainer.swift    # DI container (possède tous les services)
│   ├── NetworkService.swift      # Détection interfaces (getifaddrs, SCDynamicStore)
│   ├── NetworkState.swift        # Passerelle, DNS, lien et mode d'adressage par service (analyse pure)
│   ├── NetworkApplier.swift      # Application profils, une opération à la fois
│   ├── NetworkCommandPlanner.swift # Profil → commandes networksetup, et commandes de retour arrière
│   ├── NetworkSetupExecutor.swift # Exécution d'un lot (sudo ou une seule invite administrateur)
│   ├── ServiceConfiguration.swift # Réglages enregistrés d'un service, lus avant modification
│   ├── Validation.swift          # IPValidator, ProfileValidator (formulaire, import, application)
│   ├── ProcessRunner.swift       # Seul point de lancement de processus (délai, annulation)
│   ├── PrivilegedShell.swift     # Script administrateur et échappement
│   ├── EncryptedStore.swift      # Persistance chiffrée commune (sauvegarde, erreurs de lecture)
│   ├── ProfileStore.swift        # Profils
│   ├── HistoryStore.swift        # Historique des applications
│   ├── MonitoringService.swift   # Monitoring temps réel (1Hz sampling)
│   ├── ThroughputMeter.swift     # Compteurs 32 bits → débit et volume
│   ├── WidgetPublisher.swift     # Seul à écrire les données du widget
│   ├── DiagnosticService.swift   # Ping, DNS lookup, IP externe, traceroute
│   ├── AutoSwitchService.swift   # Switch auto par SSID
│   ├── WiFiState.swift           # État Wi-Fi et détection des changements
│   ├── LocationPermissionService.swift # Autorisation requise pour lire le SSID (macOS 14+)
│   ├── UpdaterService.swift      # Mises à jour (Sparkle)
│   ├── WoLService.swift          # Envoi magic packets UDP
│   ├── WoLStore.swift            # Persistance appareils WoL
│   ├── LANScannerService.swift   # Scan ARP du réseau local
│   ├── EncryptionService.swift   # AES-256-GCM
│   ├── KeychainService.swift     # Stockage clés
│   └── QuickAccess.swift         # Accès rapide : règle sudoers, installation, état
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
└── WidgetData.swift              # Modèle données widget

ResoTests/                  # Tests unitaires (aucun accès au trousseau, aux vrais profils ni à la configuration réseau)
```

## Conventions

- **Langue UI :** Français (labels, messages, commentaires)
- **Langue code :** Anglais (noms de variables, fonctions, types)
- **Style :** MARK sections, pas de `!` force unwrap, pas de `fatalError` en production
- **Thème :** Tons chauds corail/pêche (#FF9A76, #FFDBC1, #F76E6E), glassmorphism
- **Composants :** Toujours utiliser `DashboardTheme.*` pour couleurs/métriques et les composants de `DashboardComponents.swift` (glassCard, PillBadge, MonoText, SectionHeader, etc.)
- **Contraste :** texte coloré avec `accentText`, texte sur fond corail avec `onAccent` (vérifié par `ContrastTests`)
- **Accessibilité :** un élément cliquable est un `Button`, pas un `onTapGesture`. Respecter `accessibilityReduceMotion` via `DashboardTheme.prefersReducedMotion`
- **Sécurité :** Échapper les arguments shell avec POSIX single-quoting, jamais d'interpolation directe

## Points d'attention

- Après ajout/suppression de fichiers Swift, toujours lancer `xcodegen generate`
- Le widget ne peut pas utiliser App Groups (pas de provisioning) → `UserDefaults(suiteName:)`, lu grâce à l'exception `shared-preference.read-only` de son sandbox
- Version : `MARKETING_VERSION` et `CURRENT_PROJECT_VERSION` dans `project.yml` ; le second doit augmenter à chaque release (Sparkle)
- Info.plist et `.entitlements` sont générés par XcodeGen : modifier `project.yml`, pas ces fichiers
- Tests : `StorageLocation.ephemeral()`, `NetworkApplier.test()`, `NetworkService.simulated()` ; jamais `UserDefaults.standard`
- Changer les règles sudoers → incrémenter `QuickAccessRules.version`
- Les commandes réseau (`networksetup`) nécessitent sudo → `NetworkApplier` gère l'escalade
- L'app n'est pas sandboxée (nécessaire pour l'accès réseau bas niveau)
- Le scheme par défaut dans `project.yml` est "Reso" (pas le widget)
