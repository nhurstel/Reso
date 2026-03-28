# UX Improvements — Plan d'implémentation

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Corriger 12 défauts UX/UI identifiés lors d'un audit complet — bugs critiques, incohérences de palette, features manquantes, accessibilité, polish.

**Architecture:** Corrections localisées, une tâche = un ou deux fichiers max. Aucune refonte d'architecture. Priorité stricte : critiques d'abord, puis importants, puis mineurs.

**Tech Stack:** Swift 5.9, SwiftUI macOS 13+, DashboardTheme (palette corail/pêche), DashboardComponents, XCTest

---

## Résumé des fichiers modifiés

| Tâche | Fichier(s) | Impact |
|-------|-----------|--------|
| 1 | LANScannerView.swift | Bug critique — alerte dismissible |
| 2 | WelcomeSheet.swift | Bug critique — feedback setupSudoers |
| 3 | MenuBarView.swift + MonitoringChartView.swift | Cohérence palette |
| 4 | NetworkConfigSnapshot.swift + HistoryTimelineView.swift | Feature stub → implémentée |
| 5 | TracerouteView.swift | Cohérence seuils latence |
| 6 | InterfaceDetailView.swift | Suppression données factices |
| 7 | MainView.swift (DetailContainer) | Transition entre vues |
| 8 | MainView.swift (SudoersSetupBanner) + WelcomeSheet.swift | Padding bug + onboarding fluide |
| 9 | ProfileFormView.swift | UX formulaire |
| 10 | DashboardComponents.swift + 3 vues | Helper NSPasteboard + symbol transition |
| 11 | ProfileFormView.swift + ProfileListView.swift + DashboardComponents.swift | Accessibilité VoiceOver |
| 12 | Multiple vues | prefersReducedMotion sweep |

---

### Task 1 — Alert LAN scanner : binding `.constant()` cassé

**Files:**
- Modify: `Reso/Views/Scanner/LANScannerView.swift:59`

**Problem:** `.alert("Scanner LAN", isPresented: .constant(vm.errorMessage != nil))` uses `.constant()` which is not a real two-way binding. When the user taps OK, the alert may not dismiss or may reappear because the binding never becomes `false` until a re-render. This is a critical SwiftUI anti-pattern.

- [ ] **Step 1: Read the existing code to confirm the exact lines**

```bash
cd /Users/nathan/Desktop/CODA/Reso && sed -n '55,65p' Reso/Views/Scanner/LANScannerView.swift
```

Confirm you see `.alert("Scanner LAN", isPresented: .constant(vm.errorMessage != nil))`.

- [ ] **Step 2: Apply the fix — replace `.constant()` with a proper two-way Binding**

In `Reso/Views/Scanner/LANScannerView.swift`, replace the alert modifier (around line 59):

```swift
// Before (exact source):
.alert("Scanner LAN", isPresented: .constant(vm.errorMessage != nil)) {
    Button("OK") { vm.errorMessage = nil }
} message: {
    Text(vm.errorMessage ?? "")
}
```

With:

```swift
// After:
.alert("Scanner LAN", isPresented: Binding(
    get: { vm.errorMessage != nil },
    set: { if !$0 { vm.errorMessage = nil } }
)) {
    Button("OK") { vm.errorMessage = nil }
} message: {
    Text(vm.errorMessage ?? "")
}
```

> Note: The OK button action `{ vm.errorMessage = nil }` is kept for belt-and-suspenders. The `Binding.set` closure also clears it on dismiss, so either path works.

- [ ] **Step 3: Build**

```bash
cd /Users/nathan/Desktop/CODA/Reso && xcodebuild build -project Reso.xcodeproj -scheme Reso -configuration Debug -destination 'platform=macOS' CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO 2>&1 | grep -E "error:|Build succeeded"
```

Expected: `Build succeeded`

---

### Task 2 — WelcomeSheet : feedback manquant pour setupSudoers

**Files:**
- Modify: `Reso/Views/Onboarding/WelcomeSheet.swift:116-121`

**Problem:** The "Configurer sudoers" button calls `privilegeVM.setupSudoers()` with no callbacks. `PrivilegeViewModel.setupSudoers(onSuccess:onError:)` already supports optional callbacks (confirmed at line 38 of PrivilegeViewModel.swift). `profileVM` (ProfileViewModel) is already available as `@EnvironmentObject` in WelcomeSheet. The `SudoersSetupBanner` in MainView.swift uses the same method with callbacks correctly (lines 355-358 of MainView.swift).

