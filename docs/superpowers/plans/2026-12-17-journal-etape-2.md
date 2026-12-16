# MyDiary étape 2 — plan de réalisation

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** recherche et favoris, sauvegarde, restauration et export, verrouillage.

**Architecture:** la recherche interroge l'index, qui reste reconstructible. La sauvegarde et le verrou sont deux services sans interface (`backup.dart`, `lock.dart`), appelés par de nouveaux écrans.

**Tech Stack:** existant, plus `archive`, `local_auth`, `cryptography`.

**Spec:** `docs/superpowers/specs/2026-12-17-journal-etape-2-design.md`

## Global Constraints

- Android (`minSdk 30`) et Linux. Aucune permission réseau en release.
- Jamais d'écrasement ni d'effacement d'un fichier du journal ni d'une archive. Écriture sous nom temporaire, puis renommage.
- Interface en français, style « Carnet » (`lib/theme.dart`), utilisable au clavier.
- Verrou désactivé par défaut. Code : au moins 4 caractères, empreinte salée PBKDF2-HMAC-SHA256, 600 000 itérations, dans `getApplicationSupportDirectory()`.
- Délais : Android 1 min en arrière-plan ; Linux 5 min sans activité, ou `Ctrl+L`.
- Archive : `journal-AAAA-MM-JJ-HHmmss.zip`, non chiffrée. Rappel après 7 jours.
- Flutter via `nix-shell --run '…'` ; code drift généré par `flutter pub run build_runner build`.
- Branche `etape-2`, un commit par tâche.

## Review Focus

1. Saisie contenant `%`, `_` ou `\` : cherchée telle quelle (tâche 1).
2. Téléphone avec l'index de l'étape 1 : reconstruit sans erreur (tâche 1).
3. Sauvegarde interrompue (fichier illisible, disque plein) : message, aucune archive partielle (tâche 3).
4. Archive avec `../`, chemin absolu, lien symbolique ou corrompue : refusée, dossier cible laissé vide (tâche 3).
5. Verrouillage pendant l'éditeur, un dialogue ou une photo : tout est recouvert, et ni `Ctrl+S` ni `Tab` n'atteignent le dessous (tâche 6).

---

### Task 1: Favori et recherche dans l'index

**Files:** Modify `lib/entry.dart`, `lib/journal_index.dart` (+ `.g.dart`), leurs tests ; Create `lib/search.dart`, `test/search_test.dart`

**Produces:**
- `Entry.favorite` (`bool`, défaut `false`), en-tête `favori: true`, omis si faux ; autre type qu'un booléen : entrée `raw`.
- `String normalize(String s)` : minuscules, sans accents (latins, `œ`→`oe`, `æ`→`ae`).
- `class Query { String text; String? person; String? tag; int? mood; bool favorites; bool get isEmpty; }` (constructeur à paramètres nommés)
- `bool matches(IndexedEntry row, Query q)` — chaque mot de `text` présent dans `row.search`, et chaque filtre.
- `IndexedEntries` gagne `search` (texte, étiquettes, personnes normalisés) et `favorite`. `schemaVersion` 2, migration : table supprimée et recréée.

- [ ] Tests, les voir échouer : `aller-retour favori`, `favori: oui → raw` ; `normalize('Été, Œuvre') == 'ete, oeuvre'` ; `« colat » trouve « chocolat »` ; `deux mots, tous exigés` ; `% et _ littéraux` ; `chaque filtre et leur combinaison` ; `mot au-delà du 200e caractère` ; `migration depuis la version 1 puis sync remplit la base`.
- [ ] Implémenter. La comparaison se fait en Dart sur les lignes de `watchEntries()` : aucun échappement `LIKE`.
- [ ] `flutter test` vert, commit `feat: recherche et favori dans l'index`.

### Task 2: Recherche et favoris à l'écran

**Files:** Modify `lib/screens/list_screen.dart`, `lib/screens/read_screen.dart`, `test/screens_test.dart`

**Consumes:** tâche 1 ; `JournalStore.read/save`.

- [ ] Tests de widgets, les voir échouer : `la saisie filtre la liste` ; `Ctrl+F donne le focus à la recherche, Échap l'efface` ; `filtre personne puis Effacer` ; `aucun résultat : « Aucune entrée trouvée. »` ; `l'étoile écrit favori: true et garde les champs inconnus` ; `fichier changé entre-temps : message, rien d'écrasé` ; `pas d'étoile sur une entrée raw`.
- [ ] Champ de recherche en tête de liste, filtres en pastilles (valeurs tirées des lignes), étoile dans la liste et bouton « Ajouter aux favoris » / « Retirer des favoris » en lecture. L'étoile enregistre via `save(path:, original:)` ; en cas de `conflict`, le message de l'étape 1.
- [ ] Vert, commit `feat: recherche, filtres et favoris`.

### Task 3: Sauvegarde, restauration, export

**Files:** Create `lib/backup.dart`, `test/backup_test.dart`

