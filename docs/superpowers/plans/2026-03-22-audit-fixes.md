# Audit Fixes — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Corriger les 3 vrais bugs identifiés après audit complet du code source.

**Architecture:** Chaque fix est localisé dans un seul fichier, sans impact sur les autres couches.
Les tests s'ajoutent dans les fichiers XCTest existants (ResoTests/).

**Tech Stack:** Swift 5.9, SwiftUI, XCTest, XcodeGen
**Build:** `xcodebuild build -project Reso.xcodeproj -scheme Reso -configuration Debug -destination 'platform=macOS' CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO`
**Test:** `xcodebuild test -project Reso.xcodeproj -scheme Reso -configuration Debug -destination 'platform=macOS' CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO`

---

## Contexte — Faux positifs de l'audit initial

Plusieurs bugs signalés par l'audit subagent étaient inexacts. Après lecture directe du code :

- **Shell injection** → déjà protégé par `validateArgument` + `escapeForShell` (POSIX single-quoting)
- **WoL lastWakeAt** → `wakeDevice()` appelle bien `wolStore.recordWake(device)` (ligne 272 LANScannerViewModel)
- **DNS resolution time** → `measureDNSResolution()` est implémenté et peuplé (MonitoringService ligne 284)
- **LAN hostname/Bonjour** → les deux sont implémentés dans LANScannerService et appelés dans les 5 phases du scan
- **Throughput spike** → géré avec `?? 1.0` (MonitoringService ligne 127)
- **SCDynamicStore sans récupération** → fallback timer 30s avec logging (NetworkService ligne 297-345)
- **DebugConsoleService non capé** → déjà cap à 500 (ligne 63)
- **AutoSwitchService réévalue trop souvent** → déjà guard `currentSSID != lastKnownSSID` (ligne 119)

---

## Vrais bugs confirmés

### Bug 1 — Sudoers wildcard trop large (`SudoersManager.swift:50`)
**Problème :** Le fichier installe `networksetup *` qui autorise toutes les sous-commandes de networksetup avec root, y compris des commandes destructives (`-setcomputername`, `-setairportpower`, `-removeallnetworkservices`...).
**Fix :** Énumérer les 15 sous-commandes exactement utilisées par NetworkApplier.

### Bug 2 — Proxy host + port vide passe la validation (`ProfileFormViewModel.swift`)
**Problème :** Quand `proxyHTTPHost = "proxy.example.com"` et `proxyHTTPPort = ""`, le debounce subscriber vide `proxyHTTPPortError = nil` (guard `!value.isEmpty`). Du coup `isValid` voit `proxyHTTPPortError == nil` et renvoie `true`. Un profil avec proxy cassé est sauvegardé et échoue silencieusement à l'application.
**Fix :** Dans `isValid`, vérifier que le port est non-vide quand l'hôte est non-vide.

### Bug 3 — Widget rechargé à chaque refresh sans diffing (`NetworkService.swift:83`)
**Problème :** `publishWidgetData()` appelle `WidgetCenter.shared.reloadAllTimelines()` à chaque `refresh()`, même si les données réseau n'ont pas changé. `refresh()` est déclenché par SCDynamicStore à chaque événement réseau (souvent). Gaspillage batterie + CPU widget inutile.
**Fix :** Mémoriser le dernier état publié et ne recharger que si les champs clés changent.

---

## Task 1 — Sudoers : énumérer les sous-commandes autorisées

**Files:**
- Modify: `Reso/Services/SudoersManager.swift:48-54`

**Sous-commandes utilisées par NetworkApplier (exhaustif) :**
```
-setdhcp, -setmanual, -setdnsservers, -setsearchdomains,
-setv6automatic, -setv6off, -setv6manual,
-setwebproxy, -setwebproxystate,
-setsecurewebproxy, -setsecurewebproxystate,
-setsocksfirewallproxy, -setsocksfirewallproxystate,
-setautoproxyurl, -setproxybypassdomains
```

- [ ] **Step 1 : Modifier le contenu du fichier sudoers dans `SudoersManager.install()`**

