# Versions

Changements visibles par l’utilisateur, de la version la plus récente à la plus ancienne. Le format suit [Keep a Changelog](https://keepachangelog.com/fr/1.1.0/).

## À venir

### Modifié

- Reso devient un logiciel libre, sous licence MIT.
- L’application est en français quelle que soit la langue du Mac. La traduction anglaise, incomplète, est retirée.

## Beta 1.6.1, 30 décembre 2026

### Corrigé

- L’application s’ouvre sur un Mac où la protection d’intégrité du système (SIP) est activée, soit le réglage normal de macOS. Les versions 1.5 et 1.6 s’arrêtaient au lancement.

## Beta 1.6, 30 décembre 2026

### Ajouté

- « Ne plus demander le mot de passe » : service système facultatif, limité à cette version de Reso, à un seul compte et aux commandes réseau. Nécessite macOS 14 et une puce Apple.

### Modifié

- Reso demande le mot de passe uniquement quand macOS l’exige.

### Sécurité

- La règle `sudo` des versions précédentes n’est plus utilisée. Elle donnait accès aux réglages réseau à toutes les apps du compte. Un bandeau propose de la supprimer.

## Beta 1.5, 30 décembre 2026

### Ajouté

- Groupes de profils vides.
- Glisser-déposer des profils et des groupes, avec sélection multiple.
- Bouton « + » sur chaque groupe.

## Beta 1.4, 29 décembre 2026

### Modifié

- Profils : créer, importer et exporter par des icônes placées au-dessus de la recherche.
- « A/B » remplace « Comparaison », « Profil par Wi-Fi » remplace « Application automatique ».
- Réglages : textes réécrits, avec l’effet de chaque choix.

## Beta 1.3, 29 décembre 2026

### Ajouté

- Groupes de profils.
- Adresse IP, masque et passerelle modifiables dans l’écran Interfaces.

### Modifié

- Interface redessinée, en clair, en sombre et en contraste élevé.
- En cas d’échec, les réglages réseau précédents sont rétablis.

### Supprimé

- Profil par défaut et interface principale.

### Corrigé

- Un fichier de profils illisible n’est plus écrasé. Une copie est conservée.
- Le passage en DHCP efface les DNS et les proxys du profil précédent.
- Le changement de profil par Wi-Fi, le widget et la recherche de mises à jour fonctionnent.

### Sécurité

- Un profil importé pouvait exécuter une commande en administrateur, par l’adresse de son fichier PAC. Cette faille concerne la Beta 1.2.
- L’import affiche les adresses, les DNS et les proxys avant confirmation.

## Beta 1.2, 28 mars 2026

Première version.