> **Note on feedback routing:** `profileVM.applySuccess` and `profileVM.applyError` are read by `MainView`'s `FeedbackBanner`. When `WelcomeSheet` is presented as a `.sheet(...)` overlay, `MainView` (the presenting view) remains active behind the sheet and its `FeedbackBanner` continues to render. The banner will appear above the sheet in the Z-stack and is visible to the user. This is the correct and intended feedback path.

- [ ] **Step 1: Read the existing code to confirm the exact lines**

```bash
cd /Users/nathan/Desktop/CODA/Reso && sed -n '115,125p' Reso/Views/Onboarding/WelcomeSheet.swift
```

Confirm you see `privilegeVM.setupSudoers()` with no callbacks on the button action.

- [ ] **Step 2: Apply the fix — add onSuccess/onError callbacks**

In `Reso/Views/Onboarding/WelcomeSheet.swift`, replace only the button action (label and style stay unchanged):

```swift
// Before:
Button {
    privilegeVM.setupSudoers()
} label: {
    Label("Configurer sudoers", systemImage: "lock.open")
}
.buttonStyle(DashboardSecondaryButtonStyle())
```

With:

```swift
// After:
Button {
    privilegeVM.setupSudoers(
        onSuccess: { profileVM.applySuccess = $0 },
        onError: { profileVM.applyError = $0 }
    )
} label: {
    Label("Configurer sudoers", systemImage: "lock.open")
}
.buttonStyle(DashboardSecondaryButtonStyle())
```

- [ ] **Step 3: Build**

```bash
cd /Users/nathan/Desktop/CODA/Reso && xcodebuild build -project Reso.xcodeproj -scheme Reso -configuration Debug -destination 'platform=macOS' CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO 2>&1 | grep -E "error:|Build succeeded"
```

Expected: `Build succeeded`

---

### Task 3 — Couleurs système hardcodées → DashboardTheme

**Files:**
- Modify: `Reso/Views/MenuBar/MenuBarView.swift:129,153`
- Modify: `Reso/Views/Monitoring/MonitoringChartView.swift:359-366`

**Problem A:** MenuBarView uses `.green`/`.red` (system colors) for the active interface icon and StatusDot. Should use `DashboardTheme.success`/`DashboardTheme.destructive`.

**Problem B:** `QualityGauge.scoreColor` uses `Color.green.opacity(0.8)` (70-90 range) and `Color.orange` (30-50 range), both system colors outside DashboardTheme.

- [ ] **Step 1: Read both files to confirm the exact code**

```bash
cd /Users/nathan/Desktop/CODA/Reso && sed -n '125,155p' Reso/Views/MenuBar/MenuBarView.swift
cd /Users/nathan/Desktop/CODA/Reso && sed -n '358,368p' Reso/Views/Monitoring/MonitoringChartView.swift
```

- [ ] **Step 2: Fix MenuBarView.swift line 129 — icon foregroundStyle**

Replace:
```swift
.foregroundStyle(activeInterface != nil ? .green : .red)
```
With:
```swift
.foregroundStyle(activeInterface != nil ? DashboardTheme.success : DashboardTheme.destructive)
```

- [ ] **Step 3: Fix MenuBarView.swift line 153 — StatusDot color**

Replace:
```swift
StatusDot(color: activeInterface != nil ? .green : .red, isActive: activeInterface != nil)
```
With:
```swift
StatusDot(color: activeInterface != nil ? DashboardTheme.success : DashboardTheme.destructive, isActive: activeInterface != nil)
```

- [ ] **Step 4: Fix MonitoringChartView.swift — scoreColor computed var**

Replace the entire `scoreColor` computed var (lines 359-366):

```swift
// Before (approximate):
private var scoreColor: Color {
    switch score {
    case 90...100: return DashboardTheme.success
    case 70..<90:  return Color.green.opacity(0.8)
    case 50..<70:  return DashboardTheme.warning
    case 30..<50:  return Color.orange
    default:       return DashboardTheme.destructive
    }
}
```

With:

```swift
// After:
private var scoreColor: Color {
    switch score {
    case 90...100: return DashboardTheme.success
    case 70..<90:  return DashboardTheme.success.opacity(0.75)
    case 50..<70:  return DashboardTheme.warning
    case 30..<50:  return DashboardTheme.destructive.opacity(0.65)
    default:       return DashboardTheme.destructive
    }
}
```

- [ ] **Step 5: Build**

```bash
cd /Users/nathan/Desktop/CODA/Reso && xcodebuild build -project Reso.xcodeproj -scheme Reso -configuration Debug -destination 'platform=macOS' CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO 2>&1 | grep -E "error:|Build succeeded"
```

Expected: `Build succeeded`

---

### Task 4 — HistoryTimeline : profileColor toujours corail (stub à implémenter)

