# Reso

Gestion des profils réseau sur Mac.

Reso est une application macOS native de gestion des profils réseau : adresses IP, DNS et proxy. Elle comprend aussi la supervision, le diagnostic, l’analyse du réseau local, le Wake-on-LAN et un widget.

---

## Fonctions

| Fonction | Description |
|---|---|
| **Profils réseau** | Création, application et changement de configurations IP, DNS et proxy |
| **AutoSwitch** | Changement automatique de profil selon le réseau Wi-Fi connecté (SSID) |
| **Supervision** | Débits entrant et sortant, latence, gigue (variation de la latence) et fiabilité, en temps réel |
| **Diagnostic** | Ping, résolution DNS, adresse IP publique, traceroute |
| **Débit** | Mesure de la latence et du débit avec Cloudflare (speed.cloudflare.com) |
| **Réseau local** | Détection des équipements par ping, ARP, DNS inverse et Bonjour |
| **Analyse des ports** | Analyse des ports courants d’un hôte du réseau local |
| **Wake-on-LAN** | Réveil d’équipements par paquet UDP |
| **Widget** | Interface active, adresse IP et débits dans le Centre de notifications (macOS 14 ou version ultérieure) |
| **Historique** | Journal daté des applications de profil |

---

## Prérequis

- macOS **13.0 Ventura** ou version ultérieure (widget : macOS 14 Sonoma)
- Mac Intel ou Apple Silicon

---

## Installation

1. Télécharger le fichier `.dmg` depuis la [page Releases](https://github.com/nhurstel/Reso/releases).
2. Ouvrir le fichier `.dmg`, puis glisser **Reso.app** dans le dossier Applications.

### Premier lancement (Gatekeeper)

Reso est distribué sans Developer ID Apple (signature ad hoc). macOS bloque le premier lancement avec le message « Reso ne peut pas être ouvert ».

1. **Ne pas** double-cliquer sur l’application au premier lancement.
2. Faire un clic droit (ou Contrôle + clic) sur `Reso.app`.
3. Sélectionner « Ouvrir » dans le menu contextuel.
4. Cliquer sur « Ouvrir » dans la boîte de dialogue.

Depuis macOS 15 Sequoia, le clic droit ne suffit plus. Après le premier refus, ouvrir **Réglages Système → Confidentialité et sécurité**, puis cliquer sur **Ouvrir quand même**.

Cette procédure n’est nécessaire qu’**une seule fois**.

Autre méthode, dans le Terminal :

```bash
xattr -dr com.apple.quarantine /Applications/Reso.app
```

---

## Accès administrateur

Reso utilise `networksetup`, l’outil système de macOS, pour modifier les réglages réseau. Cette commande requiert des droits d’administrateur.

| Mode | Fonctionnement |
|---|---|
| **Standard** | Mot de passe demandé par macOS à chaque application de profil |
| **Accès rapide** (facultatif) | Configuration de `sudo` en une seule fois, puis modification des adresses et des DNS sans mot de passe |

L’accès rapide crée le fichier `/etc/sudoers.d/reso`. Ce fichier autorise l’utilisateur à modifier les adresses et les DNS sans mot de passe, ce qui suffit pour détourner du trafic. L’activation d’un proxy est une option distincte, inactive par défaut : elle permet de détourner le trafic web.

**Tout programme lancé avec ce compte dispose de cette autorisation.** Le mode standard évite ce risque.

Désactivation de l’accès rapide, possible à tout moment : **Réglages → Accès administrateur**.

---

## Autorisation de localisation (AutoSwitch)

Depuis macOS 14, la lecture du nom du réseau Wi-Fi requiert l’autorisation de localisation. Reso la demande uniquement pour AutoSwitch et n’utilise pas la position.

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

**Composants :**
- Swift 5.9, SwiftUI
- MVVM et ServiceContainer (injection de dépendances)
- Chiffrement AES-256-GCM avec CryptoKit et le trousseau macOS
- Dépendance externe unique : Sparkle, pour les mises à jour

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

## Publication d’une version

```bash
# Prérequis
brew install create-dmg
# Extraire Sparkle dans sparkle-tools/ (voir scripts/release.sh)

./scripts/release.sh
```

Avant chaque publication, augmenter `CURRENT_PROJECT_VERSION` dans `project.yml`, puis lancer `xcodegen generate`. Sparkle ne propose une mise à jour que si ce numéro augmente.

Étapes du script : compilation Release, création du fichier `.dmg`, signature EdDSA, génération de `docs/appcast.xml`.

---

## Signalement d’une anomalie

- Dans l’application : menu **Aide → Exporter un rapport d’anomalie…** (fichier `.log`).
- Sur GitHub : [créer une issue](https://github.com/nhurstel/Reso/issues/new).

---

## Licence

© Nathan HURSTEL — tous droits réservés.
