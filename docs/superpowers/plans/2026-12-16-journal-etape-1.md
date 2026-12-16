# MyDiary étape 1 — plan de réalisation

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** écrire, lire, modifier et supprimer des entrées Markdown sur Android et Linux.

**Architecture:** les fichiers sont la référence. `JournalStore` est le seul à les écrire ; `JournalIndex` (drift) en est une copie reconstructible qui alimente la liste.

**Tech Stack:** Flutter (nixpkgs), `drift` `drift_flutter` `drift_dev` `build_runner`, `yaml`, `path`, `path_provider`, `shared_preferences`, `file_picker`, `permission_handler`, `flutter_markdown_plus`.

**Spec:** `docs/superpowers/specs/2026-12-16-journal-etape-1-design.md`

## Global Constraints

- Plateformes : Android et Linux. Android `minSdk 30` (requis par « accès à tous les fichiers »), id `dev.lepidopterae.my_diary`.
- Aucune permission réseau dans l'APK de release ; aucune image distante chargée.
- Jamais d'écrasement ni d'effacement d'un fichier du journal. Écriture atomique (fichier `.<nom>.tmp`, puis renommage).
- L'index et les brouillons vont dans `getApplicationSupportDirectory()`, jamais dans le journal.
- Interface en français, thème du système, utilisable au clavier sur PC.
- Humeur : entier de 1 à 5, facultatif.
- Chaque commande Flutter passe par `nix-shell --run '…'`.

## Review Focus

1. `.md` sans en-tête, avec BOM ou fins de ligne CRLF, ou `---` dans le texte : affiché entier (tâche 2).
2. Journal inaccessible au démarrage : message, index intact (tâche 4).
3. Image `http://` dans le texte : non chargée (tâche 6).
4. `.corbeille/`, `.stfolder`, fichiers `.tmp` : ignorés ; fichiers `*.sync-conflict-*.md` : listés (tâche 4).
5. Pièce jointe disparue avant l'enregistrement (cache Android, brouillon repris) : erreur signalée, rien de perdu (tâche 3).

## Fichiers

```
shell.nix
lib/main.dart                 démarrage, thème, choix de l'écran
lib/entry.dart                format d'une entrée
lib/journal_store.dart        fichiers : lire, enregistrer, joindre, supprimer
lib/journal_index.dart        base drift et synchronisation
lib/drafts.dart               brouillons
lib/screens/{setup,list,read,edit}_screen.dart
test/  un fichier de test par fichier de lib/
```

---

### Task 1: Environnement et squelette

**Files:** Create `shell.nix`, le projet Flutter, `.gitignore` (celui de Flutter).

- [ ] Créer `shell.nix` sur le modèle de `../Catpiccino/shell.nix` : `flutter`, `jdk17`, et pour Linux ce que `flutter doctor` réclame ; `ANDROID_HOME=$HOME/Android/Sdk`.
- [ ] `nix-shell --run 'flutter create --platforms android,linux --org dev.lepidopterae --project-name my_diary .'` puis ajouter les paquets avec `flutter pub add` (`dev:drift_dev dev:build_runner`).
- [ ] Vérifier : `nix-shell --run 'flutter test && flutter build linux && flutter build apk --debug'` réussit.
- [ ] `git init`, puis commit `chore: squelette Flutter` (cahier des charges et `docs/` inclus).

### Task 2: Format d'une entrée

**Files:** Create `lib/entry.dart`, `test/entry_test.dart`

**Produces:**
- `class Entry { String date; int? mood; List<String> tags; List<String> people; String body; Map<String, Object?> extra; bool raw; }` — `date` est la chaîne ISO 8601 avec décalage (`DateTime` le perdrait).
- `Entry parseEntry(String text)` ; `String serializeEntry(Entry e)`

- [ ] Écrire les tests, les voir échouer :
```dart
test('aller-retour', () {
  const src = '---\ndate: 2026-12-16T21:30:45+01:00\nhumeur: 4\netiquettes: ["travail"]\n'
      'personnes: ["Zoé"]\nlieu: "Lyon"\n---\nTexte été\n\n---\nsuite\n';
  final e = parseEntry(src);
  expect((e.mood, e.people, e.extra['lieu'], e.raw), (4, ['Zoé'], 'Lyon', false));
  expect(e.body, 'Texte été\n\n---\nsuite\n');
  final again = parseEntry(serializeEntry(e));
  expect((again.date, again.body, again.extra), (e.date, e.body, e.extra));
});
test('en-tête cassé, absent, BOM, CRLF', () {
  final broken = parseEntry('---\netiquettes: [\n---\nx');
  expect((broken.raw, broken.body), (true, '---\netiquettes: [\n---\nx'));
  expect(parseEntry('juste du texte').body, 'juste du texte');
  expect(parseEntry('﻿---\r\nhumeur: 2\r\n---\r\nx').mood, 2);
});
```
- [ ] Implémenter avec `yaml` en lecture. En écriture, une ligne `clé: jsonEncode(valeur)` par champ (du JSON est du YAML valide), `date` sans guillemets, champs vides omis. Un en-tête illisible, ou un champ connu du mauvais type, donne `raw: true`.
- [ ] Tests verts, commit `feat: format des entrées`.

### Task 3: Fichiers du journal

**Files:** Create `lib/journal_store.dart`, `test/journal_store_test.dart` (dossier temporaire)

**Consumes:** tâche 2.

**Produces:** `class JournalStore { JournalStore(Directory root); }` — les chemins sont relatifs à `root`.
- `Iterable<String> listEntries()`
- `Future<String> read(String path)`
- `Future<SaveResult> save({required Entry entry, required DateTime now, String? path, String? original, List<File> attachments = const []})`, `SaveResult = ({String path, bool conflict})`
- `List<File> attachmentsOf(String path)`
- `Future<void> delete(String path)`

