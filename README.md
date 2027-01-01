<h1>
  <img src=".github/images/banniere.svg" alt="Reso. Un Mac, plusieurs réseaux : Maison 192.168.1.42, Console 10.0.0.20, Lumière 2.0.0.10" width="100%">
</h1>

**[Télécharger](https://github.com/nhurstel/Reso/releases)** · [Guide](docs/guide.md) · [Versions](CHANGELOG.md) · [Signaler un défaut](https://github.com/nhurstel/Reso/issues/new/choose)

Une console son demande l’adresse 10.0.0.20, un réseau Art-Net 2.0.0.10, le Wi-Fi de la maison aucun réglage. Reso enregistre chaque configuration dans un profil, puis l’applique à la demande ou selon le Wi-Fi.

<p>
<picture>
  <source media="(prefers-reduced-motion: reduce) and (prefers-color-scheme: dark)" srcset="docs/images/reso-sombre.png">
  <source media="(prefers-reduced-motion: reduce)" srcset="docs/images/reso-clair.png">
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/demo-sombre.gif">
  <img src="docs/images/demo-clair.gif" alt="Démonstration : le profil Console façade est sélectionné, puis appliqué. Il devient actif. Le profil Lumière Art-Net est ensuite appliqué à son tour." width="100%">
</picture>
</p>

Reso est une application pour Mac en version bêta, gratuite et libre, en français. Un profil contient les adresses IP, les serveurs DNS et les réglages de proxy d’une interface. Les images présentent des données d’exemple.

## Fonctions

### Supervision en direct

Débit, latence, gigue (variation de la latence) et perte de paquets, une mesure par seconde. Un seuil signale une latence trop élevée.

<p>
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/supervision-sombre.png">
  <img src="docs/images/supervision-clair.png" alt="Écran Supervision : tableau des mesures avec leur état, puis courbe du débit sur une minute" width="100%">
</picture>
</p>

### Équipements du réseau local

Une analyse affiche les équipements présents, avec leur nom, leur adresse et leurs services. Reso peut ensuite chercher leurs ports ouverts ou les mettre en marche à distance (Wake-on-LAN).

<p>
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/reseau-local-sombre.png">
  <img src="docs/images/reseau-local-clair.png" alt="Écran Réseau local : six équipements détectés, avec adresse IP, nom, adresse MAC, latence et services" width="100%">
</picture>
</p>

### Diagnostic d’une connexion

Ping, traceroute, résolution DNS, adresse IP publique et mesure du débit, sans Terminal. Le traceroute indique la latence de chaque routeur traversé.

<p>
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/diagnostic-sombre.png">
  <img src="docs/images/diagnostic-clair.png" alt="Écran Diagnostic, traceroute : six sauts vers example.com, avec la latence de chacun" width="100%">
</picture>
</p>

### Profils dans la barre des menus

Les adresses et les profils restent accessibles sans ouvrir la fenêtre. Un widget affiche aussi l’interface active, l’adresse IP et le débit.

<p>
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/barre-menus-sombre.png">
  <img src="docs/images/barre-menus-clair.png" alt="Panneau de la barre des menus : adresses des interfaces, trois profils à appliquer et actions courantes" width="100%">
</picture>
</p>

### Autres fonctions

| Écran | Fonction |
|---|---|
| Interfaces | Adresses, masque, passerelle et DNS de chaque interface du Mac. Adresse modifiable |
| Profils | Classement par groupe, import et export |
| A/B | Différences entre deux profils |
| Historique | Profils appliqués, avec date et résultat |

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
