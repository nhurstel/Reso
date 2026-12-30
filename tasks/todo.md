# Reso — Todo

## État actuel (2026-03-22)

Les 3 features majeures du roadmap sont **implémentées** :
- [x] Wake-on-LAN (WoLService, WoLStore, intégré dans LANScannerView)
- [x] Monitoring temps réel (MonitoringService, MonitoringDashboardView, MonitoringChartView)
- [x] Widget macOS Sonoma (ResoWidget — Small/Medium/Large, NetworkStatusWidget)

## Corrections audit appliquées (2026-03-22) ✅

- [x] **SudoersManager** : wildcard `networksetup *` → 15 sous-commandes spécifiques + `-listallnetworkservices` pour validateSudoAccess()
- [x] **ProfileFormViewModel** : proxy host non-vide + port vide → `isValid` retourne `false` (+ 4 tests)
- [x] **NetworkService** : `publishWidgetData()` ne recharge le widget que si les données changent (String key déterministe)

## Corrections UX appliquées (2026-03-22) ✅

- [x] **StatusDot** : animation pulsante respecte `DashboardTheme.prefersReducedMotion`
- [x] **MonitoringDashboardView** : placeholder affiche une description contextuelle selon l'état de sélection d'interface
- [x] **ProfileViewModel** : `snapshotCurrentInterface()` déclenche `showFeedback()` (succès + échec silencieux) — + 1 test
- [x] **ValidatedField** : fond glass + bordure cohérents avec `DashboardTextField` (bordure rouge si erreur)
- [x] **Design system** : `Color.cyan` → `DashboardTheme.chartBlue` (#64B5F6) dans MonitoringChartView et MonitoringDashboardView
- [x] **InterfaceDetailView** : BSSID et Canal lignes supprimées (données non disponibles dans NetworkInterface)

## Corrections UX — Audit complet (2026-03-22) ✅

- [x] **LANScannerView** : alert `.constant()` → `Binding(get:set:)` réel (bug critique SwiftUI)
- [x] **WelcomeSheet** : `setupSudoers()` → callbacks `onSuccess`/`onError` → FeedbackBanner de MainView
- [x] **MenuBarView** : `.green`/`.red` → `DashboardTheme.success`/`DashboardTheme.destructive`
- [x] **MonitoringChartView::QualityGauge** : `Color.green.opacity(0.8)` → `.success.opacity(0.75)` et `Color.orange` → `.destructive.opacity(0.65)`
- [x] **NetworkConfigSnapshot** : ajout `profileColor: String` avec migration Codable (`decodeIfPresent ?? "blue"`)
- [x] **HistoryTimelineView::TimelineRow** : stub `profileColorHex = "#FF9A76"` → `ProfileColor(rawValue: snapshot.profileColor)?.color ?? DashboardTheme.accent`
- [x] **TracerouteView** : `latencyColor()` 3 paliers → 2 paliers alignés sur MonitoringDashboardView, suppression `Color(hex: "#66BB6A")`
- [x] **InterfaceDetailView** : lignes BSSID et Canal supprimées (données non disponibles dans NetworkInterface)
- [x] **MainView::DetailContainer** : `.transition(.opacity)` sur chaque case + `.animation(.easeInOut(duration: 0.2), value:)` sur le Group
- [x] **MainView::SudoersSetupBanner** : padding triplé corrigé (suppression doublons)
- [x] **WelcomeSheet** : `TabView` → `ZStack` avec `.id(N)` + `.transition(.opacity)` — transitions pages animées
- [x] **ProfileFormView** : hint "Nom et interface requis" affiché quand `isValid == false`
- [x] **DashboardComponents** : `String.copyToPasteboard()` helper + `SymbolReplaceTransitionModifier` — 7 doublons NSPasteboard supprimés dans InterfaceDetailView, DiagnosticView, LANScannerView
- [x] **Accessibilité VoiceOver** : `IconPicker` (toggle + grille), `ColorSwatchPicker` (swatches), `ProfileListView` (bouton appliquer), `StatusDot` `.accessibilityHidden(true)`
- [x] **prefersReducedMotion sweep** : 11 `withAnimation` + 16 `.animation(...)` guardés dans 11 fichiers vues

173 tests passent.

## Corrections UX/bugs (2026-03-22) ✅

- [x] **MonitoringService** : fallback ping `8.8.8.8` si gateway nil → résout packet loss 100% + charts latence/jitter vides
- [x] **MonitoringService** : `currentPacketLoss` → `samples.last?.packetLoss ?? 0` (cohérent avec pingSuccessWindow de 30 samples)
- [x] **MonitoringChartView** : X axis `HH:mm` sur tous les graphes (était `mm:ss`)
- [x] **MonitoringChartView** : Jitter `frame(height: 160)` = Latence (était 100) / DNS `frame(height: 140)` = Fiabilité (était 100)
- [x] **MonitoringDashboardView** : légendes couleur sur Latence, Jitter, DNS + subtitle "cible" sur chaque graphe
- [x] **MonitoringDashboardView** : tooltips sur live stat cards, boutons, TimeWindowPicker, QualityGauge, PacketLossIndicator
- [x] **MonitoringDashboardView** : "Cible ping" affiche l'hôte réellement pingé (gateway ou 8.8.8.8)
- [x] **ResoApp** : toggle menu bar → `MenuBarExtra(isInserted: .constant(menuBarEnabledAtLaunch))` — effet au redémarrage, guard `XCTestCase` dans `menuBarEnabledAtLaunch` pour éviter hang tests
- [x] **ResoApp** : thème auto → `NSApp.appearance = nil/aqua/darkAqua` via `applyAppearance()` + `.onChange`
- [x] **SettingsView** : mention "Nécessite un redémarrage" conservée (comportement correct)

## Corrections sécurité SEC-C2 — SudoersManager wildcard documentation (2026-03-22) ✅

- [x] **Commentaire SEC-C2** : bloc d'audit ajouté avant la génération du contenu sudoers — justification du wildcard, risque résiduel, mitigations en place, décision architecturale documentée

## Corrections sécurité SEC-C1/ARC-C3 — SudoersManager (2026-03-22) ✅

- [x] **chmod 0600** sur le fichier temporaire immédiatement après écriture
- [x] **Validation visudo** : `visudo -c -f <tempFile>` avant toute copie vers `/etc/sudoers.d/reso`
- [x] **Paths single-quotés POSIX** dans `install()` et `uninstall()` (helper `posixSingleQuote`)

173 tests passent.

## Phase 1 — Sécurité critique ✅ (2026-03-22)

196 tests passent (173 originaux + 23 nouveaux tests de validation SEC-I1).

- [x] **SEC-C1/C3** : SudoersManager TOCTOU → `UUID`-based temp dir, `chmod 0600`, `visudo -c` avant copie, paths `posixSingleQuote`
- [x] **SEC-C2** : Wildcards sudoers documentés (risque accepté, mitigations cross-référencées)
- [x] **SEC-I1** : Validation sémantique `pacURL` (http/https uniquement), `searchDomains`, `bypassDomains` (regex RFC-compliant + 23 tests)
- [x] **SEC-M3** : Fallback écriture en clair supprimé dans ProfileStore, HistoryStore, WoLStore — throw explicite si clé Keychain absente

## Audit de code — 2026-03-22

Résultats de l'audit complet de tous les fichiers Swift dans Services/, ViewModels/, Models/, App/.
Voir réponse de l'agent pour le rapport détaillé. Findings classés CRITIQUE / IMPORTANT / MINEUR.

## Optimisations performance (2026-03-23) ✅

- [x] **PERF-I2** : LANScannerViewModel — HostAccumulator (NSLock + dict O(1)) remplace N appels firstIndex(where:) + N re-renders pendant le ping sweep. Flush unique vers @Published hosts après pingSweep.
- [x] **PERF-I3** : MonitoringService — samples60s, stats60s, stats5min passent en @Published calculés 1x par collectSample (1 Hz). MonitoringDashboardView supprime son cachedStats/@State et l'onChange throttle.

196 tests passent.

## Couverture tests — 2026-03-23 ✅

260 tests passent (223 originaux + 37 nouveaux), 1 skipped (testValidateSudoAccess — sudoers configuré).

- [x] **TEST-I4** : ProfileStore.setDefault + toggleFavorite (6 tests)
- [x] **TEST-I7** : ProfileViewModel filteredProfiles / groupedProfiles / saveProfile (7 tests dans ProfileTests.swift)
- [x] **TEST-I2** : ProfileFormViewModel.buildProfile() + populate(from: NetworkInterface) (14 tests dans ProfileFormViewModelTests.swift)
- [x] **TEST-I9** : ProfileImportExport décodage wrapper/brut, réassignation UUID, erreurs (14 tests dans ProfileImportExportTests.swift)
- [x] **TEST-C3** : Tests réseau fragiles gardés par `XCTSkipUnless(NetworkReachability.isConnected, ...)`
- [x] **Cleanup** : `testResolveNetworkServiceNameForUnknownBSD` → `XCTAssertNil`, `testValidateSudoAccessDoesNotCrash` → `XCTSkipIf(isConfigured) + XCTAssertFalse`
- [x] **TEST-I8** : 4 pseudo-tests sans assertion réelle supprimés de AntiInjectionTests (couverts par NetworkApplierTests)

## Phase 4 — Tests : isolation et couverture critique (2026-03-23) ✅

260 tests passent (196 originaux + 64 nouveaux), 1 skipped (testValidateSudoAccess — sudoers configuré).

- [x] **TEST-C2/I1** : storageURL injection dans les 3 stores + tearDownWithError() dans tous les fichiers de test
- [x] **TEST-C1** : WoLServiceTests — parseMACAddress (7 cas) + buildMagicPacket (2 cas) — 9 tests
- [x] **TEST-C4** : AutoSwitchTests — cooldown, (disconnected), recentEvents trim — 4 nouveaux tests
- [x] **TEST-C5** : NetworkSetupExecutor protocol + MockNetworkSetupExecutor + 14 tests NetworkApplier
- [x] **TEST-I4** : ProfileStore.setDefault + toggleFavorite — 6 tests
- [x] **TEST-I7** : ProfileViewModel filteredProfiles / groupedProfiles / saveProfile — 7 tests
- [x] **TEST-I2** : ProfileFormViewModel.buildProfile() + populate(from:) — 14 tests
- [x] **TEST-I9** : ProfileImportExport décodage wrapper/brut, réassignation UUID, erreurs — 14 tests
- [x] **TEST-C3** : Tests réseau fragiles gardés par XCTSkipUnless(NetworkReachability.isConnected)
- [x] **TEST-I2/I3** : assertions vacuïtes → XCTAssertNil / XCTSkipIf / XCTAssertFalse
- [x] **TEST-I8** : 4 pseudo-tests AntiInjectionTests dupliqués supprimés

## Phase 5 — Accessibilité (2026-03-24) ✅

260 tests passent.

- [x] **UX-C1** : StatusDot — `accessibilityLabel` injectable (nil = caché, string = annoncé). Label passé uniquement à InterfaceListView.
- [x] **UX-C2** : textTertiary mode clair `#B0A5A5` → `#857A7A` (ratio ~4.5:1, WCAG AA)
- [x] **UX-I1** : 5 animations MonitoringChartView guardées — `DashboardTheme.prefersReducedMotion ? nil : ...`
- [x] **UX-I2** : 2 transitions scale LANScannerView guardées
- [x] **UX-I9** : Transition PlaceholderView (MainView) guardée
- [x] **UX-I3** : `.help()` sur tous les boutons icon-only (ProfileListView, LANScannerView, DiagnosticView, HistoryListView)
- [x] **UX-I4** : caption2+textTertiary → caption+textSecondary sur infos critiques (ProfileListView, HistoryListView, MonitoringDashboardView)
- [x] **UX-I5** : accessibilityLabel sur Pickers (TimeWindowPicker, sort LAN, view mode History)
- [x] **UX-I6** : FeedbackBanner + messages WoL → NSAccessibility.post(.announcementRequested) + .updatesFrequently
- [x] **UX-I7** : FocusState + focus initial sur champ Nom dans ProfileFormView
- [x] **UX-I8** : ResoLogo → accessibilityElement(children: .ignore) + label "Logo Reso"
- [x] **UX-I11** : WelcomeSheet — cercles décoratifs, logo, points pagination → accessibilityHidden(true)
- [x] **UX-M2** : MenuBarView — sweep complet .secondary/.tertiary → DashboardTheme (12 occurrences)

## Phase 6 — Sécurité importante et mineurs architecturaux (2026-03-24) ✅

265 tests passent (260 + 5 nouveaux EncryptionTests), 1 skipped.

- [x] **SEC-I2** : Alerte avant export JSON — "données en clair (JSON), DNS, proxy, SSID visibles" + bouton "Exporter quand même"
- [x] **SEC-M1** : Documentation kSecAttrAccessibleWhenUnlocked dans KeychainService (compromis UX/sécurité, biometry opt-in futur)
- [x] **SEC-M2** : AES-GCM AAD — format v2 (chemin fichier comme AAD), backward-compat v1, guard aad obligatoire pour v2, 5 tests
- [x] **ARC-M4** : LANHost.Hashable explicite basé sur ipAddress (pas UUID auto-généré)
- [x] **ARC-M5** : NetworkConfigSnapshot — commentaire MARK Codable (encodeur synthétique intentionnel, décodeur custom pour migration)
- [x] **ARC-M9** : SudoersManager.isConfigured — vérifie existence + contenu + marqueur "# Reso"
- [x] **ARC-M10** : isValid ProfileFormViewModel — commentaire de référence croisée avec NetworkProfile (4 contraintes communes + 1 divergence documentée)
- [x] **PERF-I6** : ServiceContainer — sink Combine ns.$interfaces → na.invalidateServiceNameCache()

## Features UX (2026-03-26) ✅

279 tests passent (265 + 14 nouveaux).

- [x] **MenuBar oscillation** : StatusDot `animated: false` dans MenuBarHeader + baseline shadow opacity 0.15 → fin du tremblement diagonal
- [x] **MenuBar colorScheme** : `.preferredColorScheme(.dark)` → `.preferredColorScheme(colorScheme)` + `.environmentObject(monitoringService)` dans ResoApp
- [x] **Throughput live MenuBar** : `MenuBarThroughputRow` (↓/↑ KB/s) affiché si `monitoringService.isMonitoring`
- [x] **Profil actif** : `ProfileViewModel.activeProfileID` (Combine pipeline static IP + assign après apply) → checkmark vert dans `ProfileListView`
- [x] **DHCP Renew** : `NetworkApplier.renewDHCP(for:)` + `ProfileViewModel.renewDHCP(interface:)` + bouton dans `InterfaceDetailView` (interface active uniquement)
- [x] **Crash reporting** : `BugReporter.export(logs:)` — rapport système + logs → NSSavePanel `.log` ; bouton "Exporter le rapport" dans Préférences > Développeur
- [x] **Tests chemin critique** : 14 nouveaux tests `NetworkApplierApplyTests` — search domains, IPv6 (automatic/disabled/manual + validations), masque invalide, proxy HTTP/HTTPS/SOCKS/bypass, renewDHCP

## Phase 2 — UX beta (2026-03-28) ✅

- [x] **SpeedTestViewModel** : `errorMessage` + détection Cloudflare inaccessible (latence nil → message + phase = idle)
- [x] **SpeedTestView** : bannière d'erreur rouge dismissable avec animation
- [x] **LANScannerViewModel** : `isSubnetTooLarge: Bool` (préfixe < /22)
- [x] **LANScannerView** : avertissement sous-réseau trop large dans ScannerControlBar (remplace la description info)
- [x] **ResoCommands** : menu Aide — "Signaler un bug…" (⌘⇧B → BugReporter), "Code source GitHub", "Signaler un problème GitHub"

BUILD SUCCEEDED.

## Backlog

- Distribution DMG + Sparkle (pas de Developer ID → livraison manuelle)
- SEC-I2 : export individuel via menu contextuel profil — alerte manquante (hors scope original)
- ~~**Phase 3** : Transparence (explication sudoers, disclosure Cloudflare dans SpeedTestView, note widget macOS 14+)~~ ✅ (2026-03-28)
- ~~**Phase 4** : Documentation (README, GitHub Pages landing page, instructions Gatekeeper)~~ ✅ (2026-03-28)
- ~~**Phase 5** : Tests compatibilité (macOS 13/14/15, Intel/Apple Silicon)~~ ✅ (2026-03-28)
  - Audit complet : 0 API macOS 14+ non-guardée dans le target principal
  - `.contentTransition(.numericText())` → macOS 13.0+ ✓
  - `WidgetCenter` → macOS 11.0+ ✓ ; dépendance WidgetKit.framework ajoutée explicitement à project.yml
  - `#Preview` → macro Xcode 15, indépendante du deployment target ✓
  - Widget target : deploymentTarget macOS 14.0 déjà correct ✓
  - Aucun code spécifique arm64/x86_64 → Universal Binary natif ✓
  - Tests macOS 13/14/15 sur hardware réel : à valider manuellement
- ~~**Étapes manuelles Phase 1**~~ ✅ (2026-03-28) — repo GitHub, clé EdDSA, GitHub Pages, release v1.0

---

## Revue critique du 2026-12-28 — correctifs (points 1 à 5)

Demande : résoudre tous les points de la revue. Règle : aucun point coché sans preuve d'exécution.

### Lot 0 — Sécuriser les tests
- [x] Les tests n'utilisent plus le vrai dossier de profils ni le vrai trousseau — banc isolé, `StorageLocation.ephemeral()`, `AppEnvironmentTests`

### Lot 1 — Perte de données et crash
- [x] `EncryptedFileStore` : écritures ordonnées, écriture bloquée après un échec de lecture, sauvegarde, identifiant stable — `EncryptedStoreTests`
- [x] Erreurs de stockage visibles dans l'app — `StorageIssueBanner`, logique testée par `EncryptedStoreTests`
- [x] Trousseau : ne créer une clé que si elle est réellement absente — `EncryptionTests`
- [x] Formulaire : partir du profil original, DNS multiples IPv4/IPv6, priorité AutoSwitch — `ProfileFormViewModelTests`
- [x] Formulaire conservé pendant les rafraîchissements (`@StateObject`) — par lecture du code, pas de test automatique
- [x] Monitoring : débordement des compteurs 32 bits, interface disparue — `ThroughputMeterTests`, `MonitoringCollectionTests`

### Lot 2 — Fonctions annoncées
- [x] Accès rapide : détection, désinstallation réelle, mise à jour de la règle — `QuickAccessTests` (désinstallation réelle non jouée)
- [x] Application : DNS, PAC et bypass remis à zéro — `NetworkCommandPlannerTests`
- [x] Passerelle et DNS lus par service réseau — `NetworkStateTests`
- [x] AutoSwitch : autorisation de localisation, état initial, boucle de déconnexion — `WiFiTransitionTests`, `AutoSwitchBehaviorTests`, avis affiché (rendu contrôlé), entitlement présent en Release
- [x] Widget : sandbox et partage de données — `WidgetPublisherTests`, entitlements vérifiés en Release, lecture du domaine partagé prouvée par un programme sandboxé
- [x] Sparkle : démarrage, numéro de build, appcast, script de release — framework embarqué, `release.sh` joué avec de faux outils (cas normal + 4 refus)

### Lot 3 — Sécurité
- [x] Règle sudoers écrite et validée entièrement en root — `QuickAccessTests` + `visudo -cf`
- [x] Portée réduite : proxys exclus par défaut — `QuickAccessTests`
- [x] Import filtré et confirmé — `ProfileImportTests`
- [x] ResoHelper supprimé — plus aucune référence hors `tasks/`
- [x] `get-task-allow` retiré en Release — `codesign -d --entitlements` sur le produit

### Lot 4 — Autres bugs
- [x] Plan validé avant exécution, une seule invite, retour arrière — `NetworkSetupExecutorTests`, `NetworkApplierTests`
- [x] Proxy authentifié désactivé — `NetworkCommandPlannerTests`
- [x] Timeout réel (`ProcessRunner`) — `ProcessRunnerTests`
- [x] Validation du formulaire — `ProfileFormViewModelTests`
- [x] Traceroute, scanner LAN, test de débit, ports — `DiagnosticParsingTests`
- [x] Applications sérialisées — `NetworkApplierTests+Apply`
- [x] Sélection par identifiant, profil actif DHCP — `ProfileSelectionTests`, `ActiveProfileTests`
- [x] Icône de barre de menus — `AppEnvironmentTests`

### Lot 5 — Qualité
- [x] Un seul `ProcessRunner`, code mort supprimé — `Process()` n’apparaît que dans `ProcessRunner.swift`
- [x] Tests — 407 dans Xcode, 0 échec ; 10 bugs réintroduits un par un, tous détectés. CI écrite, voir ci-dessous
- [x] Contrastes, clavier, mouvement réduit — `ContrastTests`, aucun `onTapGesture` restant
- [x] Documentation — README et CLAUDE.md alignés sur le code
- [x] Mise en page : bandeau d'accès rapide qui masquait les boutons, en-têtes du scanner et du monitoring coupés — 22 captures (clair et sombre)
- [x] Échappement shell et AppleScript contourné par un accent combinant — `ShellQuotingTests` (vus en échec, vrai `/bin/sh` et `osascript`)
- [x] Import : DNS, passerelle, proxys et PAC affichés avant confirmation ; noms nettoyés, interface résolue sur ce Mac, URL PAC avec identifiant refusée — `ProfileImportTests`
- [x] Identifiants d'une URL PAC absents des journaux — `ProfileValidatorTests`
- [x] Risque de l'accès rapide annoncé dans les réglages, le bandeau et l'accueil — captures

### Reste à vérifier en conditions réelles
- [ ] Appliquer un profil statique puis DHCP sur une vraie interface, avec l'invite administrateur
- [x] Installer la version Release dans /Applications — build 2, signature valide, 4 lancements sans erreur ni plantage
- [x] Mettre à jour l'accès rapide — règle v2 en place le 2026-12-28 à 16:28 (`sudo -n -l` : aucune activation de proxy)
- [ ] Désactiver l'accès rapide depuis Préférences → Privilèges
- [ ] AutoSwitch après avoir accordé la localisation
- [ ] Widget ajouté au bureau — macOS le reconnaît désormais (`pluginkit`), affichage à contrôler
- [ ] Mise à jour Sparkle entre deux versions publiées
- [ ] Premier passage de la CI sur GitHub

---

## Adaptation à la charte Nathan Hurstel, version 2 (2026-12-28)

Demande : « lis cette charte, et adapte y Reso. Attention à tendre vers une UI/UX optimale orientée fonction/technique/professionnalisme et design ».
Priorités de la charte : compréhension et rapidité, lisibilité, conventions de la plateforme, style.

### Décisions
- Icône : fichiers fournis par la charte (`icone.png`, `oeil-*.svg`). Aucun logo d'outil n'est créé (retirés de la charte à la demande de Nathan). Ailleurs : « Reso » en gras et descriptif.
- Couleur : noir et blanc pour la décoration, couleur pour l'information essentielle, avec un symbole ou un texte. Mêmes sens que dans IP Worker : cyan pour une adresse IP, vert pour un état normal, jaune pour une alerte, rouge pour une défaillance. La couleur d'un profil colore uniquement son icône.
- Traits : 1 px normal, 2 px focus, 3 px survol, 5 px sélection. Helvetica Neue 13, titres 18, Menlo 12 pour les données.
- Composants natifs conservés : menus, alertes, stepper, onglets des préférences.
- Aucune animation pour les valeurs et les états.
- Avertissement d'export sur les trois chemins d'export (il manquait dans le menu et pour un profil seul).

### Étapes
- [x] 1. Thème et composants
- [x] 2. Fenêtre principale, navigation, bandeaux, menus. Écran de démarrage supprimé
- [x] 3. Interfaces, Profils (liste, détail, formulaire, comparaison). Retiré : « Nouveau profil » vierge dans le détail d'une interface (⌘N et écran Profils)
- [x] Passe typographique finale : espaces insécables dans les textes affichés
- [x] 4. Diagnostic, Scanner LAN, Ports
- [x] 5. Monitoring, Historique (tableau par jour, la chronologie est supprimée)
- [x] 6. Préférences, console, barre de menus, accueil
- [x] 7. Icône d'application, icône de barre de menus, widget
- [x] 8. Tests : contrastes, unités, avertissement d'export, comparaison, historique, navigation
- [x] 9. Site, README, DEVELOPPEMENT.md, CLAUDE.md
- [x] 10. Rendus en clair et en sombre à la taille par défaut, compilation, suite complète

### Résultat (2026-12-29)
428 tests sans échec, compilation Debug et Release (Intel et Apple Silicon) sans avertissement, 60 rendus.

### Reste à contrôler à la main
- [ ] Widget dans le Centre de notifications
- [ ] Fenêtre Préférences et navigation au clavier dans l'app lancée
- [ ] Affichage sur macOS 13, 14 et 15
- [ ] Publier le site en même temps que la version : sa capture montre la nouvelle interface
- [ ] Traduction anglaise : partielle, à compléter ou à retirer

---

## Adaptation à la charte de Nathan HURSTEL, version 4.7 (2026-12-29)

Demande : « Applique ma charte /Users/nathan/Desktop/Coda/charte à Reso. » Ne pas modifier la charte, ni utiliser ses dossiers `archives`, `tasks` et `source`.
Usage : application de bureau. Registres : Réglages (préférences, formulaires), Guide (README), textes d’interface.

### États retenus
| Gravité | État | Où |
|---|---|---|
| 1 | Critique | Fichier illisible, échec d’application, perte de paquets de 5 % ou plus |
| 2 | Connexion perdue | Interface supervisée disparue ou sans lien |
| 3 | Alerte | Accès rapide à mettre à jour, latence élevée, saut lent |
| 4 | Périmé | Widget sans relevé depuis trois périodes |
| 5 | Inconnu | Aucun cas dans l’app. Un profil dont l’interface est absente échoue à l’application, avec la cause |
| 6 | Aucune donnée | Mesure non reçue, interface sans adresse |
| 7 | OK | Interface connectée, mesure normale |

### Décisions
- Cyan des adresses IP retiré : l’intitulé et la chasse fixe suffisent. Rouge, orange, jaune et vert retirés des couleurs de profil : réservés aux états.
- Pendant une action, le bouton affiche les graduations et ignore les clics. Une action longue ajoute un bouton « Arrêter… » à côté.
- Supervision : état permanent, pas une action. Le bouton alterne « Démarrer » et « Arrêter ».
- Icône : fichiers `icones/` de la charte. Barre de menus : `oeil-mini`. Signature : fenêtre « À propos », site.

### Étapes
- [x] 1. Thème, symboles, composants, action en cours
- [x] 2. Formats (section 5) dans les modèles et les services
- [x] 3. Vues, barre de menus, réglages, accueil, console
- [x] 4. Widget et donnée périmée
- [x] 5. Icônes
- [x] 6. Tests adaptés et ajoutés
- [x] 7. Site, README, DEVELOPPEMENT.md (dérogations), CLAUDE.md
- [x] 8. Compilation Debug et Release, suite complète, rendus clair et sombre
- [x] 9. Liste de contrôle de la section 15

### Vérifications
- 437 tests, 0 échec. Compilation Release universelle (Intel et Apple Silicon), signature valide.
- 88 rendus : clair, sombre, contraste élevé, fenêtre de 980 pt, action en cours, erreur, connexion perdue, donnée périmée. Site à 1200 et 390 px.
- Fichiers de la charte, profils et règle sudoers inchangés.

### Reste à vérifier par une personne
- [ ] Lecture des textes par une personne extérieure (section 15)
- [ ] Parcours complet au clavier dans l’app ouverte
- [ ] Widget ajouté au bureau, états « à jour » et « Périmé »
- [ ] macOS 13, 14 et 15
- [ ] Impression du site sur papier
- [ ] Publier le site en même temps que la version : il décrit la Beta 1.2

---

## Retours d’utilisation : textes, lisibilité, groupes, logo (2026-12-29)

### Décisions
- Logo (choix de Nathan) : les trois cercles d’origine, redessinés en lignes horizontales noires. Œil : signature d’auteur dans « À propos » uniquement.
- Affichage (choix de Nathan) : liste en sections, détail en cartes, une par sujet. Même principe pour Profils.
- Groupes (choix de Nathan) : classement uniquement. Créer, renommer, supprimer, déplacer, replier.
- « Capturer la configuration » : devient « Enregistrer sous profil » (Interfaces, menu). Bouton supprimé de la vue Profils.
- IP et masque modifiables au clic. Entrée applique, Échap annule. Passerelle et DNS en cours conservés, retour arrière en cas d’échec.
- Réglages et cases à cocher : verbe à l’infinitif (« Afficher… », « Masquer… »), plus de participe passé (« … affichées », « … masqués »).

### Étapes
- [x] 1. Textes : libellés demandés, puis relecture de toute l’interface
- [x] 2. Suppressions : profil par défaut, interface principale, bouton de capture de la vue Profils
- [x] 3. Interfaces : sections, cartes, adresse et masque modifiables
- [x] 4. Profils : groupes, sections repliables, cartes, taille des boutons Importer et Exporter
- [x] 5. « Détails techniques » : ligne entière cliquable
- [x] 6. Logo : icône d’application et barre des menus
- [x] 7. Tests, traductions, README, DEVELOPPEMENT.md, CLAUDE.md
- [x] 8. Compilation, suite complète, rendus en clair et en sombre : 450 tests, 0 échec, Release compilée et signée
- [ ] À vérifier par Nathan : modifier l’adresse d’une vraie interface

## Clarté : profils, A/B, diagnostic, réglages, accès admin (2026-12-29)

### Décisions
- « Application automatique » devient « Profil par Wi-Fi » partout.
- Délai entre deux applications : retiré des réglages, 5 s en interne (Wi-Fi qui coupe et revient).
- « Accès rapide » devient « Ne plus demander le mot de passe ». Écran : état, effet, risque, retour en arrière.
- Profils : quatre icônes au-dessus de la recherche, nom affiché aussitôt au survol.

### Étapes
- [x] 1. Profils : icônes (profil, groupe, importer, exporter)
- [x] 2. A/B : titre, Profil 1 et 2, « Masquer paramètres identiques », compteur supprimé
- [x] 3. Diagnostic : boutons « Ping » et « Traceroute »
- [x] 4. À propos : nhurstel.fr et mail, sans lien GitHub
- [x] 5. Réglages : nombre au clavier, plus de « Par défaut », sans widget, « Bug report »
- [x] 6. Profil par Wi-Fi : textes et exemple
- [x] 7. Accès administrateur : réécriture, bandeau et accueil compris
- [x] 8. Tests, rendus en clair et en sombre, README, site : 452 tests, 0 échec, Release compilée

## Groupes : vides, glisser-déposer, bouton + (2026-12-29)

### Décisions
- `groups.resodb` : liste ordonnée des noms, vides compris. `groupName` reste sur chaque profil (anciens fichiers lisibles).
- Un groupe vidé reste. L'ordre choisi à la main l'emporte : les favoris ne passent plus en tête de leur groupe.
- Déposer sur « Favoris » ajoute aux favoris ; sur « Sans groupe », sort du groupe et des favoris.

### Étapes
- [x] 1. Stockage et ordre des groupes, tests
- [x] 2. Placement d'un ou plusieurs profils, tests
- [x] 3. Liste : glisser-déposer des profils et des groupes, repère d'insertion
- [x] 4. Bouton + sur le groupe, groupe vide, éditeur
- [x] 5. Essais avec de vrais événements, rendus, README
- [ ] À vérifier par Nathan : un vrai glisser-déposer à la souris

## Réseau sans règle sudoers (2026-12-30)

### Constat
- Un compte administrateur peut lancer `networksetup` sans root ni mot de passe, sauf si « Exiger un mot de passe d’administrateur pour accéder aux réglages affectant l’ensemble du système » est activé.
- Essai sur ce Mac (macOS 26.5.1) : écriture sans effet sur « Arduino Leonardo », code 0, droit `system.services.systemconfiguration.network` accordé par `authd`.
- Refus : code 14, avant toute modification.

### Décisions
- Essayer directement. Sur un code 14 à la première commande, relancer tout le lot avec une seule invite administrateur.
- Règle sudoers, onglet « Accès administrateur » et proposition de l'accueil supprimés.
- Règle des versions précédentes : bandeau permanent avec « Supprimer ».

### Étapes
- [x] 1. Tests d'abord : exécution directe, repli, retour arrière, ancienne règle
- [x] 2. Exécuteur, `LegacySudoersRule`, suppression de `QuickAccess`
- [x] 3. Écrans : bandeau, accueil, réglages
- [x] 4. README, site, DEVELOPPEMENT.md, CLAUDE.md, traductions, leçon
- [x] 5. Suite complète (455 tests, 0 échec), quatre bugs introduits et détectés, Release, rendus
- [x] Vérifié par Nathan : profil appliqué, ancienne règle supprimée

## Service facultatif « Ne plus demander le mot de passe » (2026-12-30)

### Décisions
- Choix de l’utilisateur, dans Réglages, « Mot de passe ». Sans choix : macOS demande le mot de passe quand il l’exige.
- Sans compte développeur : service root lié à l’empreinte exacte de l’app, à renouveler à chaque version.
- Bibliothèques limitées à la copie exacte de Sparkle, sur Apple Silicon. Mac Intel et macOS 13 : pas de service.
- L’installation supprime aussi l’ancienne règle sudoers.

### Étapes
- [x] 1. Prototype : app attendue acceptée, autre app et bibliothèque remplacée refusées
- [x] 2. Service, installation, réglages, bandeau, signature
- [x] 3. Essai de bout en bout sans root avec la vraie signature, huit bugs introduits et détectés, rendus
- [x] 4. README, site, DEVELOPPEMENT.md, CLAUDE.md, leçons
- [x] Essai réel par Nathan (13:37) : option de macOS activée, `networksetup` refusé (code 14), service installé, profils appliqués sans mot de passe, service supprimé proprement
- [ ] À vérifier par Nathan : vider le cache DNS avec le service
- [x] Version Beta 1.6, build 6
- [x] Relecture de sécurité : root vérifie et utilise sa propre copie de l’app. Essayé avec la vraie signature, sans root
- [ ] À vérifier par Nathan : installer le service avec la Beta 1.6 publiée (script modifié depuis l’essai de 13:37)

## Arrêt au lancement avec SIP activé (2026-12-30, Beta 1.6.1)

- [x] Cause : signature sans certificat et validation des bibliothèques. Présent dans la 1.5 et la 1.6, invisible sur le Mac de développement (SIP désactivé)
- [x] Permission `disable-library-validation`, contrôle dans `sign-app.sh`, test
- [x] Vérifié par Nathan sur un autre Mac (macOS 27.2.1, SIP activé) : la 1.6.1 démarre et applique un profil
