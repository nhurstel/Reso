# Reso — Lessons Learned

| Date | Ce qui a mal tourné | Règle pour l'éviter |
|------|---------------------|---------------------|
| — | — | — |
| 2026-03-22 | SCDynamicStore callback tient un pointeur `passUnretained` vers NetworkService — si l'objet est libéré avant que la RunLoop source soit retirée, le pointeur devient dangling | Toujours invalider (CFRunLoopRemoveSource) dans `deinit` ET s'assurer que la source est retirée avant la libération de l'objet |
| 2026-03-22 | `deinit` de NetworkService retirait la RunLoop source mais ne nilait pas `dynamicStore` ni n'appelait `SCDynamicStoreSetDispatchQueue(store, nil)` — la référence CF restait vivante | Dans `deinit`, toujours (1) retirer la RunLoop source, (2) nil-iser `runLoopSource`, (3) appeler `SCDynamicStoreSetDispatchQueue(store, nil)`, (4) nil-iser `dynamicStore` |
| 2026-03-22 | `DiagnosticService.dnsLookup` appelle `process.waitUntilExit()` à l'intérieur d'une `withCheckedContinuation` sur un thread Swift concurrency — bloque le thread coopératif | Les appels bloquants doivent être wrappés dans `Task.detached` ou `DispatchQueue.global().async` |
| 2026-03-22 | `MonitoringService.monitorTask` est créé sans `[weak self]` — cycle de rétention potentiel si le service est libéré pendant que la tâche tourne | Toujours capturer `[weak self]` dans les Task créées dans des classes ObservableObject |
| 2026-03-22 | `LANScannerService.pingSingle` appelle `process.waitUntilExit()` dans `DispatchQueue.global().async` — acceptable mais crée N threads OS pour N pings simultanés (concurrency=50) | Préférer `terminationHandler` + continuation pour éviter la saturation des threads |
| 2026-03-22 | `waitUntilExit()` dans une `withCheckedContinuation` bloque un thread coopératif Swift Concurrency ; `DispatchQueue.global().async { waitUntilExit() }` crée N threads OS supplémentaires | Toujours utiliser `process.terminationHandler = { ... }` + `try process.run()` dans la continuation : le terminationHandler est appelé sur une queue arbitraire et Swift Concurrency prend en charge le retour sur le bon isolement |
| 2026-03-22 | `SudoersManager.install()` construit la commande shell avec des paths non échappés (tempPath peut contenir des espaces) — injection potentielle | Toujours single-quote les paths dans les commandes shell construites dynamiquement |
| 2026-03-22 | `SudoersManager` écrivait le fichier sudoers temporaire sans restreindre ses permissions, et l'installait sans valider la syntaxe — TOCTOU + fichier lisible par tous | chmod 0600 immédiatement après écriture + valider avec `visudo -c -f` avant toute copie privilégiée |
| 2026-12-28 | Des tests utilisaient `KeychainService` et le dossier réel de l’app : un lancement pouvait lire ou écraser les vrais profils | Tout test reçoit `StorageLocation.ephemeral()` ; vérifier les dates des vrais fichiers avant et après la suite |
| 2026-12-28 | Une erreur de lecture était traitée comme « aucun fichier », puis une liste vide était enregistrée par-dessus | Distinguer « absent » de « illisible » ; après un échec de lecture, bloquer l’écriture |
| 2026-12-28 | Compteurs réseau supposés 64 bits, alors qu’ils sont tronqués à 2³² | Mesurer le comportement réel d’une API avant de recommander un correctif |
| 2026-12-28 | Un repli générique (`CancellationError` → échec, SSID nil → déconnecté) masquait la vraie cause | Donner un cas distinct à chaque situation (`WiFiState.hidden`), ne pas la ramener à une valeur par défaut |
| 2026-12-28 | Tests verts alors que trois en-têtes étaient illisibles | Pour tout changement de vue, regarder un rendu à la taille par défaut, en clair et en sombre |
| 2026-12-28 | Test écrit après le code et jamais vu en échec | Réintroduire le bug dans une copie et vérifier que le test échoue |
| 2026-12-28 | Suppression par expression régulière trop large : un test valide retiré | Compter les occurrences avant tout remplacement par script, refuser si différent de 1 |
| 2026-12-28 | Commande parasite glissée dans un script (`rm` sur un chemin non voulu) | Relire chaque `rm` et sa cible avant de lancer un script |
| 2026-12-28 | Fichiers écrits par le shell, ce qui contournait un hook de contrôle | Si un garde-fou bloque, fournir ce qu’il demande ; ne pas changer d’outil |
| 2026-12-28 | `replacingOccurrences(of: "'")` ignore une apostrophe suivie d’un accent combinant : injection de commande en root via une URL PAC importée | Échapper avec `options: .literal`, tester avec `U+0301` dans un vrai shell, et limiter les entrées à l’ASCII imprimable |
| 2026-12-28 | L’écran d’import affichait l’étiquette du fichier alors que l’application utilise le nom BSD | Une confirmation montre les champs réellement utilisés, résolus depuis la machine, jamais un libellé fourni par le fichier |
| 2026-12-28 | Contrôle d’URL fait avec `URLComponents.user`, nil quand l’identifiant est mal encodé (`%FF@`) | Un contrôle de sécurité porte sur le texte brut transmis au système et refuse en cas de doute |
| 2026-12-28 | Modification de `ResoApp.swift` par script après un refus du garde-fou, malgré la leçon existante | Après un refus : énoncer les faits, puis relancer le même outil, sans exception |
| 2026-12-28 | Icône en noir et blanc purs : `actool` la convertit en niveaux de gris et macOS 26 ajoute un cadre gris | Utiliser `#fffffe` comme blanc et contrôler l’icône rendue par le système, pas seulement le PNG |
| 2026-12-29 | Propriété `.icon` supprimée alors qu’un test l’utilisait encore : la recherche ne l’avait pas trouvé | Avant une suppression, chercher aussi dans `ResoTests` et `ResoWidget`, puis compiler les tests |
| 2026-12-29 | Ligne critique : texte noir sur fond rouge. `.foreground` avait annulé la couleur du support, et `ContrastTests` ne vérifie que les couleurs du thème | Contrôler chaque état sur un rendu de l’écran, pas seulement les couleurs. Ne pas poser `.foreground` au-dessus d’un support |

