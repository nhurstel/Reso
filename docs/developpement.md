# Développement de Reso

Architecture, choix de conception, compilation et publication. L’utilisation est décrite dans le [guide](guide.md), la façon de contribuer dans [CONTRIBUTING.md](../CONTRIBUTING.md).

Version Beta 1.6.1, documentation du 1er janvier 2027

## Architecture

| Dossier | Contenu |
|---|---|
| `Reso/App/` | Point d’entrée et menus |
| `Reso/Models/` | Modèles de données |
| `Reso/Services/` | Réseau, chiffrement, diagnostic, stockage |
| `Reso/ViewModels/` | Coordination entre les vues et les services |
| `Reso/Views/` | Vues SwiftUI |
| `Reso/Theme/` | Couleurs, traits, polices, composants et symboles d’état |
| `ResoWidget/` | Extension WidgetKit |
| `ResoService/` | Service système facultatif |
| `Shared/` | Données échangées entre l’application et le widget |
| `ResoTests/` | Tests unitaires |

| Élément | Choix |
|---|---|
| Langage | Swift 5.9, SwiftUI |
| Structure | MVVM, avec un conteneur de services (`ServiceContainer`) |
| Projet Xcode | Généré par XcodeGen à partir de `project.yml` |
| Dépendance externe | Sparkle, pour les mises à jour |

## Choix de conception

### Interface

L’interface et les textes appliquent la charte graphique et rédactionnelle de Nathan HURSTEL, version 4.7. Le site utilise `docs/charte.css`, copie non modifiée du fichier de la charte.

| Sujet | Choix |
|---|---|
| Fond et encre | `#fafbfb` et `#111316`, inversés en mode sombre. Blanc et noir purs avec le réglage de contraste élevé |
| Trait | 1 pt : état normal. 2 pt : focus clavier, action principale. 3 pt : en-tête de tableau, onglet actif, erreur. 4 pt : saisie. 5 pt : sélection |
| Coins | 6 pt : bouton, message, ligne. 12 pt : carte |
| Police | Helvetica Neue, 13 pt. Menlo, 13 pt, pour les adresses et les commandes. 12 pt au minimum |
| Couleur | Rouge, ambre et vert réservés aux états, avec un symbole et un texte |
| Action en cours | Cinq graduations dans le bouton, largeur conservée, appuis ignorés (`ActionButton`) |
| Mesure manquante | Tiret dans un tableau, courbe interrompue dans un graphique |

`ContrastTests` vérifie les contrastes en mode clair, en mode sombre et en contraste élevé. Minimum : 7:1 pour un texte, 4,5:1 sur fond critique, 3:1 pour un cadre.

### Dérogations à la charte

| Dérogation | Motif |
|---|---|
| Confirmations, menus et sélecteurs de valeur natifs de macOS | Fonctionnement attendu sur Mac, au clavier et avec VoiceOver |
| Icône et couleur choisies pour chaque profil | Identification d’un profil dans une liste. Rouge, orange, jaune et vert ne sont pas proposés |
| Ancien profil rouge, orange, jaune ou vert : icône à l’encre | Couleurs réservées aux états. Le choix enregistré est conservé |
| Boutons « Appliquer », « Réveiller » et « Supprimer… » sans complément dans une ligne | Largeur insuffisante. Le complément figure dans l’info-bulle et pour VoiceOver |
| Créer, importer et exporter des profils : icônes sans texte | Place dans la liste. Le nom s’affiche aussitôt au survol (`IconToolbar`) et pour VoiceOver |
| Boutons secondaires en 12 pt | Largeur limitée dans les barres et les lignes |
| Bouton d’arrêt à côté du bouton occupé | Interruption d’une mesure longue |
| « Arrêter la supervision » sans graduations | La supervision est un état durable, pas une action en cours |
| Cadre de bouton à l’encre pleine sur fond critique | À 55 %, le contraste du cadre est inférieur à 3:1 |
| Heure du relevé dans le widget, au lieu de l’âge | macOS redessine le widget par intervalles : l’âge affiché serait faux |
| Démonstration animée dans le README et sur le site | L’application d’un profil se comprend mieux en mouvement. Image fixe si le système réduit les animations |
| Bannière du README en blanc sur fond d’encre | Un seul fichier pour les deux thèmes de GitHub. Les trois cercles y représentent trois réseaux |
| Réglages à l’infinitif, « bug report » et « Annuler » | Formulations courantes, plus rapides à comprendre |