**Files:**
- Modify: `Reso/Models/NetworkConfigSnapshot.swift`
- Modify: `Reso/Views/History/HistoryTimelineView.swift:102-110`

**Problem:** `TimelineRow.profileColorHex` always returns `"#FF9A76"` (hardcoded stub). `NetworkConfigSnapshot` doesn't store the profile color. `NetworkProfile.color` is a `String` (rawValue of `ProfileColor` enum). `ProfileColor(rawValue:).color` returns the actual SwiftUI Color.

- [ ] **Step 1: Read NetworkConfigSnapshot.swift in full**

```bash
cd /Users/nathan/Desktop/CODA/Reso && cat -n Reso/Models/NetworkConfigSnapshot.swift
```

Note the full struct definition — particularly all stored properties and any existing `init` and `init(from:)`.

- [ ] **Step 2: Read HistoryTimelineView.swift lines 91-115**

```bash
cd /Users/nathan/Desktop/CODA/Reso && sed -n '91,115p' Reso/Views/History/HistoryTimelineView.swift
```

Confirm the stub: `profileColorHex` returns `"#FF9A76"` and `profileColor` is derived from it.

- [ ] **Step 3: Add `profileColor: String` field to NetworkConfigSnapshot**

In `Reso/Models/NetworkConfigSnapshot.swift`, add the `profileColor` stored property and update `init(profile:success:errorMessage:)` to populate it. Then add a custom `init(from decoder:)` for backward compatibility (old persisted snapshots without this key decode to `"blue"`).

The updated struct body should look like:

```swift
struct NetworkConfigSnapshot: Identifiable, Codable {
    let id: UUID
    let timestamp: Date
    let profileId: UUID
    let profileName: String
    let profileColor: String          // ProfileColor.rawValue, e.g. "blue"
    let interfaceName: String
    let interfaceDisplayName: String
    let ipMode: NetworkProfile.IPMode
    let ipAddress: String
    let subnetMask: String
    let gateway: String
    let dnsServers: [String]
    let success: Bool
    let errorMessage: String?

    init(profile: NetworkProfile, success: Bool, errorMessage: String? = nil) {
        self.id = UUID()
        self.timestamp = Date()
        self.profileId = profile.id
        self.profileName = profile.name
        self.profileColor = profile.color
        self.interfaceName = profile.interfaceName
        self.interfaceDisplayName = profile.interfaceDisplayName
        self.ipMode = profile.ipMode
        self.ipAddress = profile.ipAddress
        self.subnetMask = profile.subnetMask
        self.gateway = profile.gateway
        self.dnsServers = profile.dnsServers
        self.success = success
        self.errorMessage = errorMessage
    }

    // Custom decoder — backward compat: snapshots without profileColor default to "blue"
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        timestamp = try c.decode(Date.self, forKey: .timestamp)
        profileId = try c.decode(UUID.self, forKey: .profileId)
        profileName = try c.decode(String.self, forKey: .profileName)
        profileColor = try c.decodeIfPresent(String.self, forKey: .profileColor) ?? "blue"
        interfaceName = try c.decode(String.self, forKey: .interfaceName)
        interfaceDisplayName = try c.decode(String.self, forKey: .interfaceDisplayName)
        ipMode = try c.decode(NetworkProfile.IPMode.self, forKey: .ipMode)
        ipAddress = try c.decode(String.self, forKey: .ipAddress)
        subnetMask = try c.decode(String.self, forKey: .subnetMask)
        gateway = try c.decode(String.self, forKey: .gateway)
        dnsServers = try c.decode([String].self, forKey: .dnsServers)
        success = try c.decode(Bool.self, forKey: .success)
        errorMessage = try c.decodeIfPresent(String.self, forKey: .errorMessage)
    }
}
```

Note: Do NOT add a manual `CodingKeys` enum. Swift synthesizes one automatically from all stored property names — including `profileColor`. The custom `init(from decoder:)` CAN reference the synthesized `CodingKeys.self` directly (line `let c = try decoder.container(keyedBy: CodingKeys.self)`). Swift synthesizes `CodingKeys` even when you provide a custom `init(from:)`, as long as you don't write your own explicit enum.

- [ ] **Step 4: Fix TimelineRow in HistoryTimelineView.swift**

In `TimelineRow`, replace the two computed vars (`profileColor` and `profileColorHex`) with a single one that derives the color directly from the snapshot's `profileColor` rawValue. Remove `profileColorHex` entirely (or keep it as a no-op if it is referenced elsewhere — check first with a search).

```swift
// Replace both old computed vars with:
private var profileColor: Color {
    ProfileColor(rawValue: snapshot.profileColor)?.color ?? DashboardTheme.accent
}
```

