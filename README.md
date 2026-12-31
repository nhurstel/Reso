# Reso

Gestion des profils réseau sur Mac

Version Beta 1.6.1, documentation du 31 décembre 2026

## Présentation

Reso est une application macOS qui enregistre et applique des profils réseau. Un profil contient les adresses IP, les serveurs DNS et les réglages de proxy d’une interface.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/reso-sombre.png">
  <img src="docs/reso-clair.png" alt="Écran Profils : liste des profils à gauche, réglages du profil sélectionné à droite" width="960">
</picture>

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

État de développement : version bêta.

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

## Tâches

### Enregistrer une interface sous un profil

Résultat : un nouveau profil contient les réglages de l’interface.

1. Dans l’écran Interfaces, sélectionner une interface.
2. Sélectionner « Enregistrer sous profil ».

### Modifier l’adresse d’une interface

Résultat : l’interface utilise la nouvelle adresse, sans passer par un profil.

1. Dans l’écran Interfaces, sélectionner une interface.
2. Sélectionner l’adresse IP, le masque ou la passerelle.
3. Saisir les valeurs, puis sélectionner « Appliquer l’adresse ».

L’interface passe en mode manuel. Les serveurs DNS actuels sont conservés. En cas d’échec, Reso rétablit les réglages précédents.

### Classer les profils par groupe

Résultat : les profils du groupe sont réunis dans la liste et dans la barre des menus.

1. Dans l’écran Profils, sélectionner l’icône « Créer un groupe ».
2. Saisir un nom et, si besoin, cocher des profils. Un groupe peut rester vide.
3. Sélectionner « Créer le groupe ».

| Action | Méthode |
|---|---|
| Ajouter un profil au groupe | « + » à côté du nom du groupe, ou glisser le profil sur le groupe |
| Changer l’ordre des profils | Glisser un profil entre deux autres |
| Changer l’ordre des groupes | Glisser le nom du groupe |
| Déplacer plusieurs profils | Les sélectionner avec ⌘, puis glisser l’un d’eux |
| Retirer un profil du groupe | Le glisser sur « Sans groupe » |

Déposer un profil sur « Favoris » l’ajoute aux favoris. Le déposer sur « Sans groupe » l’en retire.

Le menu « … » du groupe permet de le modifier ou de le supprimer. La suppression d’un groupe conserve ses profils.

### Appliquer le profil

Résultat : le profil porte l’état « Actif ». L’application est inscrite dans l’historique.

L’application remplace les réglages IP, DNS et proxy de l’interface. La connexion peut être interrompue quelques secondes.

1. Dans l’écran Profils, sélectionner un profil.
2. Sélectionner « Appliquer le profil ».
3. Si macOS le demande, saisir le mot de passe administrateur.

En cas d’échec, Reso rétablit les réglages précédents et affiche la cause.

### Appliquer un profil selon le réseau Wi-Fi

Résultat : le profil est appliqué à chaque connexion au réseau Wi-Fi indiqué.

Depuis macOS 14, la lecture du nom de réseau (SSID) nécessite l’autorisation de localisation. Reso n’utilise pas la position.

1. Dans l’écran Profils, sélectionner un profil, puis « Modifier le profil… ».
2. Dans la partie « Profil par Wi-Fi », cocher « Appliquer ce profil quand le Mac rejoint un Wi-Fi ».
3. Saisir les noms des Wi-Fi, séparés par des virgules.
4. Sélectionner « Enregistrer le profil ».

### Importer des profils

Résultat : les profils du fichier `.resoprofile` sont ajoutés à la liste. Leur changement de profil par Wi-Fi est désactivé.

Un profil détermine le chemin du trafic réseau. N’importer que des adresses connues.

1. Dans l’écran Profils, sélectionner l’icône « Importer », puis le fichier.
2. Vérifier les adresses affichées.
3. Sélectionner « Importer les profils ».

### Ne plus saisir le mot de passe

Résultat : Reso change les réglages réseau et vide le cache DNS sans mot de passe.

Selon le Mac, cette autorisation n’est pas nécessaire :

| Situation | Sans autorisation | Avec autorisation |
|---|---|---|
| Compte administrateur | Demandé pour le cache DNS | Non demandé |
| Compte administrateur, réglages protégés par macOS | Demandé à chaque changement | Non demandé |
| Compte standard | Demandé à chaque changement | Non demandé |

1. Ouvrir les réglages de Reso, puis « Mot de passe ».
2. Sélectionner « Ne plus demander le mot de passe ».
3. Saisir le mot de passe d’un administrateur.

L’autorisation installe un petit service système. Il n’obéit qu’à cette version exacte de Reso, sur ce compte, et n’accepte que les commandes réseau de Reso. Après une mise à jour, un bandeau propose de la renouveler.

Un programme malveillant déjà actif sur le compte pourrait modifier les profils de Reso, donc les réglages appliqués.

Prérequis : macOS 14 et une puce Apple. Sur les autres Mac, macOS demande le mot de passe.

### Supprimer l’autorisation

Résultat : macOS demande de nouveau le mot de passe.

