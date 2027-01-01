<p>
<picture>
  <source media="(prefers-color-scheme: dark)" srcset=".github/images/logo-sur-noir.svg">
  <img src=".github/images/logo.svg" alt="Logo de Reso : trois cercles en lignes" width="96">
</picture>
</p>

# Reso

Gestion des profils réseau sur Mac

**[Télécharger](https://github.com/nhurstel/Reso/releases)** · [Guide](docs/guide.md) · [Versions](CHANGELOG.md) · [Signaler un défaut](https://github.com/nhurstel/Reso/issues/new/choose)

## Présentation

Reso est une application macOS qui enregistre et applique des profils réseau. Un profil contient les adresses IP, les serveurs DNS et les réglages de proxy d’une interface.

<p>
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/reso-sombre.png">
  <img src="docs/images/reso-clair.png" alt="Écran Profils : liste des profils à gauche, réglages du profil sélectionné à droite" width="960">
</picture>
</p>

| Écran | Fonction |
|---|---|
| Interfaces | Adresses, masque, passerelle et DNS de chaque interface du Mac. Adresse modifiable |
| Profils | Création, classement par groupe, application, import et export des profils |
| A/B | Différences entre deux profils |
| Diagnostic | Ping, traceroute, résolution DNS, adresse IP publique et mesure du débit |
| Réseau local | Détection des équipements, analyse des ports et Wake-on-LAN (mise en marche par le réseau) |
| Supervision | Débit, latence, gigue (variation de la latence) et perte de paquets, une mesure par seconde |
| Historique | Profils appliqués, avec date et résultat |

La barre des menus et le widget affichent l’interface active, l’adresse IP et le débit.

État de développement : version bêta, en français uniquement.

## Prérequis

| Élément | Valeur |
|---|---|
| Système | macOS 13 ou version ultérieure |
| Widget | macOS 14 ou version ultérieure |
| Processeur | Intel ou Apple Silicon |
| Droits | Administrateur, pour appliquer un profil |

## Installation

1. Télécharger le fichier `.dmg` depuis la [page des versions](https://github.com/nhurstel/Reso/releases).
2. Ouvrir le fichier `.dmg`.
3. Glisser `Reso.app` dans le dossier Applications.
4. Ouvrir Reso.

Reso est distribué sans Developer ID, le certificat d’éditeur d’Apple. macOS bloque donc la première ouverture. L’autorisation est donnée une seule fois :

| Système | Procédure |
|---|---|
| macOS 13 et 14 | Clic droit sur `Reso.app`, puis « Ouvrir » dans le menu et dans la boîte de dialogue |
| macOS 15 et versions ultérieures | Après le refus : Réglages Système, Confidentialité et sécurité, « Ouvrir quand même » |

La commande suivante donne la même autorisation dans le Terminal :

```bash
xattr -dr com.apple.quarantine /Applications/Reso.app
```

## Documentation

| Document | Contenu |
|---|---|
| [Guide](docs/guide.md) | Tâches, réglages, raccourcis, états et dépannage |
| [Versions](CHANGELOG.md) | Changements de chaque version |
| [Développement](docs/developpement.md) | Architecture, choix de conception, compilation et publication |
| [Contribution](CONTRIBUTING.md) | Proposer une correction ou une fonction |
| [Sécurité](SECURITY.md) | Signaler une faille en privé |

## Limites

- Réseau local : adresses IPv4 uniquement, sous-réseau /22 au maximum, soit 1 022 adresses.
- Analyse des ports : 19 ports TCP courants.
- Supervision : cinq dernières minutes, sans enregistrement.
- Profil par Wi-Fi et widget : fonctionnement uniquement lorsque Reso est ouvert.
- Profils DHCP d’une même interface : le profil actif est déduit de l’historique. Sans entrée dans l’historique, il n’est pas identifiable.

## Sécurité et licence

| Donnée | Traitement |
|---|---|
| Profils, groupes, historique, équipements Wake-on-LAN | Fichiers chiffrés (AES-256-GCM) dans `~/Library/Application Support/Reso/`. Clé enregistrée dans le trousseau |
| Fichier d’export `.resoprofile` | JSON non chiffré, adresses et serveurs compris |

| Service externe | Utilisation |
|---|---|
| `nhurstel.github.io` | Recherche automatique de mises à jour |
| `github.com` | Téléchargement d’une mise à jour, après accord |
| `api.ipify.org` | Adresse IP publique, à la demande |
| `speed.cloudflare.com` | Mesure du débit, à la demande |

Chaque service externe reçoit l’adresse IP publique du Mac. Reso ne transmet aucune statistique d’utilisation. Pendant la supervision, Reso interroge les serveurs DNS sur le nom `apple.com` pour mesurer leur temps de réponse.

Reso est un logiciel libre, sous [licence MIT](LICENSE). Il contient Sparkle, également sous [licence MIT](Reso/Resources/Licence-Sparkle.txt). La signature de l’auteur n’est pas couverte par la licence.

<p>
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/signature-petite-sur-noir.svg">
  <img src="docs/images/signature-petite.svg" alt="Nathan HURSTEL" height="48">
</picture>
</p>