Also remove any `Color(hex: profileColorHex)` calls and replace with `profileColor` directly.

- [ ] **Step 5: Build**

```bash
cd /Users/nathan/Desktop/CODA/Reso && xcodebuild build -project Reso.xcodeproj -scheme Reso -configuration Debug -destination 'platform=macOS' CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO 2>&1 | grep -E "error:|Build succeeded"
```

Expected: `Build succeeded`

- [ ] **Step 6: Run tests**

```bash
cd /Users/nathan/Desktop/CODA/Reso && xcodebuild test -project Reso.xcodeproj -scheme Reso -configuration Debug -destination 'platform=macOS' CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO 2>&1 | grep -E "FAIL|error:|Test Suite.*passed"
```

Expected: all test suites pass, no FAILs.

---

### Task 5 — Latence : seuils incohérents et couleur hardcodée

**Files:**
- Modify: `Reso/Views/Diagnostics/TracerouteView.swift:285-290`

**Problem:** `latencyColor()` in TracerouteView has a 3-tier threshold (20/50/100ms) with `Color(hex: "#66BB6A")` hardcoded for the 50-100ms range. MonitoringDashboardView uses a 2-tier threshold (20/100ms) with DashboardTheme colors. A 60ms hop looks "good" in traceroute but "warning" in monitoring — contradictory.

- [ ] **Step 1: Read the existing latencyColor function**

```bash
cd /Users/nathan/Desktop/CODA/Reso && sed -n '283,295p' Reso/Views/Diagnostics/TracerouteView.swift
```

Confirm the 3-tier logic and the hardcoded `Color(hex: "#66BB6A")`.

- [ ] **Step 2: Replace with 2-tier DashboardTheme-only logic**

In `Reso/Views/Diagnostics/TracerouteView.swift`, replace the entire `latencyColor` function:

```swift
// Before (3-tier with hardcoded hex — actual source order):
private func latencyColor(_ latency: Double) -> Color {
    if latency < 20 { return DashboardTheme.success }
    if latency < 50 { return Color(hex: "#66BB6A") }
    if latency < 100 { return DashboardTheme.warning }
    return DashboardTheme.destructive
}
```

With:

```swift
// After (2-tier, aligned with MonitoringDashboardView):
private func latencyColor(_ latency: Double) -> Color {
    if latency < 20 { return DashboardTheme.success }
    if latency < 100 { return DashboardTheme.warning }
    return DashboardTheme.destructive
}
```

- [ ] **Step 3: Build**

```bash
cd /Users/nathan/Desktop/CODA/Reso && xcodebuild build -project Reso.xcodeproj -scheme Reso -configuration Debug -destination 'platform=macOS' CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO 2>&1 | grep -E "error:|Build succeeded"
```

Expected: `Build succeeded`

---

### Task 6 — InterfaceDetailView : BSSID/Canal non disponibles

**Files:**
- Modify: `Reso/Views/Interfaces/InterfaceDetailView.swift:41-43`

**Problem:** `DetailRow(label: "BSSID", value: "—")` and `DetailRow(label: "Canal", value: "—")` display hardcoded "—" because `NetworkInterface` doesn't expose BSSID or channel data. Showing unavailable data looks like a bug to users.

- [ ] **Step 1: Read the Wi-Fi section**

```bash
cd /Users/nathan/Desktop/CODA/Reso && sed -n '37,45p' Reso/Views/Interfaces/InterfaceDetailView.swift
```

Confirm the two `DetailRow` lines for BSSID and Canal with hardcoded `"—"`.

- [ ] **Step 2: Remove the two unavailable rows**

In `Reso/Views/Interfaces/InterfaceDetailView.swift`, replace:

```swift
if interface.type == .wifi {
    DetailSection(title: "Wi-Fi") {
        DetailRow(label: "SSID", value: interface.ssid ?? "—")
        DetailRow(label: "BSSID", value: "—")
        DetailRow(label: "Canal", value: "—")
    }
}
```

With:

```swift
if interface.type == .wifi {
    DetailSection(title: "Wi-Fi") {
        DetailRow(label: "SSID", value: interface.ssid ?? "—")
    }
}
```

- [ ] **Step 3: Build**

```bash
cd /Users/nathan/Desktop/CODA/Reso && xcodebuild build -project Reso.xcodeproj -scheme Reso -configuration Debug -destination 'platform=macOS' CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO 2>&1 | grep -E "error:|Build succeeded"
```

Expected: `Build succeeded`

---

### Task 7 — MainView : transition entre vues principales

**Files:**
- Modify: `Reso/Views/Main/MainView.swift:219-244`

