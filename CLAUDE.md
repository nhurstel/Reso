# Reso — macOS Network Configuration Manager

## Project

Native macOS app (SwiftUI) to manage network settings: IP/DNS/proxy profiles, real-time monitoring, diagnostics, Wake-on-LAN, LAN scanner, widgets.

**No Developer ID, no App Store.** The app is signed ad hoc (`CODE_SIGN_IDENTITY: "-"`). No App Groups: the widget shares data through `UserDefaults(suiteName: "com.reso.shared")`.

## Stack

- **Language:** Swift 5.9, SwiftUI
- **Target:** macOS 13.0+ (widget macOS 14.0+)
- **Build:** XcodeGen (`project.yml` → `Reso.xcodeproj`)
- **Architecture:** MVVM + ServiceContainer (dependency injection)
- **UI:** style guide of Nathan HURSTEL v4.7 (`../charte/CHARTE.md`, in French), strokes and states (DashboardTheme, no external library)
- **Languages:** English (source) and French (`.xcstrings` catalogs)
- **Encryption:** AES-256-GCM with CryptoKit + Keychain for stored data
- **External dependency:** Sparkle only (updates)

## Commands

```bash
# Regenerate the Xcode project after adding or removing files
xcodegen generate

# Build
xcodebuild build -project Reso.xcodeproj -scheme Reso -configuration Debug -destination 'platform=macOS' CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO

# Tests
xcodebuild test -project Reso.xcodeproj -scheme Reso -configuration Debug -destination 'platform=macOS' CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO

# Texts without a French translation, or no longer used
./scripts/check-translations.sh
```

## Architecture

