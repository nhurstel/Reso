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

<!-- Format : [YYYY-MM-DD] | description du problème | règle actionnable -->