**Problem:** Switching between sidebar items (Interfaces, Profiles, Diagnostics, etc.) has no animation. The content area changes abruptly because no `.transition` or `.animation` is applied to the `switch` container.

- [ ] **Step 1: Read the DetailContainer body**

```bash
cd /Users/nathan/Desktop/CODA/Reso && sed -n '217,245p' Reso/Views/Main/MainView.swift
```

Identify the `Group { switch vm.selectedSidebarItem { ... } }` block and any existing `.background` modifier.

- [ ] **Step 2: Add `.transition(.opacity)` to every case + `.animation` on the Group**

Replace the `DetailContainer` body. The full `var body: some View` should become:

```swift
var body: some View {
    Group {
        switch vm.selectedSidebarItem {
        case .interfaces:
            InterfaceListView()
                .transition(.opacity)
        case .profiles:
            ProfileListView()
                .transition(.opacity)
        case .comparison:
            ProfileComparisonView()
                .transition(.opacity)
        case .diagnostics:
            DiagnosticView()
                .transition(.opacity)
        case .scanner:
            LANScannerView(networkService: networkService, wolStore: vm.wolStore)
                .transition(.opacity)
        case .monitoring:
            MonitoringDashboardView()
                .transition(.opacity)
        case .logs:
            HistoryListView()
                .transition(.opacity)
        }
    }
    .animation(.easeInOut(duration: 0.2), value: vm.selectedSidebarItem)
    .background(DashboardTheme.background)
}
```

Keep all existing parameters on `LANScannerView` exactly as they are — only add `.transition(.opacity)` to each case and `.animation(...)` to the Group.

- [ ] **Step 3: Build**

```bash
cd /Users/nathan/Desktop/CODA/Reso && xcodebuild build -project Reso.xcodeproj -scheme Reso -configuration Debug -destination 'platform=macOS' CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO 2>&1 | grep -E "error:|Build succeeded"
```

Expected: `Build succeeded`

---

### Task 8 — SudoersSetupBanner : padding triplé + WelcomeSheet transition

**Files:**
- Modify: `Reso/Views/Main/MainView.swift:372-379`
- Modify: `Reso/Views/Onboarding/WelcomeSheet.swift:16-23`

**Problem A — SudoersSetupBanner:** The banner applies `.padding(.horizontal, 16).padding(.vertical, 12)` before `.glassCard`, then AGAIN `.padding(.horizontal, 16).padding(.vertical, 12)` THEN `.padding(.horizontal, 20).padding(.top, 12)` after. Three layers, two of which are duplicated.

**Problem B — WelcomeSheet:** `.tabViewStyle(.automatic)` on macOS does not animate between tab pages. The `.animation(.spring(), value: currentPage)` applies to the navigation dots only, not the page content. Result: abrupt page changes despite the spring animation.

- [ ] **Step 1: Read the SudoersSetupBanner padding chain**

```bash
cd /Users/nathan/Desktop/CODA/Reso && sed -n '370,380p' Reso/Views/Main/MainView.swift
```

Confirm the triple padding layers.

- [ ] **Step 2: Fix MainView.swift — remove the duplicated middle padding**

Replace:
```swift
.padding(.horizontal, 16)
.padding(.vertical, 12)
.glassCard(padding: 0, cornerRadius: 14)
.padding(.horizontal, 16)
.padding(.vertical, 12)
.padding(.horizontal, 20)
.padding(.top, 12)
```

With:
```swift
.padding(.horizontal, 16)
.padding(.vertical, 12)
.glassCard(padding: 0, cornerRadius: 14)
.padding(.horizontal, 20)
.padding(.top, 12)
```

- [ ] **Step 3: Read the WelcomeSheet TabView block**

```bash
cd /Users/nathan/Desktop/CODA/Reso && sed -n '14,25p' Reso/Views/Onboarding/WelcomeSheet.swift
```

Confirm the `TabView(selection: $currentPage)` with `.tabViewStyle(.automatic)`.

- [ ] **Step 4: Fix WelcomeSheet.swift — replace TabView with ZStack**

Replace:
```swift
TabView(selection: $currentPage) {
    welcomePage.tag(0)
    privilegesPage.tag(1)
    profilePage.tag(2)
}
.tabViewStyle(.automatic)
.animation(.spring(response: 0.4, dampingFraction: 0.85), value: currentPage)
```

With:
```swift
ZStack {
    if currentPage == 0 {
        welcomePage
            .transition(.opacity)
            .id(0)
    }
    if currentPage == 1 {
        privilegesPage
            .transition(.opacity)
            .id(1)
    }
    if currentPage == 2 {
        profilePage
            .transition(.opacity)
            .id(2)
    }
}
.animation(.spring(response: 0.4, dampingFraction: 0.85), value: currentPage)
.frame(maxWidth: .infinity, maxHeight: .infinity)
```