```
Reso/
├── App/                    # Entry point (ResoApp.swift), AppEnvironment (test detection), AppRelauncher (language change)
├── Models/                 # Data models
│   ├── NetworkProfile.swift      # Network profile (IPv4, IPv6, DNS, proxy, auto switch)
│   ├── NetworkInterface.swift    # Active network interface
│   ├── ActiveProfiles.swift      # Deduces the active profile of each interface
│   ├── AppSettings.swift         # Saved settings, AppLanguage
│   ├── AppError.swift            # Errors shown: cause, then action
│   ├── AddressSettings.swift     # Address, mask and gateway edited in Interfaces
│   ├── NetworkConfigSnapshot.swift # History entry
│   ├── MonitoringSample.swift    # Measure (formats), monitoring sample, MonitoringStats
│   ├── TracerouteHop.swift       # Parsed traceroute hop
│   ├── WoLDevice.swift           # Wake-on-LAN device
│   ├── LANHost.swift             # Scanned network host
│   └── ProfileColor.swift        # Enum of 11 colors
├── Resources/              # Localizable.xcstrings (also in the widget), InfoPlist.xcstrings, license of Sparkle
├── Services/               # Business logic
│   ├── ServiceContainer.swift    # DI container (owns all the services)
│   ├── NetworkService.swift      # Interface detection (getifaddrs, SCDynamicStore)
│   ├── NetworkState.swift        # Gateway, DNS, link and addressing mode per service (pure parsing)
│   ├── NetworkApplier.swift      # Applies profiles, one operation at a time
│   ├── NetworkCommandPlanner.swift # Profile → networksetup commands, and rollback commands
│   ├── NetworkSetupExecutor.swift # Runs a batch: direct attempt; if macOS refuses, system service or a single administrator prompt
│   ├── ServiceConfiguration.swift # Saved settings of a service, read before a change
│   ├── Validation.swift          # IPValidator, ProfileValidator (form, import, apply)
│   ├── ProcessRunner.swift       # Only place that launches processes (timeout, cancellation)
│   ├── PrivilegedShell.swift     # Administrator script and escaping
│   ├── PrivilegedCommand.swift   # Command, and list accepted by the service (also compiled in ResoService)
│   ├── PrivilegedServiceHandler.swift # XPC contract and service side (also compiled in ResoService)
│   ├── PrivilegedService.swift   # App side: identity, connection, installation of the service
│   ├── EncryptedStore.swift      # Common encrypted storage (backup, read errors)
│   ├── ProfileStore.swift        # Profiles, and order of the groups (groups.resodb, including empty ones)
│   ├── HistoryStore.swift        # History of applied profiles
│   ├── MonitoringService.swift   # Real-time monitoring (1 Hz sampling)
│   ├── ThroughputMeter.swift     # 32-bit counters → throughput and volume
│   ├── WidgetPublisher.swift     # Only writer of the widget data
│   ├── DiagnosticService.swift   # Ping, DNS lookup, public IP, traceroute
│   ├── AutoSwitchService.swift   # Automatic switch by SSID
│   ├── WiFiState.swift           # Wi-Fi state and change detection
│   ├── LocationPermissionService.swift # Permission required to read the SSID (macOS 14+)
│   ├── UpdaterService.swift      # Updates (Sparkle)
│   ├── WoLService.swift          # Sends UDP magic packets
│   ├── WoLStore.swift            # Stored WoL devices
│   ├── LANScannerService.swift   # ARP scan of the local network
│   ├── SpeedTestService.swift    # Speed measurement (speed.cloudflare.com)
│   ├── PortScannerService.swift  # Scan of common TCP ports
│   ├── ProfileImportExport.swift # .resoprofile files: checked reading, export
│   ├── BugReporter.swift         # "Bug report" file
│   ├── ResoLogger.swift          # System log
│   ├── DebugConsoleService.swift # Console messages
│   ├── EncryptionService.swift   # AES-256-GCM
│   ├── KeychainService.swift     # Key storage
│   └── LegacySudoersRule.swift   # Removal of the sudoers rule of earlier versions
├── ViewModels/             # UI coordinators
│   ├── MainViewModel.swift       # Sidebar navigation + SidebarItem enum
│   ├── ProfileViewModel.swift    # Profile CRUD
│   ├── ProfileFormViewModel.swift # Create/edit form
│   ├── DiagnosticViewModel.swift # State of the diagnostic tools
│   ├── SpeedTestViewModel.swift  # Speed measurement
│   ├── LANScannerViewModel.swift # LAN scanner
│   ├── PasswordViewModel.swift   # "Password" setting: state and installation of the service
│   └── LegacyRuleViewModel.swift # Banner of the old sudoers rule
├── Views/                  # SwiftUI views
│   ├── Main/                     # Main layout (sidebar + detail), storage banner
│   ├── Profiles/                 # List, detail, form, comparison, groups
│   ├── Interfaces/               # Network interfaces
│   ├── History/                  # History (table by day)
│   ├── Diagnostics/              # Ping, traceroute, DNS, public IP, speed
│   ├── Monitoring/               # Real-time monitoring
│   ├── Scanner/                  # LAN scanner
│   ├── Console/                  # Debug console
│   ├── MenuBar/                  # MenuBarExtra
│   ├── Settings/                 # Settings, About window
│   └── Onboarding/               # Welcome screen
└── Theme/                  # Design system
    ├── DashboardTheme.swift      # Colors, strokes, fonts, spacing (also compiled in the widget)
    ├── StatusSymbol.swift        # States ■ ▲ ? ● ○ (also compiled in the widget)
    └── DashboardComponents.swift # Components: buttons, fields, tables, banners, tabs

ResoWidget/                 # WidgetKit extension (macOS 14+)
├── ResoWidget.swift              # Entry point of the extension
├── NetworkStatusWidget.swift     # TimelineProvider + configuration
├── WidgetComponents.swift        # Header, connection, throughput, curve
├── SmallWidgetView.swift         # Small widget (IP + status)
├── MediumWidgetView.swift        # Medium widget (+ throughput sparkline)
└── LargeWidgetView.swift         # Large widget (+ favorite profiles)

ResoService/                # Optional root service (LaunchDaemon + XPC), embedded in Contents/MacOS
└── main.swift

Shared/                     # Code shared app ↔ widget
└── WidgetData.swift              # Widget data model

ResoTests/                  # Unit tests (no access to the Keychain, real profiles or network settings)
```

## Conventions

