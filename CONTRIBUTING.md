# Contribution

Reso est développé par une seule personne. Les signalements et les corrections sont les bienvenus.

## Signaler un défaut ou proposer une idée

Ouvrir un [signalement](https://github.com/nhurstel/Reso/issues/new/choose). Une faille de sécurité se signale en privé : voir [SECURITY.md](SECURITY.md).

## Proposer une modification

Pour une nouvelle fonction, ouvrir d’abord un signalement. L’accord sur le principe évite un travail perdu.

1. Dupliquer le dépôt, puis créer une branche à partir de `main`.
2. Préparer le projet : voir [Compilation](docs/developpement.md#compilation).
3. Ajouter un test pour chaque correction, puis lancer [toute la suite](docs/developpement.md#tests).
4. Ajouter la modification à la partie « À venir » de [CHANGELOG.md](CHANGELOG.md), si elle est visible par l’utilisateur.
5. Ouvrir une pull request.

## Conventions

| Sujet | Règle |
|---|---|
| Langue | Textes de l’application, commentaires et messages de commit en français. Noms du code en anglais |
| Message de commit | Verbe à l’infinitif, effet du changement : « Corriger l’import d’un profil sans DNS » |
| Textes de l’application | Impersonnels, 20 mots au maximum. Bouton : verbe à l’infinitif |
| Interface | Composants de `Reso/Theme/`. Couleur réservée aux états, toujours avec un symbole et un texte |
| Commandes système | Arguments échappés, jamais assemblés directement dans une commande |
| Projet Xcode | Modifier `project.yml`, puis lancer `xcodegen generate` |

Une contribution est publiée sous la [licence MIT](LICENSE) du projet.