| 2026-12-29 | Libellés au participe ou en style administratif (« interfaces inactives affichées », « rapport d’anomalie ») : jugés bizarres par Nathan | Réglage et bouton à l’infinitif, avec le mot qu’un utilisateur dirait à voix haute |
| 2026-12-29 | Icône de Reso remplacée par le logo de l’auteur pour suivre la charte | Garder le dessin propre à l’outil et l’adapter à la charte. Demander avant de changer une identité visuelle |
| 2026-12-29 | `DisclosureGroup` : seule la petite flèche réagit, et le contenu se déplie hors de la fenêtre. « Ne déroule rien » pour l’utilisateur | Tester chaque commande par un clic sur son texte, à la taille réelle de la fenêtre |
| 2026-12-29 | Réglage technique exposé (« délai entre deux applications ») et nom interne montré à l’utilisateur (« accès rapide », « application automatique ») : incompris | N’afficher un réglage que si quelqu’un a une raison de le changer. Nommer une option par son effet, avec un exemple, et dire ce qui se passe, pour qui, le risque et comment revenir |
| 2026-12-29 | `git commit` enchaîné à `git status` sans lire la liste : `.claude/STATE.md`, déjà dans l’index, est parti sur GitHub | Lire `git diff --cached --name-only` avant de commiter, dans une commande séparée |
| 2026-12-30 | Glisser-déposer : proposition `.move` alors que la source n’autorise que `.copy`, et type déclaré sans `public.data`. macOS risquait de refuser le dépôt | Comparer l’opération proposée au masque de la source, et les types écoutés par la zone de dépôt au type fourni |

<!-- Format : [YYYY-MM-DD] | description du problème | règle actionnable -->