### Icône

L’icône reprend les trois cercles d’origine, en lignes horizontales. Un cercle seul donne un tiers d’encre, deux cercles deux tiers, trois cercles un aplat. Chaque taille a son propre tracé, aligné sur les pixels.

Le script suivant produit l’icône de l’application, celle de la barre des menus, celle du site et la bannière du README :

```bash
swift scripts/make-icon.swift Reso/Assets.xcassets docs/favicon.svg .github/images/banniere.svg
```

Le fond est `#fafbfb`. Avec un blanc neutre (`#ffffff`), `actool` enregistre l’image en niveaux de gris. macOS 26 ne reconnaît alors pas la forme et ajoute un cadre gris.

La fenêtre « À propos de Reso » affiche la signature de l’auteur, `signature-petite`, en 48 pt.

### Signature

L’application est signée sans Developer ID. Conséquences :

- macOS bloque le premier lancement ;
- sans certificat, macOS refuse de charger Sparkle si SIP est activé. La permission `disable-library-validation` l’autorise, et `scripts/sign-app.sh` limite ce chargement à la copie exacte de Sparkle. Cette limite n’existe ni sur Intel ni sur macOS 13 : un programme capable de modifier l’app pourrait y faire charger son code ;
- aucun App Group n’est disponible, le widget lit donc `UserDefaults(suiteName: "com.reso.shared")` en lecture seule.

### Droits d’administrateur

macOS laisse un compte administrateur changer les réglages réseau avec `networksetup`, sans mot de passe. Il le refuse, avec le code 14 et avant toute modification, dans deux cas :

- le compte est standard ;
- l’option « Exiger un mot de passe d’administrateur pour accéder aux réglages affectant l’ensemble du système » est activée.

Reso essaie donc directement. Après un refus, tout le lot est relancé par le service système s’il est installé, sinon avec une seule demande de mot de passe. En cas d’échec, les réglages précédents sont rétablis. Vider le cache DNS exige toujours root, car il faut relancer `mDNSResponder`.

Reso n’installe plus de règle sudoers : une telle règle vaut pour toutes les apps du compte et contourne l’option ci-dessus. Celle des versions précédentes est signalée jusqu’à sa suppression (`LegacySudoersRule`).

### Service système facultatif

`ResoService` est un LaunchDaemon, installé seulement à la demande de l’utilisateur. Il refuse tout ce qui ne remplit pas ces trois conditions :

| Condition | Vérifiée par |
|---|---|
| L’app a exactement l’empreinte enregistrée à l’installation (`cdhash`) | macOS, avec `setConnectionCodeSigningRequirement` |
| Le compte est celui qui a donné l’autorisation | `PrivilegedServiceHandler` |
| La commande fait partie de la liste | `PrivilegedCommand.isAllowedInService` |

Une nouvelle commande `networksetup` doit être ajoutée à cette liste.

Sans certificat, aucune identité ne survit à une mise à jour : l’autorisation est à renouveler à chaque version.

L’empreinte ne couvre pas les bibliothèques. Sans précaution, une copie de Reso avec un Sparkle remplacé serait acceptée. `scripts/sign-app.sh` limite donc les bibliothèques à la copie exacte de Sparkle (`codesign --library-constraint`). Sans cette limite, `AppIdentity` refuse de proposer le service : c’est le cas des versions Debug, des Mac Intel et de macOS 13. Sur Intel, la limite empêcherait l’app de démarrer sous Rosetta.

