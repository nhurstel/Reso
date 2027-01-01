# Reso — macOS Network Configuration Manager

## Projet

App macOS native (SwiftUI) pour gérer les configurations réseau : profils IP/DNS/Proxy, monitoring temps réel, diagnostic, Wake-on-LAN, scanner LAN, widgets.

**Pas de Developer ID / App Store.** L'app est signée ad-hoc (`CODE_SIGN_IDENTITY: "-"`). Pas d'App Groups — le partage widget utilise `UserDefaults(suiteName: "com.reso.shared")`.

## Stack technique

- **Langage :** Swift 5.9, SwiftUI
- **Target :** macOS 13.0+ (widget macOS 14.0+)
- **Build :** XcodeGen (`project.yml` → `Reso.xcodeproj`)
- **Architecture :** MVVM + ServiceContainer (injection de dépendances)
- **UI :** Charte de Nathan HURSTEL v4.7 (`../charte/CHARTE.md`), traits et états (DashboardTheme, pas de librairie externe)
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
│   ├── AppSettings.swift         # Réglages enregistrés
│   ├── AppError.swift            # Erreurs affichées : cause, puis action
│   ├── AddressSettings.swift     # Adresse, masque et passerelle modifiés dans Interfaces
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
│   ├── NetworkSetupExecutor.swift # Exécution d'un lot : essai direct ; si macOS refuse, service système ou une seule invite administrateur
│   ├── ServiceConfiguration.swift # Réglages enregistrés d'un service, lus avant modification
│   ├── Validation.swift          # IPValidator, ProfileValidator (formulaire, import, application)
│   ├── ProcessRunner.swift       # Seul point de lancement de processus (délai, annulation)
│   ├── PrivilegedShell.swift     # Script administrateur et échappement
│   ├── PrivilegedCommand.swift   # Commande, et liste acceptée par le service (aussi compilé dans ResoService)
│   ├── PrivilegedServiceHandler.swift # Contrat XPC et côté service (aussi compilé dans ResoService)
│   ├── PrivilegedService.swift   # Côté app : identité, connexion, installation du service
│   ├── EncryptedStore.swift      # Persistance chiffrée commune (sauvegarde, erreurs de lecture)
│   ├── ProfileStore.swift        # Profils, et ordre des groupes (groups.resodb, vides compris)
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
│   ├── SpeedTestService.swift    # Mesure du débit (speed.cloudflare.com)
│   ├── PortScannerService.swift  # Analyse des ports TCP courants
│   ├── ProfileImportExport.swift # Fichiers .resoprofile : lecture contrôlée, export
│   ├── BugReporter.swift         # Fichier « Bug report »
│   ├── ResoLogger.swift          # Journal système
│   ├── DebugConsoleService.swift # Messages de la console
│   ├── EncryptionService.swift   # AES-256-GCM
│   ├── KeychainService.swift     # Stockage clés
│   └── LegacySudoersRule.swift   # Suppression de la règle sudoers des versions précédentes
├── ViewModels/             # Coordinateurs UI
│   ├── MainViewModel.swift       # Navigation sidebar + SidebarItem enum
│   ├── ProfileViewModel.swift    # CRUD profils
│   ├── ProfileFormViewModel.swift # Formulaire création/édition
│   ├── DiagnosticViewModel.swift # État outils diagnostic
│   ├── SpeedTestViewModel.swift  # Mesure du débit
│   ├── LANScannerViewModel.swift # Scanner LAN
│   ├── PasswordViewModel.swift   # Réglage « Mot de passe » : état et installation du service
│   └── LegacyRuleViewModel.swift # Bandeau de l'ancienne règle sudoers
├── Views/                  # Vues SwiftUI
│   ├── Main/MainView.swift       # Layout principal (sidebar + detail)
│   ├── Profiles/                 # Liste, détail, formulaire, comparaison, groupes
│   ├── Interfaces/               # Liste interfaces réseau
│   ├── History/                  # Historique (tableau par jour)
│   ├── Diagnostics/              # Ping, traceroute, DNS, IP externe
│   ├── Monitoring/               # Dashboard monitoring temps réel
│   ├── Scanner/                  # Scanner LAN
│   ├── MenuBar/                  # MenuBarExtra (menu bar)
│   ├── Settings/                 # Préférences, fenêtre « À propos »
│   └── Onboarding/               # Écran de bienvenue
└── Theme/                  # Design system
    ├── DashboardTheme.swift      # Couleurs, traits, polices, espacements (aussi compilé dans le widget)
    ├── StatusSymbol.swift        # États ■ ▲ ? ● ○ (aussi compilé dans le widget)
    └── DashboardComponents.swift # Composants : boutons, champs, tableaux, bandeaux, onglets

ResoWidget/                 # Extension WidgetKit (macOS 14+)
├── ResoWidget.swift              # Point d'entrée de l'extension
├── NetworkStatusWidget.swift     # TimelineProvider + configuration
├── WidgetComponents.swift        # En-tête, connexion, débit, courbe
├── SmallWidgetView.swift         # Widget petit (IP + status)
├── MediumWidgetView.swift        # Widget moyen (+ sparkline débit)
└── LargeWidgetView.swift         # Widget grand (+ profils favoris)