- **Language:** English everywhere: interface, code, comments, tests, scripts, documents, commits, pull requests, issues. French only in the `.xcstrings` catalogs
- **Translation:** every text shown has a French translation. `Text`, `Button`, `.help` with a literal: automatic. Elsewhere: `String(localized: "…")`, never a bare interpolated string. Logs, console and bug report: English only
- **Stored values:** never translate or rename the raw values of `IPMode` and `IPv6Mode` (`"Manuel"`, `"Automatique"`, `"Désactivé"`), `:favoris`, `:sans-groupe`: they are in existing files. The interface shows `.label`
- **Style:** MARK sections, no `!` force unwrap, no `fatalError` in production
- **Theme:** style guide 4.7. Background `#fafbfb`, ink `#111316`, no gradient, shadow, decorative icon or emoji. Strokes (`DashboardTheme.Stroke`): 1 normal, 2 focus and main action, 3 table header, active tab and error, 4 typing, 5 selection. Corners: 6 button, 12 card
- **Color:** red, amber and green reserved for states, always with a symbol and a text (`StatusLabel`). An IP address is in ink. The color of a profile only colors its icon. What is inactive by choice is shown as text, without a symbol
- **Texts:** impersonal, 20 words at most. Button: verb and object. Title: noun. Setting and checkbox: verb ("Show inactive interfaces"), then the consequence if the name is not enough, without "Default: …". Prefer the common word. Counter: "Interfaces: 3 of 12". Error: cause, then action. Success: fact and time. "Select", not "click". Curly apostrophes and quotes
- **English:** American spelling. Title case for buttons and menus, sentence case elsewhere. No space before `:` `;` `?` `!` `%`
- **French:** infinitive for buttons and settings (« Afficher interfaces inactives »), never a participle. No-break space before `:` and `%`, narrow no-break space before `;` `?` `!`
- **Values:** format with `Measure` (language of the app + region of the Mac, powers of 1,000, dates, `Measure.absent` for a missing value, never zero), not `String(format:)`
- **Components:** always `DashboardTheme.*` for colors and metrics, and the components of `DashboardComponents.swift` (`PageHeader`, `TableHeader`, `RowStyle`, `StatusLabel`, `NoticeBar`, `EmptyState`, styles `.framed`, `.prominent`, `.textLink`). A single `.prominent` button per screen
- **Action in progress:** `ActionButton(title, isBusy:)`, which shows tick marks and ignores presses. No `ProgressView`
- **Contrast:** 7:1 for a text, checked by `ContrastTests` in light, dark and increased contrast
- **Accessibility:** a clickable element is a `Button`, not an `onTapGesture`. No animation for values and states
- **Security:** escape shell arguments with POSIX single quotes, never direct interpolation

## Points to watch

- Documents: `README.md` (presentation, installation), `docs/guide.md` (use), `docs/how-it-works.md` (rights, connections, data, limits: update it with any new command, connection, file or permission), `docs/development.md` (design, translations, release). Each piece of information in a single place
- Any change users can see is added to the "Unreleased" section of `CHANGELOG.md`
- Icon: three circles in lines, drawn by `scripts/make-icon.swift` (app, menu bar, website). Do not replace it with the logo of the author. Background `#fafbfb`. With `#ffffff`, `actool` switches to grayscale and macOS 26 adds a gray frame
- Images of the README and the website: `./scripts/make-images.sh`, with the sample data of `ScreenshotTests`. Never a manual screenshot, which would show the real network. If the sample profiles change, check the pointer positions in `testDemo`
- `docs/charte.css` is a copy of the style guide: do not edit it, replace it. Exceptions: table in `docs/development.md`
- After adding or removing Swift files, always run `xcodegen generate`
- The widget cannot use App Groups (no provisioning) → `UserDefaults(suiteName:)`, read thanks to the `shared-preference.read-only` exception of its sandbox
- Version: `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` in `project.yml`; the second must increase with each release (Sparkle)
- Info.plist and `.entitlements` are generated by XcodeGen: edit `project.yml`, not these files
- Tests: `StorageLocation.ephemeral()`, `NetworkApplier.test()`, `NetworkService.simulated()`; never `UserDefaults.standard`. They run in English (scheme)
- Drag and drop: `onDrag` only allows a copy, propose `.copy` (see `ProfileListDrop.swift`)
- `networksetup` accepts an administrator without a password, unless a macOS option is on (code 14). Never reinstall a sudoers rule: `RealNetworkSetupExecutor` tries, then uses the service or asks for the password
- Service: bound to the exact `cdhash` of the app, which does not cover libraries. `scripts/sign-app.sh` restricts them; never remove this check from `AppIdentity`. Any new `networksetup` command must be added to `isAllowedInService`
- The app is not sandboxed (required for low-level network access)
- The default scheme in `project.yml` is "Reso" (not the widget)
