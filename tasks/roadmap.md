# Reso — Feuille de route post-audit

Générée le 2026-03-22 à partir de l'audit complet (5 domaines : sécurité, Swift/architecture,
performance, accessibilité, tests). 18 critiques · 41 importants · 35 mineurs.

Chaque tâche est référencée par son ID d'audit (SEC-C1, ARC-I2, etc.) pour traçabilité.
Validation : `xcodebuild test` après chaque phase, 173 tests minimum.

---

## Phase 1 — Sécurité critique
> Priorité absolue. Ces findings exposent à une escalade de privilèges locale.

- [x] **SEC-C1/C3 — SudoersManager : TOCTOU + visudo manquant**
  `SudoersManager.swift:80-97`
  - Remplacer `/tmp` par `mkdtemp` (répertoire temp sécurisé, permissions 700)
  - Permissions du fichier temp : `0600` immédiatement après création
  - Ajouter `visudo -c -f <temp>` dans la chaîne de commandes AVANT le `cp`
  - Chaîne finale : `mkdir -p /etc/sudoers.d && visudo -c -f <temp> && cp <temp> /etc/sudoers.d/reso && chmod 0440 ... && chown root:wheel ...`
  - Si `visudo -c` échoue → lever `AppError.privilegeRequired` et nettoyer le temp

- [x] **ARC-C3 — SudoersManager : path non échappé dans la commande shell**
  `SudoersManager.swift:91-97`
  - `tempPath` et `sudoersFilePath` → passer par `escapeForShell()` (déjà dans `NetworkApplier`)
  - Ou mieux : utiliser `Process.arguments` array au lieu de shell string