Règles : nouveau fichier `yyyy/MM/yyyy-MM-dd-HHmmss.md`, suffixe `-2`, `-3` si pris ; pièces jointes copiées dans le dossier du même nom (homonyme suffixé), liens ajoutés à la fin du texte (`![nom](…)` pour une image, `[nom](…)` sinon, caractères spéciaux encodés) ; si le fichier sur disque diffère de `original` (ou a disparu), écrire une nouvelle entrée et `conflict: true` ; une entrée `raw` existante n'est jamais réécrite (`StateError`).

- [ ] Écrire les tests, les voir échouer :
  - `deux entrées à la même seconde` : deux chemins distincts, deux contenus intacts.
  - `modification concurrente` : fichier changé après lecture → `conflict` vrai, ancien contenu inchangé.
  - `pièce jointe` : copiée, original présent, lien dans le texte ; deux `photo.jpg` → deux fichiers.
  - `pièce jointe disparue` : lève une exception, aucun `.md` créé ni modifié.
  - `suppression` : `.md` et dossier déplacés sous `.corbeille/yyyy/MM/` ; homonyme déjà là non écrasé.
  - `liste` : ignore tout ce qui commence par `.`, inclut `x.sync-conflict-1.md`.
- [ ] Implémenter ; vérifier les pièces jointes avant toute écriture.
- [ ] Tests verts, commit `feat: lecture et écriture du journal`.

### Task 4: Index

**Files:** Create `lib/journal_index.dart` (et `.g.dart` généré), `test/journal_index_test.dart`

**Consumes:** `JournalStore`, `parseEntry`.

**Produces:**
- Table `IndexedEntries` : `path` (clé), `mtime`, `size`, `date`, `mood?`, `tags` (JSON), `people` (JSON), `excerpt`.
- `class JournalIndex extends _$JournalIndex { JournalIndex([QueryExecutor? e]); }`
- `Future<void> sync(JournalStore store)` — lève `FileSystemException` sans rien modifier si le dossier est absent.
- `Stream<List<IndexedEntry>> watchEntries()` — date décroissante.

- [ ] Tests avec `NativeDatabase.memory()`, les voir échouer : `ajout, modification, suppression hors appli` ; `base neuve reconstruite à l'identique` ; `dossier absent : lignes conservées` ; `.md sans date` (date tirée du nom, sinon de `mtime`) ; `un fichier non UTF-8 n'arrête pas la synchro`.
- [ ] Implémenter ; ne relire que les fichiers dont `mtime` ou `size` a changé. Générer avec `dart run build_runner build`.
- [ ] Tests verts, commit `feat: index du journal`.

### Task 5: Brouillons

**Files:** Create `lib/drafts.dart`, `test/drafts_test.dart`

**Produces:** `class Draft { Entry entry; String? path; String? original; List<String> attachments; }` ; `class Drafts { Drafts(File file); Future<void> write(Draft d); Future<Draft?> read(); Future<void> clear(); }` — un seul brouillon, en JSON, écriture atomique.

- [ ] Test `aller-retour puis effacement`, et `brouillon illisible → null sans exception` ; les voir échouer.
- [ ] Implémenter, tests verts, commit `feat: brouillon`.

### Task 6: Premier lancement, liste et lecture

**Files:** Create `lib/main.dart`, `lib/screens/{setup,list,read}_screen.dart`, `test/screens_test.dart` ; Modify `android/app/src/main/AndroidManifest.xml`, `android/app/build.gradle.kts`

**Consumes:** tâches 2 à 4.

- [ ] Tests de widgets, les voir échouer : `la liste montre date, humeur et extrait` ; `image http non chargée` (aucun `NetworkImage`) ; `dossier inaccessible affiche un message`.
- [ ] Choix du dossier (`file_picker`, chemin gardé dans `shared_preferences`) ; sur Android demander d'abord `MANAGE_EXTERNAL_STORAGE`.
- [ ] Liste : `sync` au démarrage et au retour au premier plan. Lecture : `MarkdownBody` avec `imageBuilder` n'acceptant que les fichiers relatifs au dossier de l'entrée ; étiquettes, personnes, pièces jointes.
- [ ] Tests verts, commit `feat: liste et lecture`.

### Task 7: Édition et suppression

**Files:** Create `lib/screens/edit_screen.dart` ; Modify `list_screen.dart`, `read_screen.dart`, `test/screens_test.dart`

**Consumes:** tâches 3 à 6.

- [ ] Tests, les voir échouer : `créer une entrée l'affiche dans la liste` ; `modifier garde la date` ; `supprimer demande confirmation, Annuler garde le fichier` ; `quitter sans enregistrer conserve le brouillon` ; `Ctrl+S enregistre`.
- [ ] Éditeur : humeur, étiquettes, personnes, texte, pièces jointes. Brouillon écrit 1 s après la dernière frappe et à la mise en arrière-plan, effacé après enregistrement, proposé (« Reprendre » / « Abandonner ») avant toute nouvelle édition.
- [ ] Entrée `raw` : pas de bouton de modification. `conflict` : message « Le fichier a changé ailleurs : enregistré comme nouvelle entrée ». Échec d'écriture : message, brouillon conservé.
- [ ] Tests verts, commit `feat: édition et suppression`.
- [ ] Essai manuel : `flutter run -d linux`, puis `flutter install` sur le téléphone ; créer, joindre, modifier, supprimer, ouvrir le `.md` dans un autre éditeur. `aapt dump permissions` sur l'APK de release : pas de `INTERNET`.