Remplacer dans `SudoersManager.swift` la ligne :
```swift
"\(username) ALL=(root) NOPASSWD: /usr/sbin/networksetup *",
```

Par les lignes suivantes :
```swift
// IPv4
"\(username) ALL=(root) NOPASSWD: /usr/sbin/networksetup -setdhcp *",
"\(username) ALL=(root) NOPASSWD: /usr/sbin/networksetup -setmanual *",
// DNS
"\(username) ALL=(root) NOPASSWD: /usr/sbin/networksetup -setdnsservers *",
"\(username) ALL=(root) NOPASSWD: /usr/sbin/networksetup -setsearchdomains *",
// IPv6
"\(username) ALL=(root) NOPASSWD: /usr/sbin/networksetup -setv6automatic *",
"\(username) ALL=(root) NOPASSWD: /usr/sbin/networksetup -setv6off *",
"\(username) ALL=(root) NOPASSWD: /usr/sbin/networksetup -setv6manual *",
// Proxy HTTP
"\(username) ALL=(root) NOPASSWD: /usr/sbin/networksetup -setwebproxy *",
"\(username) ALL=(root) NOPASSWD: /usr/sbin/networksetup -setwebproxystate *",
// Proxy HTTPS
"\(username) ALL=(root) NOPASSWD: /usr/sbin/networksetup -setsecurewebproxy *",
"\(username) ALL=(root) NOPASSWD: /usr/sbin/networksetup -setsecurewebproxystate *",
// Proxy SOCKS
"\(username) ALL=(root) NOPASSWD: /usr/sbin/networksetup -setsocksfirewallproxy *",
"\(username) ALL=(root) NOPASSWD: /usr/sbin/networksetup -setsocksfirewallproxystate *",
// Proxy PAC / Bypass
"\(username) ALL=(root) NOPASSWD: /usr/sbin/networksetup -setautoproxyurl *",
"\(username) ALL=(root) NOPASSWD: /usr/sbin/networksetup -setproxybypassdomains *",
```

- [ ] **Step 2 : Build**
```bash
xcodebuild build -project Reso.xcodeproj -scheme Reso -configuration Debug \
  -destination 'platform=macOS' CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO \
  2>&1 | grep -E "error:|Build succeeded"
```
Expected: `Build succeeded`

- [ ] **Step 3 : Commit**
```bash
git add Reso/Services/SudoersManager.swift
git commit -m "security: restreindre les droits sudoers aux sous-commandes networksetup utilisées"
```

---

## Task 2 — Proxy : bloquer host non-vide avec port vide

**Files:**
- Modify: `Reso/ViewModels/ProfileFormViewModel.swift:83-87`
- Test: `ResoTests/ProfileTests.swift` (ajouter une section proxy)

- [ ] **Step 1 : Écrire les tests qui échouent**

Dans `ResoTests/ProfileTests.swift`, ajouter à la fin de la classe existante :

```swift
// MARK: - Proxy port validation

@MainActor
func testProxyHostWithEmptyPortIsInvalid() async throws {
    let vm = ProfileFormViewModel()
    vm.name = "Test"
    vm.selectedInterfaceName = "en0"
    vm.selectedInterfaceDisplayName = "Wi-Fi"
    vm.proxyEnabled = true
    vm.proxyHTTPHost = "proxy.example.com"
    vm.proxyHTTPPort = ""   // Port vide alors que l'hôte est défini
    XCTAssertFalse(vm.isValid, "Un hôte proxy sans port ne doit pas être valide")
}

@MainActor
func testProxyHostWithValidPortIsValid() async throws {
    let vm = ProfileFormViewModel()
    vm.name = "Test"
    vm.selectedInterfaceName = "en0"
    vm.selectedInterfaceDisplayName = "Wi-Fi"
    vm.proxyEnabled = true
    vm.proxyHTTPHost = "proxy.example.com"
    vm.proxyHTTPPort = "8080"
    // Attendre que la validation Combine se déclenche
    try await Task.sleep(for: .milliseconds(400))
    XCTAssertTrue(vm.isValid, "Un hôte proxy avec port valide doit être valide")
}

@MainActor
func testProxySOCKSHostWithEmptyPortIsInvalid() async throws {
    let vm = ProfileFormViewModel()
    vm.name = "Test"
    vm.selectedInterfaceName = "en0"
    vm.selectedInterfaceDisplayName = "Wi-Fi"
    vm.proxyEnabled = true
    vm.proxySOCKSHost = "socks.example.com"
    vm.proxySOCKSPort = ""
    XCTAssertFalse(vm.isValid, "Un hôte SOCKS sans port ne doit pas être valide")
}

@MainActor
func testProxyDisabledWithEmptyPortIsValid() async throws {
    let vm = ProfileFormViewModel()
    vm.name = "Test"
    vm.selectedInterfaceName = "en0"
    vm.selectedInterfaceDisplayName = "Wi-Fi"
    vm.proxyEnabled = false
    vm.proxyHTTPHost = "proxy.example.com"
    vm.proxyHTTPPort = ""   // Ne doit pas bloquer si proxy désactivé
    XCTAssertTrue(vm.isValid, "Proxy désactivé — les champs port ne doivent pas bloquer")
}
```