> Note: `.id(N)` on each branch gives each page a stable, distinct identity. Without it, SwiftUI may reuse the same view node across page switches (if the underlying types match), and the `.transition(.opacity)` will not fire.

- [ ] **Step 5: Build**

```bash
cd /Users/nathan/Desktop/CODA/Reso && xcodebuild build -project Reso.xcodeproj -scheme Reso -configuration Debug -destination 'platform=macOS' CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO 2>&1 | grep -E "error:|Build succeeded"
```

Expected: `Build succeeded`

---

### Task 9 — ProfileFormView : bouton Enregistrer grisé sans explication

**Files:**
- Modify: `Reso/Views/Profiles/ProfileFormView.swift:28-32`

**Problem:** When the form is opened fresh (empty fields), the "Enregistrer" button is disabled but no field shows an error yet (errors only appear after typing). The user doesn't know what to fill in first.

- [ ] **Step 1: Read the header HStack**

```bash
cd /Users/nathan/Desktop/CODA/Reso && sed -n '14,35p' Reso/Views/Profiles/ProfileFormView.swift
```

Confirm the header `HStack` with `Button("Annuler")`, `Spacer()`, title `Text`, `Spacer()`, `Button("Enregistrer")`.

- [ ] **Step 2: Insert a hint caption before the Enregistrer button**

In `Reso/Views/Profiles/ProfileFormView.swift`, replace the header `HStack` body:

```swift
// Before:
HStack {
    Button("Annuler", action: onCancel)
        .buttonStyle(DashboardSecondaryButtonStyle())

    Spacer()

    Text(viewModel.existingId == nil ? "Nouveau profil" : "Modifier le profil")
        .font(.headline)
        .foregroundStyle(DashboardTheme.textPrimary)

    Spacer()

    Button("Enregistrer") {
        onSave(viewModel.buildProfile())
    }
    .buttonStyle(DashboardPrimaryButtonStyle())
    .disabled(!viewModel.isValid)
}
```

With:

```swift
// After:
HStack {
    Button("Annuler", action: onCancel)
        .buttonStyle(DashboardSecondaryButtonStyle())

    Spacer()

    Text(viewModel.existingId == nil ? "Nouveau profil" : "Modifier le profil")
        .font(.headline)
        .foregroundStyle(DashboardTheme.textPrimary)

    Spacer()

    if !viewModel.isValid {
        Text("Nom et interface requis")
            .font(.caption)
            .foregroundStyle(DashboardTheme.textTertiary)
            .transition(.opacity)
    }

    Button("Enregistrer") {
        onSave(viewModel.buildProfile())
    }
    .buttonStyle(DashboardPrimaryButtonStyle())
    .disabled(!viewModel.isValid)
    .animation(.easeInOut(duration: 0.2), value: viewModel.isValid)
}
```

- [ ] **Step 3: Build**

```bash
cd /Users/nathan/Desktop/CODA/Reso && xcodebuild build -project Reso.xcodeproj -scheme Reso -configuration Debug -destination 'platform=macOS' CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO 2>&1 | grep -E "error:|Build succeeded"
```

Expected: `Build succeeded`

---

### Task 10 — NSPasteboard helper + DetailRow contentTransition

**Files:**
- Modify: `Reso/Theme/DashboardComponents.swift` (add `String.copyToPasteboard()` extension)
- Modify: `Reso/Views/Interfaces/InterfaceDetailView.swift:213-215` (use helper + contentTransition)
- Modify: `Reso/Views/Diagnostics/DiagnosticView.swift:357-359` (use helper)
- Modify: `Reso/Views/Scanner/LANScannerView.swift:327-339,364-366` (use helper — 5 call sites)

**Problem A:** `NSPasteboard.general.clearContents(); NSPasteboard.general.setString(value, forType: .string)` is copy-pasted 7 times across 3 files — a DRY violation.

**Problem B:** In `DetailRow`, the copy icon switches from `doc.on.doc` to `checkmark` without a symbol animation.

- [ ] **Step 1: Read the last 20 lines of DashboardComponents.swift**

```bash
cd /Users/nathan/Desktop/CODA/Reso && tail -20 Reso/Theme/DashboardComponents.swift
```

Find the right insertion point (after the last closing brace / after the last `MARK` section).

- [ ] **Step 2: Add the copyToPasteboard helper extension to DashboardComponents.swift**

Append at the bottom of `Reso/Theme/DashboardComponents.swift`:

```swift
// MARK: - NSPasteboard helper

extension String {
    /// Copie cette chaîne dans le presse-papiers système.
    func copyToPasteboard() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(self, forType: .string)
    }
}
```