**Produces:**
- `String backupName(DateTime now)`
- `Future<File> createBackup(Directory journal, Directory destination, DateTime now)` — tout le journal, `.corbeille` comprise, sans `*.tmp`, `.stfolder` ni liens symboliques.
- `Future<File> exportEntries(Directory journal, List<String> paths, Directory destination, DateTime now)` — les entrées données et leurs dossiers de pièces jointes (`JournalStore.attachmentsOf`), nom `export-…zip`.
- `Future<void> restoreBackup(File archive, Directory target)`
- Les erreurs prévues lèvent `BackupException(String message)` (message en français).

- [ ] Tests, les voir échouer : `sauvegarde puis restauration : mêmes fichiers, mêmes octets, accents dans les noms` ; `destination dans le journal refusée` ; `nom déjà pris : suffixe -2` ; `échec en cours : ni .zip ni .tmp` ; `cible non vide refusée` ; `../, chemin absolu, lien, zip tronqué : refusés, cible vide` ; `export : seulement les entrées données`.
- [ ] Implémenter avec `package:archive/archive_io.dart`, en flux, dans `Isolate.run`. Relire l'archive (liste et CRC) avant de la renommer. Restauration : valider toutes les entrées avant d'écrire la première.
- [ ] Vert, commit `feat: sauvegarde, restauration et export`.

### Task 4: Réglages, sauvegarde et export à l'écran

**Files:** Create `lib/screens/settings_screen.dart` ; Modify `list_screen.dart`, `setup_screen.dart` (`Device`), `main.dart`, `test/screens_test.dart`

**Consumes:** tâches 1 à 3.

**Produces:** sur `Device` : `Future<String?> pickArchive()`, `Future<DateTime?> lastBackup()`, `Future<void> saveLastBackup(DateTime)`, `Future<String?> backupFolder()`, `Future<void> saveBackupFolder(String)`.

- [ ] Tests, les voir échouer : `Sauvegarder crée une archive et mémorise la date` ; `échec : message, date inchangée` ; `rappel après 8 jours, pas après 6 ni sans entrée` ; `Restaurer propose d'ouvrir le dossier` ; `Exporter les résultats n'apparaît que pendant une recherche` ; `changer de dossier depuis les réglages`.
- [ ] Bouton « Réglages » dans la liste ; actions « Sauvegarder maintenant », « Restaurer une sauvegarde », « Changer le dossier du journal » ; indicateur pendant le travail, double appui ignoré.
- [ ] Vert, commit `feat: réglages, sauvegarde et export`.

### Task 5: Cœur du verrou

**Files:** Create `lib/lock.dart`, `test/lock_test.dart`

**Produces:**
- `class CodeStore { CodeStore(File file); Future<bool> get exists; Future<void> set(String code); Future<bool> check(String code); Future<void> remove(); }` — `set` lève `ArgumentError` sous 4 caractères.
- `class LockTimer { LockTimer({required Duration delay, required DateTime Function() now}); void leave(); void touch(); bool get expired; }`

- [ ] Tests, les voir échouer : `bon et mauvais code` ; `le fichier ne contient pas le code` ; `deux sels différents` ; `3 caractères refusés` ; `fichier illisible : check faux, exists vrai` (le verrou reste) ; `expiré à 1 min pile, pas à 59 s` ; `touch repousse l'échéance`.
- [ ] Implémenter avec `cryptography` (`Pbkdf2`), sel de 16 octets, écriture atomique, comparaison à temps constant.
- [ ] Vert, commit `feat: code de verrouillage`.

### Task 6: Verrouillage à l'écran

**Files:** Create `lib/screens/lock_screen.dart` ; Modify `main.dart`, `settings_screen.dart`, `setup_screen.dart` (`Device`), `MainActivity.kt`, `AndroidManifest.xml`, `README.md`, `test/screens_test.dart`

**Consumes:** tâche 5.

**Produces:** sur `Device` : `Future<bool> lockEnabled()`, `Future<void> setLockEnabled(bool)`, `Future<bool> canAuthenticate()`, `Future<bool> authenticate()`, `Future<void> setSecureScreen(bool)`.

- [ ] Tests, les voir échouer : `désactivé par défaut` ; `ouverture verrouillée : aucune entrée visible` ; `mauvais code reste verrouillé` ; `saisie conservée après déverrouillage` ; `Ctrl+L verrouille sur PC` ; `rien n'est atteignable sous le verrou (Ctrl+S, Tab, dialogue ouvert)` ; `Android sans verrouillage système : activation refusée`.
- [ ] Le verrou est posé dans `MaterialApp.builder`, au-dessus du `Navigator` (conservé, avec `ExcludeFocus` et hors écran). Android : `local_auth` avec repli sur le code du téléphone, `MainActivity` devient `FlutterFragmentActivity`, `FLAG_SECURE` par un canal de 10 lignes. L'ouverture du sélecteur de fichiers ne doit pas reverrouiller avant 1 min.
- [ ] README : verrouillage, code oublié (supprimer le fichier), sauvegarde et restauration.
- [ ] Vert, `flutter analyze`, `flutter build linux`, `flutter build apk --release`, pas d'`INTERNET` dans l'APK. Commit `feat: verrouillage`. Essai sur le téléphone laissé à l'auteur.