ResoService/                # Service root facultatif (LaunchDaemon + XPC), embarqué dans Contents/MacOS
└── main.swift

Shared/                     # Code partagé app ↔ widget
└── WidgetData.swift              # Modèle données widget

ResoTests/                  # Tests unitaires (aucun accès au trousseau, aux vrais profils ni à la configuration réseau)
```

## Conventions

- **Langue UI :** Français (labels, messages, commentaires)
- **Langue code :** Anglais (noms de variables, fonctions, types)
- **Style :** MARK sections, pas de `!` force unwrap, pas de `fatalError` en production
- **Thème :** charte 4.7. Fond `#fafbfb`, encre `#111316`, sans dégradé, ombre, icône décorative ni emoji. Traits (`DashboardTheme.Stroke`) : 1 normal, 2 focus et action principale, 3 en-tête de tableau, onglet actif et erreur, 4 saisie, 5 sélection. Coins : 6 bouton, 12 carte
- **Couleur :** rouge, ambre et vert réservés aux états, toujours avec un symbole et un texte (`StatusLabel`). Une adresse IP est à l’encre. La couleur d’un profil colore uniquement son icône. Ce qui est inactif par choix s’affiche en texte, sans symbole
- **Textes :** impersonnels, 20 mots au maximum. Bouton : infinitif et complément. Titre : nom. Réglage et case à cocher : infinitif (« Afficher interfaces inactives »), jamais un participe (« … affichées »), puis conséquence si le nom ne suffit pas, sans « Par défaut : … ». Préférer le mot courant (« bug report », « Annuler ») à une tournure administrative. Compteur : « Interfaces : 3 sur 12 ». Erreur : cause, puis action. Succès : fait et heure. « Sélectionner », pas « cliquer ». Apostrophe courbe, espace insécable avant : et », espace fine insécable avant ; ? !
- **Valeurs :** formater avec `Measure` (virgule décimale, puissances de 1 000, dates, `Measure.absent` pour une valeur absente, jamais zéro), pas `String(format:)`
- **Composants :** Toujours utiliser `DashboardTheme.*` pour couleurs/métriques et les composants de `DashboardComponents.swift` (`PageHeader`, `TableHeader`, `RowStyle`, `StatusLabel`, `NoticeBar`, `EmptyState`, styles `.framed`, `.prominent`, `.textLink`). Un seul bouton `.prominent` par écran
- **Action en cours :** `ActionButton(titre, isBusy:)`, qui affiche les graduations et ignore les appuis. Pas de `ProgressView`
- **Contraste :** 7:1 pour un texte, vérifié par `ContrastTests` en clair, en sombre et en contraste élevé
- **Accessibilité :** un élément cliquable est un `Button`, pas un `onTapGesture`. Aucune animation pour les valeurs et les états
- **Sécurité :** Échapper les arguments shell avec POSIX single-quoting, jamais d'interpolation directe

## Points d'attention

- Documents : `README.md` (présentation, installation), `docs/guide.md` (utilisation), `docs/developpement.md` (conception, publication). Une information à un seul endroit
- Tout changement visible par l'utilisateur s'ajoute à la partie « À venir » de `CHANGELOG.md`
- Icône : trois cercles en lignes, dessinés par `scripts/make-icon.swift` (application, barre des menus, site). Ne pas la remplacer par le logo de l’auteur. Fond `#fafbfb`. Avec `#ffffff`, `actool` passe en niveaux de gris et macOS 26 ajoute un cadre gris
- Images du README et du site : `./scripts/make-images.sh`, avec les données d’exemple de `ScreenshotTests`. Jamais de capture d’écran manuelle, qui montrerait le vrai réseau
- `docs/charte.css` est une copie de la charte : ne pas la modifier, la remplacer. Dérogations : tableau de `docs/developpement.md`
- Après ajout/suppression de fichiers Swift, toujours lancer `xcodegen generate`
- Le widget ne peut pas utiliser App Groups (pas de provisioning) → `UserDefaults(suiteName:)`, lu grâce à l'exception `shared-preference.read-only` de son sandbox
- Version : `MARKETING_VERSION` et `CURRENT_PROJECT_VERSION` dans `project.yml` ; le second doit augmenter à chaque release (Sparkle)
- Info.plist et `.entitlements` sont générés par XcodeGen : modifier `project.yml`, pas ces fichiers
- Tests : `StorageLocation.ephemeral()`, `NetworkApplier.test()`, `NetworkService.simulated()` ; jamais `UserDefaults.standard`
- Glisser-déposer : `onDrag` n’autorise que la copie, proposer `.copy` (voir `ProfileListDrop.swift`)
- `networksetup` accepte un administrateur sans mot de passe, sauf option de macOS activée (code 14). Ne jamais réinstaller de règle sudoers : `RealNetworkSetupExecutor` essaie, puis passe par le service ou demande le mot de passe
- Service : lié au `cdhash` exact de l’app, qui ne couvre pas les bibliothèques. `scripts/sign-app.sh` les limite ; ne jamais retirer ce contrôle d’`AppIdentity`. Toute nouvelle commande `networksetup` est à ajouter à `isAllowedInService`
- L'app n'est pas sandboxée (nécessaire pour l'accès réseau bas niveau)
- Le scheme par défaut dans `project.yml` est "Reso" (pas le widget)