- [ ] **Step 3: Read InterfaceDetailView.swift lines 210-228**

```bash
cd /Users/nathan/Desktop/CODA/Reso && sed -n '210,228p' Reso/Views/Interfaces/InterfaceDetailView.swift
```

Identify all `NSPasteboard.general.clearContents()` / `NSPasteboard.general.setString(...)` call sites in this file, and the copy `Image(systemName:)` line.

- [ ] **Step 4: Update InterfaceDetailView.swift — use helper + add contentTransition**

Replace each pasteboard two-liner (`clearContents()` + `setString(...)`) with `.copyToPasteboard()` called on the string being copied. For example:
```swift
// Before:
NSPasteboard.general.clearContents()
NSPasteboard.general.setString(value, forType: .string)
// After:
value.copyToPasteboard()
```

Also add `.contentTransition(.symbolEffect(.replace))` to the copy icon `Image`:
```swift
// Before:
Image(systemName: copied ? "checkmark" : "doc.on.doc")
    .foregroundStyle(copied ? DashboardTheme.accent : DashboardTheme.textTertiary)
    .font(.caption)
// After:
Image(systemName: copied ? "checkmark" : "doc.on.doc")
    .foregroundStyle(copied ? DashboardTheme.accent : DashboardTheme.textTertiary)
    .font(.caption)
    .contentTransition(.symbolEffect(.replace))
```

- [ ] **Step 5: Read DiagnosticView.swift lines 354-362**

```bash
cd /Users/nathan/Desktop/CODA/Reso && sed -n '354,362p' Reso/Views/Diagnostics/DiagnosticView.swift
```

- [ ] **Step 6: Update DiagnosticView.swift — use helper**

Replace the pasteboard two-liner(s) with `.copyToPasteboard()` on the relevant string (e.g. `vm.externalIP.copyToPasteboard()`).

- [ ] **Step 7: Read LANScannerView.swift lines 323-370**

```bash
cd /Users/nathan/Desktop/CODA/Reso && sed -n '323,370p' Reso/Views/Scanner/LANScannerView.swift
```

Identify all 5 pasteboard call sites.

- [ ] **Step 8: Update LANScannerView.swift — use helper at all 5 sites**

Replace every `NSPasteboard.general.clearContents()` + `NSPasteboard.general.setString(...)` pair with `.copyToPasteboard()` on the relevant string (e.g. `host.ipAddress.copyToPasteboard()`, `host.macAddress.copyToPasteboard()`, etc.).

- [ ] **Step 9: Build**

```bash
cd /Users/nathan/Desktop/CODA/Reso && xcodebuild build -project Reso.xcodeproj -scheme Reso -configuration Debug -destination 'platform=macOS' CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO 2>&1 | grep -E "error:|Build succeeded"
```

Expected: `Build succeeded`

---

### Task 11 — Accessibilité : labels VoiceOver sur les éléments critiques

**Files:**
- Modify: `Reso/Views/Profiles/ProfileFormView.swift` (IconPicker + ColorSwatchPicker)
- Modify: `Reso/Views/Profiles/ProfileListView.swift:354-366`
- Modify: `Reso/Theme/DashboardComponents.swift:236-255`

**Problem:** Zero `.accessibilityLabel` annotations on interactive and status elements. Critical elements are mute to VoiceOver.

- [ ] **Step 1: Read the IconPicker struct in ProfileFormView.swift**

Search for the struct definition:
```bash
cd /Users/nathan/Desktop/CODA/Reso && grep -n "struct IconPicker\|struct ColorSwatchPicker" Reso/Views/Profiles/ProfileFormView.swift
```

Then read those sections:
```bash
cd /Users/nathan/Desktop/CODA/Reso && sed -n '<start_line>,<end_line>p' Reso/Views/Profiles/ProfileFormView.swift
```

- [ ] **Step 2: Add accessibilityLabel to IconPicker grid buttons**

For each icon `Button` inside the grid, add `.accessibilityLabel("Icône \(icon)")` after the button label closure. For the picker toggle button (the one that opens/closes the picker), add `.accessibilityLabel("Changer l'icône : \(selected)")`.

- [ ] **Step 3: Read the ColorSwatchPicker struct**

Read the struct body (lines found in Step 1).

- [ ] **Step 4: Add accessibilityLabel to ColorSwatchPicker circles**

For each color circle `Button`, add:
```swift
.accessibilityLabel(ProfileColor(rawValue: colorRaw)?.label ?? colorRaw)
```

(`ProfileColor` has a `label` computed var returning localized strings like "Bleu", "Rouge", etc.)

- [ ] **Step 5: Read ProfileListView.swift lines 354-366**