- [ ] **Step 2 : Lancer les tests pour vérifier qu'ils échouent**
```bash
xcodebuild test -project Reso.xcodeproj -scheme Reso -configuration Debug \
  -destination 'platform=macOS' CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO \
  -only-testing:ResoTests/ProfileTests/testProxyHostWithEmptyPortIsInvalid \
  2>&1 | grep -E "FAIL|PASS|error:"
```
Expected: `testProxyHostWithEmptyPortIsInvalid` FAIL (bug n'est pas encore corrigé)

- [ ] **Step 3 : Corriger `isValid` dans `ProfileFormViewModel.swift`**

Remplacer les 3 lignes de validation proxy dans `isValid` :
```swift
        if proxyEnabled {
            if !proxyHTTPHost.isEmpty && proxyHTTPPortError != nil { return false }
            if !proxyHTTPSReusesHTTP && !proxyHTTPSHost.isEmpty && proxyHTTPSPortError != nil { return false }
            if !proxySOCKSHost.isEmpty && proxySOCKSPortError != nil { return false }
        }
```

Par :
```swift
        if proxyEnabled {
            if !proxyHTTPHost.isEmpty && (proxyHTTPPort.isEmpty || proxyHTTPPortError != nil) { return false }
            if !proxyHTTPSReusesHTTP && !proxyHTTPSHost.isEmpty && (proxyHTTPSPort.isEmpty || proxyHTTPSPortError != nil) { return false }
            if !proxySOCKSHost.isEmpty && (proxySOCKSPort.isEmpty || proxySOCKSPortError != nil) { return false }
        }
```

- [ ] **Step 4 : Lancer tous les tests proxy**
```bash
xcodebuild test -project Reso.xcodeproj -scheme Reso -configuration Debug \
  -destination 'platform=macOS' CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO \
  -only-testing:ResoTests/ProfileTests \
  2>&1 | grep -E "FAIL|PASS|error:|Test Suite"
```
Expected: tous PASS

- [ ] **Step 5 : Lancer la suite complète pour contrôler les régressions**
```bash
xcodebuild test -project Reso.xcodeproj -scheme Reso -configuration Debug \
  -destination 'platform=macOS' CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO \
  2>&1 | grep -E "FAIL|error:|Test Suite.*passed"
```
Expected: `Test Suite 'All tests' passed`

- [ ] **Step 6 : Commit**
```bash
git add Reso/ViewModels/ProfileFormViewModel.swift ResoTests/ProfileTests.swift
git commit -m "fix: bloquer la validation proxy quand l'hôte est défini mais le port est vide"
```

---

## Task 3 — Widget : ne recharger que si les données ont changé

**Files:**
- Modify: `Reso/Services/NetworkService.swift:59-84`

La solution la plus simple : comparer les champs qui influencent réellement l'affichage widget (IP active, interface, SSID, connectivité) avant d'appeler `WidgetCenter.shared.reloadAllTimelines()`. On stocke le hash des champs clés.

- [ ] **Step 1 : Ajouter l'état de tracking dans NetworkService**

Dans `NetworkService`, ajouter une propriété private juste avant `init()` :

```swift
/// Hash des données widget précédemment publiées — évite les rechargements inutiles.
private var lastPublishedWidgetHash: Int?
```

- [ ] **Step 2 : Modifier `publishWidgetData()` pour diffing**

Remplacer le corps de `publishWidgetData()` :
```swift
    func publishWidgetData() {
        let active = interfaces.first { $0.isActive }
        let typeStr: String? = active.map {
            switch $0.type {
            case .wifi: return "wifi"
            case .ethernet: return "ethernet"
            default: return "other"
            }
        }

        let data = WidgetData(
            activeInterfaceName: active?.displayName,
            activeIP: active?.ipv4Address,
            interfaceType: typeStr,
            ssid: active?.ssid,
            isConnected: active != nil,
            lastUpdated: Date(),
            throughputSamples: nil,
            favoriteProfiles: nil
        )
        WidgetDataProvider.save(data)
        WidgetCenter.shared.reloadAllTimelines()
    }
```

Par :
```swift
    func publishWidgetData() {
        let active = interfaces.first { $0.isActive }
        let typeStr: String? = active.map {
            switch $0.type {
            case .wifi: return "wifi"
            case .ethernet: return "ethernet"
            default: return "other"
            }
        }

        // Calculer un hash sur les champs affichés par le widget
        var hasher = Hasher()
        hasher.combine(active?.displayName)
        hasher.combine(active?.ipv4Address)
        hasher.combine(typeStr)
        hasher.combine(active?.ssid)
        hasher.combine(active != nil)
        let newHash = hasher.finalize()

        // Ne recharger le widget que si les données ont changé
        guard newHash != lastPublishedWidgetHash else { return }
        lastPublishedWidgetHash = newHash

        let data = WidgetData(
            activeInterfaceName: active?.displayName,
            activeIP: active?.ipv4Address,
            interfaceType: typeStr,
            ssid: active?.ssid,
            isConnected: active != nil,
            lastUpdated: Date(),
            throughputSamples: nil,
            favoriteProfiles: nil
        )
        WidgetDataProvider.save(data)
        WidgetCenter.shared.reloadAllTimelines()
    }
```

- [ ] **Step 3 : Build**
```bash
xcodebuild build -project Reso.xcodeproj -scheme Reso -configuration Debug \
  -destination 'platform=macOS' CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO \
  2>&1 | grep -E "error:|Build succeeded"
```
Expected: `Build succeeded`

- [ ] **Step 4 : Suite de tests complète**
```bash
xcodebuild test -project Reso.xcodeproj -scheme Reso -configuration Debug \
  -destination 'platform=macOS' CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO \
  2>&1 | grep -E "FAIL|error:|Test Suite.*passed"
```
Expected: `Test Suite 'All tests' passed`

- [ ] **Step 5 : Commit**
```bash
git add Reso/Services/NetworkService.swift
git commit -m "perf: éviter les rechargements widget inutiles via diffing sur les champs clés"
```

---

## Vérification finale

- [ ] **Build release propre**
```bash
xcodebuild build -project Reso.xcodeproj -scheme Reso -configuration Release \
  -destination 'platform=macOS' CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO \
  2>&1 | grep -E "error:|warning:|Build succeeded"
```

- [ ] **Tests complets**
```bash
xcodebuild test -project Reso.xcodeproj -scheme Reso -configuration Debug \
  -destination 'platform=macOS' CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO \
  2>&1 | tail -5
```
Expected: aucun FAIL, aucune erreur de compilation.

---

## Résumé des fichiers modifiés

| Fichier | Modification |
|---------|-------------|
| `Reso/Services/SudoersManager.swift` | Wildcard `networksetup *` → 15 sous-commandes spécifiques |
| `Reso/ViewModels/ProfileFormViewModel.swift` | `isValid` : proxy host + port vide → invalide |
| `Reso/Services/NetworkService.swift` | `publishWidgetData()` : diffing avant reload widget |
| `ResoTests/ProfileTests.swift` | 4 tests proxy port validation |