- [x] **SEC-C2 — Wildcards sudoers (documentation + évaluation de restriction)**
  `SudoersManager.swift:48-77`
  - Documenter dans le code que `*` permet à tout processus du même UID de modifier
    la config réseau sans prompt (risque accepté pour l'UX, mais à documenter)
  - Évaluer si le nom de service peut être restreint aux services connus au moment
    de l'installation (lire `networksetup -listallnetworkservices` → générer des règles fixes)

- [x] **SEC-I1 — Validation sémantique pacURL, bypassDomains, searchDomains**
  `NetworkApplier.swift:82-93, 181-201`
  - `pacURL` : valider que le schéma est `http://` ou `https://` uniquement (pas `file://`, `javascript:`)
  - `searchDomains` : regex pattern domaine strict `[a-zA-Z0-9.-]+`
  - `bypassDomains` : idem + accepter `*.` prefix

- [x] **SEC-M3 — Fallback sauvegarde en clair sans alerte utilisateur**
  `ProfileStore.swift:166-172`, `HistoryStore.swift:76-80`, `WoLStore.swift:69-74`
  - Si la clé Keychain est absente → ne pas fallback silencieusement
  - Lever une erreur et afficher une alerte utilisateur via `FeedbackBanner`

**Validation phase 1 :** build + 196 tests passent. ✅ 2026-03-22

---

## Phase 2 — Concurrence et architecture critique
> Risques de crash (dangling pointer, thread starvation) et de freeze UI.

- [x] **ARC-C1 — Dangling pointer SCDynamicStore**
  `NetworkService.swift:281-295`
  - Stocker `dynamicStore: SCDynamicStore?` en propriété de classe
  - Dans `deinit` : `SCDynamicStoreSetDispatchQueue(store, nil)` puis `dynamicStore = nil`
  - Vérifier que la branche fallback timer (ligne 303) n'active pas le store sans stocker la référence

- [x] **ARC-C2 / PERF-C1 — `waitUntilExit()` remplacé par `terminationHandler` partout**
  - `DiagnosticService.swift:70-71` (dnsLookup) → `terminationHandler` + `withCheckedContinuation`
  - `SudoersManager.swift:145-146` → idem
  - Modèle de référence : `MonitoringService.measureLatency` (déjà correct)

- [x] **PERF-C1 — `collectSample()` hors du MainActor** *(inclus dans ARC-C2)*
  `MonitoringService.swift:152-156`
  - Marquer `collectSample()` comme `nonisolated`
  - Les `async let latencyResult` et `async let dnsResult` restent sur threads background
  - Revenir sur `@MainActor` uniquement pour `samples.append(sample)` et `publishThroughputToWidget()`
  - Vérifier que le timer `monitorTask` reste sur MainActor pour le `stop()` / `start()`

- [x] **PERF-C3 — LANScannerService : `waitUntilExit()` → `terminationHandler`**
  `LANScannerService.swift:100-130`
  - Remplacer `DispatchQueue.global + waitUntilExit` par le pattern `terminationHandler + continuation`
  - Vérifier que la concurrence `concurrency: 50` est maintenue (TaskGroup avec semaphore si besoin)

- [x] **ARC-I1 — Timer fallback non invalidé**
  `NetworkService.swift:344-352`
  - Stocker le timer dans `private var fallbackTimer: Timer?`
  - Dans `deinit` : `fallbackTimer?.invalidate(); fallbackTimer = nil`

- [x] **ARC-I2 — Task non annulable dans `applyAutoSwitchProfile`**
  `AutoSwitchService.swift:202-233`
  - Stocker la Task : `private var applyTask: Task<Void, Never>?`
  - Annuler la précédente avant d'en créer une nouvelle : `applyTask?.cancel()`

- [x] **ARC-I3 — `readabilityHandler` non nettoyé dans `stopPing()`**
  `DiagnosticViewModel.swift:96`
  - Avant `pingProcess = nil`, nettoyage explicite :
    `(pingProcess?.standardOutput as? Pipe)?.fileHandleForReading.readabilityHandler = nil`

- [x] **ARC-I6 — `ResoLogger.console` : variable statique mutable non-isolated**
  `ResoLogger.swift:22`
  - Annoter `@MainActor static var console: DebugConsoleService?`
  - Adapter tous les sites d'écriture (uniquement `ResoApp.body` via `.onAppear`)

- [x] **ARC-I4 — `onChange(of:)` API dépréciée → nouvelle signature**
  `MonitoringDashboardView.swift:115`
  - Remplacer `onChange(of: samples.count) { newCount in }` par `onChange(of: samples.count) { _, newCount in }`
  - Sweep complet des `onChange(of:)` single-value dans tous les fichiers Views

- [x] **ARC-I5 — Race condition validation gateway (debounce 300ms)**
  `ProfileFormViewModel.swift:71`
  - `isValid` doit se baser uniquement sur les états `*Error` déjà calculés par les pipelines Combine
  - Supprimer les double-calculs `IPValidator.isValidIPv4(ip) && ipError == nil`
  - Ajouter la validation de `gatewayError` dans `isValid`

- [x] **ARC-M13 — `guard self != nil` suivi d'un `await` → pattern incorrect**
  `AutoSwitchService.swift:79-85`
  - Remplacer `guard self != nil else { return }; await self?.method()` par `guard let self else { return }; await method()`

**Validation phase 2 :** build + 196 tests passent. ✅ 2026-03-23

---

## Phase 3 — Performance
> Jank UI, consommation CPU excessive, I/O sur le main thread.

- [x] **PERF-C2 — `save()` asynchrone dans les 3 stores**
  `ProfileStore.swift:158-178`, `HistoryStore.swift:69-87`, `WoLStore.swift:62-79`
  - Extraire JSON encoding + AES + écriture disque dans `Task.detached(priority: .utility)`
  - Revenir sur `@MainActor` uniquement pour la mise à jour des `@Published` après confirmation

- [x] **PERF-C4 — `publishThroughputToWidget()` hors de la boucle critique**
  `MonitoringService.swift:188-217`
  - Créer un debounce séparé (`Task.sleep(for: .seconds(30))`) dans une Task dédiée
  - Ne plus déclencher sur `samples.count % 10`
  - Déplacer la sérialisation JSON + `WidgetCenter` dans `Task.detached`

- [x] **PERF-I2 — LANScannerViewModel : batch updates `@Published hosts`**
  `LANScannerViewModel.swift:150-166`
  - Accumuler les découvertes dans un dictionnaire local `[String: LANHost]` pendant le sweep
  - Une seule assignation `hosts = dict.values.sorted(...)` à la fin de chaque phase
  - Supprimer les `firstIndex(where:)` O(n) en cours de scan

- [x] **PERF-I3 — `samples60s` et `stats()` mémoïsés**
  `MonitoringService.swift:23-25`
  - Calculer `cachedStats60s` et `cachedStats5min` une fois par `collectSample()` (pas à chaque accès)
  - Stocker comme `@Published var stats60s: MonitoringStats` mis à jour dans `collectSample()`

- [x] **PERF-I4 — `filteredProfiles` et `groupedProfiles` non recalculés à chaque render**
  `ProfileViewModel.swift:43-69`
  - Convertir en `@Published var filteredProfiles: [NetworkProfile]`
  - Mettre à jour via `.sink` sur `profileStore.$profiles` + `$searchText` (Combine pipeline)

- [x] **PERF-I5 — `HistoryStore.maxEntries` mis en cache**
  `HistoryStore.swift:16-19`
  - Observer `AppSettings.historyMaxEntriesKey` via `NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)`
  - Stocker la valeur dans `private var cachedMaxEntries: Int`

- [x] **PERF-I7 — `NetworkApplier.resolveNetworkServiceName` mis en cache**
  `NetworkApplier.swift:427-443`
  - Stocker dans `private var serviceNameCache: [String: String]` invalidé lors d'un refresh `NetworkService`

- [x] **Mineurs performance** *(effectivePingTarget supprimé, DateFormatter statique — timer 0.2s conservé intentionnellement)*
  - `MonitoringService.swift:54-62` : supprimer `effectivePingTarget`, utiliser uniquement `pingTargetLabel`
  - `ProfileViewModel.swift:249` : `DateFormatter` statique (ou `lazy static`)
  - `LANScannerViewModel.swift:128` : timer scan `0.2s` → `1.0s`
  - `MonitoringService.swift:167` : `pingSuccessWindow` Array → utiliser `ArraySlice` ou index circulaire
  - `WoLService.swift` : ajouter `SO_SNDTIMEO` sur le socket UDP
  - `NetworkApplier.swift` + `AutoSwitchService.swift` : `recentEvents.removeFirst()` Array → `ArrayDeque` ou ring buffer

**Validation phase 3 :** build + 196 tests passent. ✅ 2026-03-23

---

## Phase 4 — Tests : isolation et couverture critique
> Objectif : passer de ~55% à >85% de couverture comportementale, sans tests fragiles.

### Sous-phase 4a — Infrastructure (préalable à tout)

- [x] **TEST-C2 — Injecter `storageURL` dans `ProfileStore`, `HistoryStore`, `WoLStore`**
  - Ajouter `init(storageURL: URL? = nil)` à chaque store
  - Dans les tests : passer `FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)`
  - Ajouter `tearDownWithError()` qui supprime le répertoire temporaire
  - **Critique** : sans ça, les tests risquent d'effacer les données de l'utilisateur

- [x] **TEST-I1 — `tearDown()` dans tous les fichiers de test**
  - `WoLStoreTests` : supprimer le répertoire temp
  - `ProfileTests` (classes avec stores) : supprimer temp + reset UserDefaults modifiés
  - `MonitoringTests` : `service.stop()` après chaque test
  - `AutoSwitchTests` : annuler les tâches en cours

- [x] **TEST-C3 — Tests réseau → isoler en CI**
  - `DiagnosticTests.swift:8-37` : remplacer par un protocole injectable `ExternalIPFetcher`, `DNSResolver`
  - Créer des stubs qui retournent des valeurs fixes
  - Déplacer les tests réels dans un target `ResoIntegrationTests` avec `#if !CI` ou `XCTSkipIf(!NetworkReachability.isConnected)`
  - Supprimer l'assertion conditionnelle `if !ip.hasPrefix("Erreur")` → assertion franche

### Sous-phase 4b — Couverture critique manquante

- [x] **TEST-C1 — Créer `WoLServiceTests.swift`**
  - `parseMACAddress` : formats `aa:bb:cc:dd:ee:ff`, `AA-BB-CC-DD-EE-FF`, tirets, 5 octets, vide, caractères invalides
  - `buildMagicPacket` : longueur = 102, 6 premiers octets = `0xFF`, MAC répétée 16 fois
  - Broadcast address : calculée correctement depuis une IP/masque donnée

- [x] **TEST-C5 — `NetworkSetupExecutor` protocol + tests de `apply()`**
  - Créer `protocol NetworkSetupExecutor { func run(command: String, arguments: [String], mode: ExecutionMode) throws }`
  - `NetworkApplier` utilise le protocole (injection via `init(executor:)`)
  - Mock `MockNetworkSetupExecutor` capture les commandes dans un tableau
  - Tests : DHCP → vérifie que `-setdhcp` est appelé ; Static invalide → erreur ; Proxy PAC → commande correcte

- [x] **TEST-C4 — AutoSwitchService : cooldown, events, `(disconnected)`**
  - `isSSIDInCooldown` : ajouter un SSID, vérifier blocage, attendre expiration, vérifier levée
  - `(disconnected)` : profil avec SSID `(disconnected)` doit matcher quand `currentSSID == nil`
  - `recentEvents` : vérifier trim à 20 entrées
  - `evaluateSSIDChange` : guard `currentSSID != lastKnownSSID`

- [x] **TEST-C6 — Isoler `testProfileStoreCRUD` et ses congénères**
  - Ne plus dépendre du count initial (storageURL temp → toujours vide au départ)
  - Vérifier `XCTAssertEqual(store.profiles.count, 1)` (pas `initial + 1`)

- [x] **TEST-I4 — `ProfileStore.setDefault` et `toggleFavorite`**
  - `setDefault(p1)` : `p1.isDefault == true`, tous les autres `false`
  - `toggleFavorite(p1)` : vérifier `isFavorite` togglé, `publishFavoritesToWidget` appelé

- [x] **TEST-I7 — `ProfileViewModel.filteredProfiles`, `groupedProfiles`, `saveProfile`**
  - `filteredProfiles` : searchText vide, search sur nom, sur IP, sur groupe
  - `groupedProfiles` : au moins 1 favori + 1 non-favori
  - `saveProfile` : branch création (ID absent) vs mise à jour (ID présent)

- [x] **TEST-I2 — `ProfileFormViewModel.buildProfile()` et `populate()`**
  - `buildProfile()` est synchrone pur → tester directement sans attendre le debounce
  - Vérifier le trim des espaces sur `name`, le filtrage DNS invalides, la préservation de `existingId`
  - `populate(from: NetworkInterface)` → vérifier chaque champ

- [x] **TEST-I9 — `ProfileImportExport` : logique de décodage**
  - Extraire une méthode statique `decode(from: Data) throws -> [NetworkProfile]`
  - Tester : format wrapper, format tableau brut (fallback), réassignation UUIDs à l'import, données corrompues

- [x] **TEST-I2/I3 — Remplacer les assertions vacuïtes**
  - `testResolveNetworkServiceNameForUnknownBSD` : `XCTAssertNil(name)`
  - `testValidateSudoAccessDoesNotCrash` : `XCTAssertFalse(result)` + `XCTSkipIf(SudoersManager.isConfigured)`
  - `testExternalIPFetch` : supprimer `if !ip.hasPrefix("Erreur")` → assertion franche via stub

- [x] **TEST-I3 — Remplacer les conditions silencieuses**
  - `if !SudoersManager.isConfigured { assert... }` → `try XCTSkipIf(SudoersManager.isConfigured, "...")`

- [x] **TEST-I8 — Supprimer les tests dupliqués `AntiInjectionTests`**
  - `testForbiddenCharactersRejected`, `testNewlinesAreForbidden`, `testSafeArgumentsAccepted`
    sont des doublons de `NetworkApplierTests` → supprimer

- [x] **Mineurs tests**
  - `ProfileTests.swift:119` : `store.profiles.last!` → `try XCTUnwrap(store.profiles.last)`
  - `HistoryTests` : forcer `UserDefaults.standard.removeObject(forKey: historyMaxEntriesKey)` en setUp
  - Nommage : adopter convention `test_<method>_<condition>_<expected>` pour les nouveaux tests
  - Ajouter `measure {}` block pour `EncryptionService.encrypt` (10KB payload)

**Validation phase 4 :** 260 tests passent, 1 skipped (sudoers configuré). ✅ 2026-03-23

---

## Phase 5 — Accessibilité
> WCAG 2.1 AA. Les critiques bloquent les utilisateurs VoiceOver.

### Critiques accessibilité

- [x] **UX-C1 — `StatusDot` : rendre l'état réseau audible**
  `DashboardComponents.swift:248`
  - Remplacer `.accessibilityHidden(true)` par `.accessibilityLabel(isActive ? "Interface active" : "Interface inactive")`
  - Garder `.accessibilityHidden(true)` uniquement quand le contexte parent porte déjà l'information

- [x] **UX-C2 — Contraste `textTertiary` en mode clair**
  `DashboardTheme.swift:60-62`
  - `#B0A5A5` (ratio 2.8:1) → viser ≥ `#857A7A` (ratio ~4.5:1 sur `#FFF5F0`)
  - Tester via Xcode Accessibility Inspector sur la vue la plus chargée (ProfileListView)

### Animations et motion

- [x] **UX-I1 — 5 animations `MonitoringChartView` sans guard**
  `MonitoringChartView.swift:89, 153, 219, 291, 340`
  - `.animation(.interactiveSpring(duration: 0.3), value: samples.count)` →
    `.animation(DashboardTheme.prefersReducedMotion ? nil : .interactiveSpring(duration: 0.3), value: samples.count)`

- [x] **UX-I2 — Transitions scale `LANScannerView` sans guard**
  `LANScannerView.swift:477, 489`
  - `.transition(.scale.combined(with: .opacity))` →
    `.transition(DashboardTheme.prefersReducedMotion ? .opacity : .scale.combined(with: .opacity))`

- [x] **UX-I9 — Transition scale `PlaceholderView` dans `MainView`**
  `MainView.swift:289`
  - Même correction que ci-dessus

### Tooltips manquants

- [x] **UX-I3 — `.help()` sur tous les boutons icon-only**
  - `ProfileListView.swift:112-135` : Import (`"Importer des profils…"`), Export (`"Exporter tous les profils…"`), Snapshot (`"Capturer la configuration de l'interface active"`)
  - `LANScannerView.swift` : boutons de scan, copie, Wake-on-LAN
  - `DiagnosticView.swift` : boutons d'onglets et d'action
  - `HistoryListView.swift` : boutons de tri et filtrage
  - Sweep complet des `Image(systemName:)` dans des `Button { }` sans `.help()`

### Typographie et VoiceOver

- [x] **UX-I4 — `caption2 + textTertiary` sur infos critiques → `caption + textSecondary`**
  - `ProfileListView.swift:348-349` : interface + résumé
  - `HistoryListView.swift:144` : serveurs DNS
  - `InterfaceListView.swift:156` : adresse IP
  - `MonitoringDashboardView.swift:249` : labels axis charts

- [x] **UX-I5 — Labels VoiceOver sur les `Picker`**
  - `TimeWindowPicker` : `.accessibilityLabel("Fenêtre temporelle de monitoring")`
  - `LANScannerView` sort picker : `.accessibilityLabel("Trier les hôtes par")`
  - `HistoryListView` view mode : `.accessibilityLabel("Mode d'affichage")`

- [x] **UX-I6 — `FeedbackBanner` et messages WoL → live region**
  `MainView.swift:311-327`, `LANScannerView.swift:28-42`
  - Ajouter `.accessibilityAddTraits(.isLiveRegion)` (ou `.accessibilityLiveRegion(.polite)` si disponible)

- [x] **UX-I7 — Focus initial dans `ProfileFormView`**
  `ProfileFormView.swift`
  - Ajouter `@FocusState` + `.focused($field, equals: .name)` + `.onAppear { focusedField = .name }`

- [x] **UX-I8 — `ResoLogo` : unité accessible**
  `DashboardComponents.swift:359-385`
  - Ajouter `.accessibilityElement(children: .ignore).accessibilityLabel("Logo Reso")`

- [x] **UX-I11 — `WelcomeSheet` images décoratives**
  `WelcomeSheet.swift:84, 107-113, 360-380`
  - Encapsuler les cercles décoratifs et logos dans `.accessibilityElement(children: .ignore).accessibilityHidden(true)`

- [x] **UX-M2 — `MenuBarView` : couleurs hardcodées**
  `MenuBarView.swift:34, 76`
  - `.foregroundStyle(.tertiary)` → `DashboardTheme.textTertiary`
  - `.foregroundStyle(.secondary)` → `DashboardTheme.textSecondary`

**Validation phase 5 :** 260 tests passent. ✅ 2026-03-24. Vérification manuelle VoiceOver (⌘F5) sur les vues principales recommandée.

---

## Phase 6 — Sécurité importante et mineurs architecturaux
> Findings non-bloquants mais qui améliorent la robustesse.

- [x] **SEC-I2 — Avertissement export JSON**
  `ProfileImportExport.swift:60-67`
  - Afficher une alerte/sheet avant l'export : "Les profils seront exportés en clair. Vos données de configuration réseau (proxy, DNS, SSID) seront visibles dans le fichier."
  - Option future : chiffrement avec mot de passe (AES-GCM + PBKDF2)

- [x] **SEC-M1 — Keychain : évaluer `kSecAttrAccessControl`**
  `KeychainService.swift:52-66`
  - Documenter le choix actuel (`kSecAttrAccessibleWhenUnlocked`)
  - Évaluer `.biometryCurrentSet` ou `.userPresence` pour les environnements sensibles (off par défaut)

- [x] **SEC-M2 — AES-GCM : ajouter AAD**
  `EncryptionService.swift:31`
  - Passer le chemin du fichier comme AAD : `AES.GCM.seal(plaintext, using: key, authenticating: filePathData)`
  - Migration nécessaire : version 2 du format de fichier (magic bytes `v2`)

- [x] **ARC-M4 — `LANHost.Hashable` instable**
  `LANHost.swift:7`
  - `Hashable` + `Equatable` basés sur `ipAddress` plutôt que sur `UUID()` auto-généré
  - Documenter que `id: UUID()` est uniquement pour `Identifiable` (SwiftUI)

- [x] **ARC-M5 — `NetworkConfigSnapshot` : encoder custom ou decoder auto**
  `NetworkConfigSnapshot.swift:41-57`
  - Ajouter un commentaire explicitant que l'encodeur est synthétique intentionnellement
  - Ou supprimer le decoder custom et utiliser `CodingKeys` avec valeurs par défaut (`@Default` pattern)

- [x] **ARC-M9 — `SudoersManager.isConfigured` : vérifier le contenu, pas seulement l'existence**
  `SudoersManager.swift:15`
  - Lire les 2 premières lignes du fichier et vérifier la présence du marqueur `# Reso`
  - Si le fichier est vide ou corrompu → retourner `false`

- [x] **ARC-M10 — `isValid` `ProfileFormViewModel` vs `NetworkProfile` : synchroniser**
  `ProfileFormViewModel.swift:71`, `NetworkProfile.swift:81`
  - Unifier la logique : `ProfileFormViewModel.isValid` doit déléguer à `NetworkProfile.isValid(name:interface:...)`
  - Ou s'assurer que les deux fonctions couvrent exactement les mêmes contraintes

- [x] **PERF-I6 — `NetworkApplier.resolveNetworkServiceName` : cache invalidé par NetworkService**
  `NetworkApplier.swift:427-443`
  - Cache `[String: String]` avec invalidation sur `networkService.refresh()`

**Validation phase 6 :** 265 tests passent (260 + 5 EncryptionTests AAD), 1 skipped. ✅ 2026-03-24

---

## Backlog (non-bloquant, à traiter selon capacité)

- [ ] **Distribution DMG + Sparkle** (pas de Developer ID → livraison manuelle actuelle)
- [ ] **`NetworkService` : zéro test direct** — tester `parseInterfaces()` + `IPValidator` séparément
- [ ] **`ServiceContainer` : test d'initialisation** — vérifier absence de cycles de dépendance
- [ ] **ARC-M7/M8 — `MonitoringStats` : wrap UInt64 sur `totalBytesIn`**
  - Détecter le reset du compteur (`current < previous`) et mettre `totalBytesIn = 0` pour ce cycle
- [ ] **Portage Windows via Flutter** (mémoire archivée — à considérer après stabilisation macOS)
- [ ] **Tests de performance** : `measure {}` pour `EncryptionService.encrypt`, `LANScannerService.calculateIPRange`
- [ ] **SEC-I4 — `ResoHelperProtocol`** : si le helper XPC est implémenté, ajouter whitelist + validation du token client

---

## Résumé des compteurs

| Phase | Tâches | Effort estimé |
|---|---|---|
| 1 — Sécurité critique | 5 | 1-2 jours |
| 2 — Concurrence / Architecture | 9 | 2-3 jours |
| 3 — Performance | 10 | 2-3 jours |
| 4 — Tests | 14 | 3-4 jours |
| 5 — Accessibilité | 11 | 2-3 jours |
| 6 — Mineurs | 8 | 1-2 jours |
| **Total** | **57 tâches** | **~2-3 semaines** |

Chaque phase se termine par `xcodebuild test` (173 tests minimum, puis seuil croissant avec les nouveaux tests).
