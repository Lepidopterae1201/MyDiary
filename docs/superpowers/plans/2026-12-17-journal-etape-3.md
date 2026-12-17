# Journal étape 3 : synchronisation — plan d'implémentation

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task.

**Goal:** Deux appareils synchronisés par Syncthing, sans perte de texte en cas de modification des deux côtés.

**Architecture:** L'appli ne parle pas à Syncthing : elle reconnaît ses fichiers de conflit dans le dossier, les fait résoudre, et relit le dossier régulièrement.

**Tech Stack:** Flutter (nix-shell), drift, aucune nouvelle dépendance.

**Spec:** `docs/superpowers/specs/2026-12-17-journal-etape-3-design.md`

## Global Constraints

- Aucune autorisation réseau.
- Résolution : rien n'est jamais effacé ni écrasé ; ce qui est écarté va dans `.corbeille/`.
- Nom de conflit : `nom.sync-conflict-AAAAMMJJ-HHMMSS-APPAREIL.md` (APPAREIL : 7 caractères `A-Z0-9`).
- Interface en français, style « Carnet » (`lib/theme.dart`), utilisable au clavier ; rien n'est accessible sous le verrou.
- Rafraîchissement : 10 secondes au plus, au premier plan.
- Un commit par tâche, sur `etape-3`.

## Review Focus

