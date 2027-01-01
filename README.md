<h1>
  <img src=".github/images/banniere.svg" alt="Reso. Un Mac, plusieurs réseaux" width="100%">
</h1>

[![Version](https://img.shields.io/github/v/release/nhurstel/Reso?include_prereleases&label=version&color=111316)](https://github.com/nhurstel/Reso/releases)
[![Tests](https://github.com/nhurstel/Reso/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/nhurstel/Reso/actions/workflows/ci.yml)

Application Mac gratuite et libre. Elle enregistre les réglages réseau dans des profils, puis les applique.

**[Télécharger](https://github.com/nhurstel/Reso/releases)** · [Guide](docs/guide.md) · [Versions](CHANGELOG.md) · [Signaler un défaut](https://github.com/nhurstel/Reso/issues/new/choose)

<p>
<picture>
  <source media="(prefers-reduced-motion: reduce) and (prefers-color-scheme: dark)" srcset="docs/images/reso-sombre.png">
  <source media="(prefers-reduced-motion: reduce)" srcset="docs/images/reso-clair.png">
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/demo-sombre.gif">
  <img src="docs/images/demo-clair.gif" alt="Démonstration : un profil est sélectionné, puis appliqué. Il devient actif." width="100%">
</picture>
</p>

## Fonctions

- **Profils** : adresse IP, DNS et proxy, appliqués à la demande ou selon le Wi-Fi
- **Supervision** : débit, latence et perte de paquets en direct
- **Diagnostic** : ping, traceroute, DNS, adresse publique et débit
- **Réseau local** : équipements présents, ports ouverts et Wake-on-LAN
- **Barre des menus et widget** : adresses, profils et débit

<p>
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/supervision-sombre.png">
  <img src="docs/images/supervision-clair.png" alt="Écran Supervision : mesures et courbe du débit" width="49%">
</picture>
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/diagnostic-sombre.png">
  <img src="docs/images/diagnostic-clair.png" alt="Écran Diagnostic : traceroute, avec la latence de chaque saut" width="49%">
</picture>
</p>

## Installation

macOS 13 ou version ultérieure, Intel ou Apple Silicon. Version bêta, en français.

1. [Télécharger le fichier `.dmg`](https://github.com/nhurstel/Reso/releases), puis glisser `Reso.app` dans Applications.
2. Ouvrir Reso. macOS bloque la première ouverture, car l’application n’a pas de certificat Apple.
3. Dans Réglages Système, Confidentialité et sécurité, sélectionner « Ouvrir quand même ».

Sous macOS 13 et 14, l’étape 3 devient : clic droit sur `Reso.app`, puis « Ouvrir ».

## Contribuer

[Contribution](CONTRIBUTING.md) · [Développement](docs/developpement.md) · [Sécurité](SECURITY.md) · [Données et services externes](docs/guide.md#données-et-services-externes)

[Licence MIT](LICENSE), sauf la signature de l’auteur. Reso contient Sparkle, également sous [licence MIT](Reso/Resources/Licence-Sparkle.txt).

<p>
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/signature-petite-sur-noir.svg">
  <img src="docs/images/signature-petite.svg" alt="Nathan HURSTEL" height="48">
</picture>
</p>
