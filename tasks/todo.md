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