1. Une version écartée ou gardée ne doit jamais faire disparaître les photos de l'autre, y compris après suppression.
2. Fichier modifié, disparu ou nouveau conflit entre l'affichage et le choix : rien n'est modifié.
3. Résolution interrompue à mi-chemin (erreur d'écriture) : les deux textes existent encore quelque part de visible.
4. Conflit d'un conflit (`x.sync-conflict-….sync-conflict-….md`) : se rattache à `x.md`.
5. Rafraîchissement pendant un dialogue, l'éditeur, une sauvegarde ou sous le verrou : aucun texte perdu, aucun message répété.

---

### Task 1: Reconnaître et résoudre les conflits

**Files:** Modify `lib/journal_store.dart`. Test: `test/conflicts_test.dart`.

**Interfaces — Produces:**
- `typedef Conflict = ({String original, String copy});` chemins relatifs ; `original` peut ne plus exister.
- `String? conflictOriginal(String path)` : `null` si ce n'est pas un fichier de conflit.
- `List<Conflict> JournalStore.listConflicts()` : triés par `copy`.
- `enum Keep { original, copy, both }`
- `Future<void> JournalStore.resolve(Conflict c, Keep keep, {String? seenOriginal, required String seenCopy})` : lève `ConflictChanged` si un fichier ne correspond plus au texte vu (`seenOriginal == null` : original absent).
- `listEntries()` ne rend plus les fichiers de conflit.

- [ ] Tests (échec d'abord) : `noms reconnus et ignorés` ; `conflit de conflit rattaché à l'original` ; `absents de listEntries` ; `garder l'original : la copie va en corbeille, photos en place` ; `garder la copie : l'original va en corbeille, la copie prend son nom` ; `garder les deux : nouvelle entrée avec ses propres photos, puis supprimer l'une laisse l'autre intacte` ; `original absent : garder renomme` ; `supprimer une entrée en conflit laisse les photos à la copie` ; `fichier changé entre-temps : ConflictChanged, rien ne bouge` ; `rien n'est écrasé dans la corbeille`.
- [ ] Implémenter. « Garder les deux » copie le dossier de pièces jointes vers celui de la nouvelle entrée et réécrit les liens (`_encode`). `delete` copie au lieu de déplacer le dossier s'il reste une version en conflit. Écriture : temporaire puis renommage, comme `save`.
- [ ] `flutter test` et `flutter analyze` propres ; commit `feat: reconnaissance et résolution des conflits`.

### Task 2: Bandeau et écran de résolution

**Files:** Create `lib/screens/conflict_screen.dart`. Modify `lib/screens/list_screen.dart`. Test: `test/screens_test.dart`.

**Interfaces — Consumes:** Task 1. **Produces:** `ConflictScreen({required JournalStore store, required Conflict conflict})`, rend `true` si résolu.

Textes exacts : `1 entrée a deux versions` / `N entrées ont deux versions`, `Voir`, `Garder celle-ci`, `Garder les deux`, `Mettre à la corbeille` (original absent), `Cette entrée a changé : relisez les deux versions.`

- [ ] Tests : `bandeau absent sans conflit` ; `bandeau compte les entrées, pas les fichiers` ; `les deux versions affichées en entier` ; `chaque choix au clavier retire le bandeau` ; `original absent` ; `changement entre-temps : message et rechargement` ; `deux conflits sur une entrée, l'un après l'autre`.
- [ ] Implémenter : côte à côte à partir de 700 px de large, sinon l'une sous l'autre ; chaque version montre date de modification, humeur, étiquettes, personnes, texte.
- [ ] Vérifier ; commit `feat: écran des conflits`.

### Task 3: Rafraîchissement

**Files:** Modify `lib/screens/list_screen.dart`, `lib/screens/read_screen.dart`. Test: `test/screens_test.dart`.

- [ ] Tests : `un fichier arrivé apparaît dans les 10 s` ; `un conflit arrivé fait apparaître le bandeau` ; `l'entrée ouverte suit le fichier` ; `entrée ouverte supprimée ailleurs : « Cette entrée n'existe plus. », sans plantage` ; `rien en arrière-plan` ; `éditeur ouvert : saisie intacte`.
- [ ] Implémenter : `Timer.periodic` de 10 s actif seulement au premier plan ; la lecture ne recharge que si le texte a changé (pas de clignotement ni de défilement perdu).
- [ ] Vérifier ; commit `feat: la liste et la lecture suivent le dossier`.

### Task 4: Fichiers de service et guide

**Files:** Modify `lib/journal_store.dart` ou `lib/main.dart` (ouverture du journal), `lib/backup.dart`, `README.md`. Test: `test/backup_test.dart`, `test/conflicts_test.dart`.

- [ ] Tests : `.stignore créé avec (?d)*.tmp s'il manque` ; `.stignore existant intact` ; `sauvegarde sans .stversions, .stignore ni .stfolder`.
- [ ] Implémenter ; un échec de création du `.stignore` n'empêche pas d'ouvrir le journal.
- [ ] README : les cinq points de la section « Ce que fait l'auteur » de la spec, avec l'extrait NixOS `services.syncthing` (options vérifiées dans la documentation NixOS, sans nom d'utilisateur réel).
- [ ] `flutter test`, `flutter analyze`, `flutter build linux`, `flutter build apk --release`, aucune autorisation INTERNET ; commit `feat: préparation à Syncthing`.

### Task 5: Choisir la date d'une entrée (demande de l'auteur)

**Files:** Modify `lib/screens/edit_screen.dart`, `lib/widgets.dart` ou `lib/main.dart` si besoin. Test: `test/screens_test.dart`.

- Dans l'éditeur, la date en en-tête se touche (et s'active au clavier) pour ouvrir un calendrier en français ; aucune date future ; à partir de 1900.
- L'heure et le décalage déjà écrits sont conservés ; seul le jour change.
- Nouvelle entrée : le fichier est rangé et nommé à la date choisie.
- Entrée existante : seul l'en-tête `date` change ; nom et dossier restent. La liste se retrie.
- Le brouillon conserve la date choisie.

- [ ] Tests : `nouvelle entrée à une date passée : dossier et nom à cette date` ; `date d'une entrée existante modifiée : même fichier, liste retriée` ; `annuler le calendrier ne change rien` ; `brouillon repris avec sa date`.
- [ ] Implémenter, vérifier (`flutter test`, `flutter analyze`, builds) ; commit `feat: choisir la date d'une entrée`.