```bash
cd /Users/nathan/Desktop/CODA/Reso && sed -n '354,366p' Reso/Views/Profiles/ProfileListView.swift
```

Identify the apply (bolt) button.

- [ ] **Step 6: Add accessibilityLabel to the apply button**

Add `.accessibilityLabel` **on the `Button` itself**, placed after any existing `.help(...)` modifier — NOT on the `Image` inside the button label:

```swift
Button { ... } label: {
    Image(systemName: "bolt.fill")
}
.help("Appliquer ce profil")
.accessibilityLabel("Appliquer \(profile.name)")  // on Button, after .help
```

- [ ] **Step 7: Read DashboardComponents.swift lines 236-255**

```bash
cd /Users/nathan/Desktop/CODA/Reso && sed -n '236,255p' Reso/Theme/DashboardComponents.swift
```

Identify the `StatusDot` struct body.

- [ ] **Step 8: Make StatusDot decorative (hidden from VoiceOver)**

`StatusDot` is purely decorative — the text label next to it already conveys the connection state. Add `.accessibilityHidden(true)` to the `Circle()`:

```swift
Circle()
    .fill(color)
    .frame(width: size, height: size)
    .shadow(color: color.opacity(0.5), radius: isActive ? 4 : 0)
    .accessibilityHidden(true)
```

- [ ] **Step 9: Build**

```bash
cd /Users/nathan/Desktop/CODA/Reso && xcodebuild build -project Reso.xcodeproj -scheme Reso -configuration Debug -destination 'platform=macOS' CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO 2>&1 | grep -E "error:|Build succeeded"
```

Expected: `Build succeeded`

---

### Task 12 — prefersReducedMotion : animations non respectées

**Files:** Multiple view files with hardcoded `.spring()` or `.easeInOut()` animations not guarded by `DashboardTheme.prefersReducedMotion`.

**Scope:** Replace or guard **looping or high-frequency animations** and **layout-change animations** triggered by user interaction. Do NOT touch one-time transitions (appearing views, alerts) — focus on repeated `withAnimation` calls.

- [ ] **Step 1: Find all withAnimation call sites across view files**

```bash
cd /Users/nathan/Desktop/CODA/Reso && grep -rn "withAnimation" Reso/Views/ --include="*.swift"
```

Note every file and line number. Exclude any that already contain `prefersReducedMotion`.

- [ ] **Step 2: Fix HistoryTimelineView.swift — expansion animation**

Find the `onTapGesture` handler that calls `withAnimation(.spring())` to expand/collapse a row. Replace:
```swift
withAnimation(.spring()) { ... }
```
With:
```swift
withAnimation(DashboardTheme.prefersReducedMotion ? nil : .spring()) { ... }
```

- [ ] **Step 3: Fix WelcomeSheet.swift — navigation dots animation**

Find the `.animation(.spring(response: 0.3), value: currentPage)` on the navigation dots `HStack`. Replace:
```swift
.animation(.spring(response: 0.3), value: currentPage)
```
With:
```swift
.animation(DashboardTheme.prefersReducedMotion ? nil : .spring(response: 0.3), value: currentPage)
```

- [ ] **Step 4: Fix remaining withAnimation calls from Step 1 output**

For each remaining `withAnimation` call in the list (ProfileListView, LANScannerView, and any other view files), apply the same guard pattern:
```swift
// Before:
withAnimation(.easeInOut(duration: 0.2)) { ... }
// After:
withAnimation(DashboardTheme.prefersReducedMotion ? nil : .easeInOut(duration: 0.2)) { ... }
```

Skip any calls that are already guarded or that control one-time appearing/disappearing views.

- [ ] **Step 5: Build**

```bash
cd /Users/nathan/Desktop/CODA/Reso && xcodebuild build -project Reso.xcodeproj -scheme Reso -configuration Debug -destination 'platform=macOS' CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO 2>&1 | grep -E "error:|Build succeeded"
```

Expected: `Build succeeded`

- [ ] **Step 6: Run full test suite**

```bash
cd /Users/nathan/Desktop/CODA/Reso && xcodebuild test -project Reso.xcodeproj -scheme Reso -configuration Debug -destination 'platform=macOS' CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO 2>&1 | grep -E "FAIL|error:|Test Suite.*passed"
```

Expected: all test suites pass, no FAILs.

---

## Verification finale

After all 12 tasks are complete, run the full test suite one final time:

```bash
cd /Users/nathan/Desktop/CODA/Reso && xcodebuild test -project Reso.xcodeproj -scheme Reso -configuration Debug -destination 'platform=macOS' CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO 2>&1 | tail -5
```

Expected: no failures.