Dans les réglages de Reso, « Mot de passe », sélectionner « Supprimer l’autorisation ». À faire avant de supprimer Reso. Sans Reso, ces commandes ont le même effet :

```bash
sudo launchctl bootout system/com.reso.service
sudo rm /Library/LaunchDaemons/com.reso.service.plist /Library/PrivilegedHelperTools/com.reso.service
```

Jusqu’à la Beta 1.5, Reso installait une autre autorisation, valable pour toutes les apps du compte. Elle n’est plus utilisée. Un bandeau propose de la supprimer. Sans Reso :

```bash
sudo rm /etc/sudoers.d/reso
```

### Protéger les réglages réseau du Mac

Résultat : aucune app ne change les réglages réseau sans mot de passe.

Par défaut, macOS laisse toute app ouverte avec un compte administrateur changer les adresses, les DNS et les proxys.

1. Ouvrir Réglages Système, puis « Confidentialité et sécurité ».
2. Sélectionner « Avancé… ».
3. Activer « Exiger un mot de passe d’administrateur pour accéder aux réglages affectant l’ensemble du système ».

L’autorisation de Reso reste valable.

### Envoyer un bug report

Résultat : un fichier `.log` contient les informations système et les derniers messages du journal.

1. Dans le menu Aide, sélectionner « Bug report ».
2. Vérifier le contenu du fichier. Il peut contenir des adresses IP et des noms de réseau.
3. [Créer un signalement sur GitHub](https://github.com/nhurstel/Reso/issues/new), puis joindre le fichier.

## Référence

### Réglages

| Paramètre | Par défaut | Effet |
|---|---|---|
| Lancer Reso à l’ouverture de session | Désactivé | Reso démarre après la connexion au compte macOS |
| Afficher Reso dans la barre des menus | Activé | Adresses IP et profils accessibles sans ouvrir la fenêtre |
| Thème | Automatique | Clair, sombre ou réglage du système |
| Nombre maximal d’entrées | 20 | Taille de l’historique, de 5 à 200. Les entrées les plus anciennes sont supprimées |
| Afficher la console | Désactivé | Journal des commandes exécutées, en bas de la fenêtre |
| Changer de profil selon le Wi-Fi | Activé | Reso applique le profil associé dès que le Mac rejoint ce Wi-Fi |
| Afficher une notification à chaque changement | Activé | Notification macOS avec le nom du profil |

### Raccourcis clavier

| Action | Raccourci |
|---|---|
| Afficher un écran | ⌘1 à ⌘7 |
| Créer un profil | ⌘N |
| Créer un groupe | ⇧⌘N |
| Enregistrer sous profil | ⇧⌘S |
| Importer des profils | ⇧⌘I |
| Exporter les profils | ⇧⌘E |
| Actualiser les interfaces | ⌘R |
| Bug report | ⇧⌘B |

### États

| Symbole | État | Signification |
|---|---|---|
| ■ | Critique | Action nécessaire |
| × | Connexion perdue | Trois mesures consécutives sans réception. Les valeurs affichées ne sont plus actualisées |
| ▲ | Alerte | Vérification nécessaire |
| ◇ | Périmé | Dernière valeur connue, trop ancienne |
| ○ | Aucune donnée | Aucune valeur reçue |
| ● | OK | État normal |

## Limites

- Réseau local : adresses IPv4 uniquement, sous-réseau /22 au maximum, soit 1 022 adresses.
- Analyse des ports : 19 ports TCP courants.
- Supervision : cinq dernières minutes, sans enregistrement.
- Profil par Wi-Fi et widget : fonctionnement uniquement lorsque Reso est ouvert.
- Profils DHCP d’une même interface : le profil actif est déduit de l’historique. Sans entrée dans l’historique, il n’est pas identifiable.
- Langue : français uniquement.

## Dépannage

| Symptôme | Cause | Solution |
|---|---|---|
| macOS refuse d’ouvrir Reso | Application sans Developer ID | Suivre la procédure d’installation |
| macOS demande le mot de passe à chaque changement | Compte standard, ou option de macOS activée | Voir « Ne plus saisir le mot de passe » |
| Le profil ne change pas avec le Wi-Fi | Autorisation de localisation absente | Réglages Système, Confidentialité et sécurité, Service de localisation |
| Un équipement n’est pas détecté | Équipement hors du sous-réseau, ou sans réponse au ping et à ARP | Vérifier l’adresse et le masque, puis relancer l’analyse |
| Le widget affiche « Périmé » | Reso est fermé depuis plus de 45 min | Ouvrir Reso |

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

L’architecture, la compilation et la publication sont décrites dans [DEVELOPPEMENT.md](DEVELOPPEMENT.md).

Une faille se signale en privé : voir [SECURITY.md](SECURITY.md).

Reso est un logiciel libre, sous [licence MIT](LICENSE). Il contient Sparkle, également sous [licence MIT](Reso/Resources/Licence-Sparkle.txt).

© Nathan HURSTEL. La signature de l’auteur n’est pas couverte par la licence.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/signature-petite-sur-noir.svg">
  <img src="docs/signature-petite.svg" alt="Nathan HURSTEL" height="48">
</picture>
