# Reso — Gestionnaire de configurations réseau macOS

**Reso** est une app macOS native qui centralise la gestion de vos configurations réseau : profils IP/DNS/Proxy, monitoring en temps réel, diagnostic, Wake-on-LAN, scanner LAN et widgets.

---

## Fonctionnalités

| Catégorie | Ce que ça fait |
|---|---|
| **Profils réseau** | Créez, appliquez et basculez entre des configurations IP/DNS/Proxy en un clic |
| **AutoSwitch** | Changement automatique de profil selon le réseau Wi-Fi connecté (par SSID) |
| **Monitoring** | Débit entrant/sortant, latence, gigue, fiabilité — courbes en temps réel |
| **Diagnostic** | Ping, DNS lookup, IP externe, traceroute intégrés |
| **Speed Test** | Mesure latence + débit via Cloudflare (speed.cloudflare.com) |
| **Scanner LAN** | Découverte des appareils via Ping, ARP, DNS inverse et Bonjour |
| **Port Scanner** | Scan des ports courants sur n'importe quel hôte du réseau local |
| **Wake-on-LAN** | Réveil d'appareils par magic packet UDP |
| **Widget** | Interface active, IP et débits dans le Centre de notifications (macOS 14+) |
| **Historique** | Journal daté de chaque application de profil |

---

## Prérequis

- macOS **13.0 Ventura** ou supérieur (widget : macOS 14 Sonoma)
- Mac Intel ou Apple Silicon

---

## Installation

1. Téléchargez le fichier `.dmg` depuis la [page Releases](https://github.com/nhurstel/Reso/releases)
2. Ouvrez le DMG et faites glisser **Reso.app** dans votre dossier Applications

### ⚠️ Premier lancement — Gatekeeper

Reso est distribué sans Developer ID Apple (signature ad-hoc). macOS bloquera le premier lancement avec le message *"Reso ne peut pas être ouvert"*.

**Solution :**

```
1. Ne double-cliquez PAS sur l'app au premier lancement
2. Faites un clic droit (ou Control+clic) sur Reso.app
3. Sélectionnez « Ouvrir » dans le menu contextuel
4. Cliquez « Ouvrir » dans la boîte de dialogue
```

Depuis macOS 15 Sequoia, le clic droit ne suffit plus : après le premier refus, ouvrez **Réglages Système → Confidentialité et sécurité** et cliquez **Ouvrir quand même**.

Cette procédure n'est nécessaire qu'**une seule fois**. Les lancements suivants fonctionneront normalement.

Alternativement, via le Terminal :

```bash
xattr -dr com.apple.quarantine /Applications/Reso.app
```

---

## Accès administrateur

Reso utilise `networksetup` (outil système macOS) pour modifier les configurations réseau. Cela requiert des droits administrateur.

**Deux modes :**

- **Mode standard** : macOS demande le mot de passe à chaque application de profil
- **Accès rapide** (facultatif) : Reso configure `sudo` une seule fois — plus de popup

L'accès rapide crée le fichier `/etc/sudoers.d/reso`, qui autorise votre utilisateur à changer les adresses et les DNS sans mot de passe, ce qui suffit pour détourner du trafic. L'activation d'un proxy n'est incluse que si vous le demandez : elle permet de détourner le trafic web. **Tout programme lancé avec votre compte profite de cette autorisation** ; restez en mode standard si cela vous gêne.

Vous pouvez désinstaller l'accès rapide à tout moment dans **Préférences → Privilèges**.

---

## Autorisation de localisation (AutoSwitch)

Depuis macOS 14, une app ne peut lire le nom du réseau Wi-Fi qu'avec l'autorisation de localisation. Reso ne la demande que pour AutoSwitch et n'utilise pas votre position.

---

## Architecture

```
Reso/
├── App/                    # Point d'entrée (ResoApp.swift)
├── Models/                 # Modèles de données
├── Services/               # Logique métier (réseau, chiffrement, diagnostic)
├── ViewModels/             # Coordinateurs UI (MVVM)
├── Views/                  # Vues SwiftUI
└── Theme/                  # Design system (DashboardTheme, composants)

ResoWidget/                 # Extension WidgetKit (macOS 14+)
Shared/                     # Code partagé app ↔ widget
ResoTests/                  # Tests unitaires
```

**Stack :**
- Swift 5.9, SwiftUI
- MVVM + ServiceContainer (injection de dépendances)
- Chiffrement AES-256-GCM via CryptoKit + Keychain
- Zéro dépendance externe (sauf Sparkle pour les mises à jour)

---

## Développement

```bash
# Prérequis : XcodeGen
brew install xcodegen

# Régénérer le projet Xcode après modifications de project.yml
xcodegen generate

# Build
xcodebuild build \
    -project Reso.xcodeproj \
    -scheme Reso \
    -configuration Debug \
    -destination 'platform=macOS' \
    CODE_SIGN_IDENTITY=- \
    CODE_SIGNING_REQUIRED=NO

# Tests
xcodebuild test \
    -project Reso.xcodeproj \
    -scheme Reso \
    -configuration Debug \
    -destination 'platform=macOS' \
    CODE_SIGN_IDENTITY=- \
    CODE_SIGNING_REQUIRED=NO
```

---

## Créer une release

```bash
# Prérequis
brew install create-dmg
# Extraire Sparkle dans sparkle-tools/ (voir scripts/release.sh)

./scripts/release.sh
```

Avant chaque release, augmentez `CURRENT_PROJECT_VERSION` dans `project.yml` puis lancez `xcodegen generate` : Sparkle ne propose une mise à jour que si ce numéro augmente.

Le script : build Release → crée le DMG → signe avec EdDSA → génère `docs/appcast.xml`.

---

## Signaler un bug

Depuis l'app : **menu Aide → Signaler un bug…** (génère un rapport `.log`)

Via GitHub : [Ouvrir une issue](https://github.com/nhurstel/Reso/issues/new)

---

## Licence

© Nathan HURSTEL — tous droits réservés.