À l’installation, root copie l’app dans un dossier où lui seul peut entrer, vérifie cette copie, puis y prend le service. Vérifier l’app à son emplacement ne suffit pas : un programme pourrait la modifier entre la vérification et la copie.

Limite connue : macOS ne vérifie pas les autres ressources de l’app (images, interfaces de Sparkle) quand elle se connecte. Un programme déjà actif sur le compte pourrait en tirer parti, comme il peut modifier les profils. Il n’obtiendrait que les commandes de la liste, jamais un accès root général.

Pour essayer le service, signer une version Release :

```bash
scripts/sign-app.sh chemin/vers/Reso.app
```

## Compilation

1. Installer XcodeGen :

   ```bash
   brew install xcodegen
   ```

2. Générer le projet, à répéter après l’ajout ou la suppression d’un fichier :

   ```bash
   xcodegen generate
   ```

3. Compiler :

   ```bash
   xcodebuild build -project Reso.xcodeproj -scheme Reso -configuration Debug -destination 'platform=macOS' CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO
   ```

## Tests

```bash
xcodebuild test -project Reso.xcodeproj -scheme Reso -configuration Debug -destination 'platform=macOS' CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO
```

Les tests n’utilisent ni le trousseau, ni les profils enregistrés, ni la configuration réseau du Mac.

### Images du README et du site

Le script suivant refait toutes les images, avec des données d’exemple et le numéro de version actuel. Durée : une à deux minutes. Prérequis : `brew install ffmpeg`.

```bash
./scripts/make-images.sh
```

| Source | Images |
|---|---|
| `scripts/make-icon.swift` | Icônes et bannière |
| `ResoTests/ScreenshotTests.swift` | Écrans, image de partage et étapes de la démonstration, en clair et en sombre |
| `ffmpeg` | Assemblage de la démonstration animée |

Les écrans sont les vues réelles de l’application, alimentées par `Example`. Aucune adresse du Mac n’y figure.

## Publication

| Prérequis | Commande ou emplacement |
|---|---|
| `create-dmg` | `brew install create-dmg` |
| Outils Sparkle | Archive extraite dans `sparkle-tools/` |

1. Dans `CHANGELOG.md`, donner un numéro et une date à la partie « À venir ». Dans `project.yml`, changer `MARKETING_VERSION` et augmenter `CURRENT_PROJECT_VERSION` : Sparkle propose une mise à jour uniquement si ce second numéro augmente.
2. Générer le projet, puis refaire les captures (voir « Tests ») :

   ```bash
   xcodegen generate
   ```

3. Lancer le script :

   ```bash
   ./scripts/release.sh
   ```

   Le script compile la version Release, la signe (`scripts/sign-app.sh`), crée le fichier `.dmg` dans `build/`, le signe (EdDSA) et génère `docs/appcast.xml`.

4. Créer sur GitHub la version indiquée par le script (`v1.6.1` pour « Beta 1.6.1 »), puis y déposer le fichier `.dmg`. Reprendre le texte de `CHANGELOG.md`. L’adresse inscrite dans `docs/appcast.xml` en dépend.
5. Enregistrer `docs/appcast.xml` dans git, puis envoyer le commit sur `main`. La mise à jour est alors proposée aux utilisateurs.
6. Quelques minutes plus tard, contrôler les adresses lues par Sparkle :

   ```bash
   ./scripts/check-update.sh
   ```

### Hébergement des mises à jour

L’app lit `https://nhurstel.github.io/Reso/appcast.xml`. Cette adresse est inscrite dans chaque copie installée. Trois conditions sont à conserver :

- le dépôt est public ;
- GitHub Pages publie le dossier `docs/` de la branche `main` ;
- le dépôt s’appelle `Reso`, avec une majuscule : GitHub Pages distingue `Reso` et `reso`.
