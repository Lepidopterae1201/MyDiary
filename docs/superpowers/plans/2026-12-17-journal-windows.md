# MyDiary Windows Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Un zip Windows de MyDiary, construit et testé par GitHub Actions.

**Architecture:** Cible `windows/` de Flutter. Les chemins relatifs du journal restent en `/` grâce à `p.posix`. Seul le CI peut exécuter les tests sous Windows : il est mis en place d'abord et sert de test rouge.

**Tech Stack:** Flutter 3.50.1, `package:path`, GitHub Actions (`windows-latest`).

**Spec:** `docs/superpowers/specs/2026-12-17-windows-design.md`

## Global Constraints

- Branche `windows` ; pas de fusion dans `main` sans accord de l'auteur.
- Chemins relatifs du journal toujours écrits avec `/`.
- Version de Flutter : `3.50.1`.
- Flux `.github/workflows/windows.yml` : tests, construction, zip en artefact ; sur `main`, `windows` (le temps de la mise au point) et à la demande.
- Aucune nouvelle dépendance Dart. Ni installateur, ni signature, ni Windows Hello.
- Le comportement Android et Linux ne change pas.

## Review Focus

- Exporter des entrées sous Windows : le zip se crée, avec des noms en `/` (tâche 2).
- Entrée neuve et « Garder les deux » sous Windows : chemin renvoyé identique à celui de la liste (tâche 2).
- PC sans les bibliothèques Visual C++ : l'appli démarre quand même (tâche 3).
- Fichier tenu ouvert par Syncthing ou l'antivirus pendant l'enregistrement : erreur affichée, texte conservé (tâche 2).
- Fichiers extraits en CRLF par Git sur la machine de CI : les tests comparent bien des LF (tâche 1).

---

### Task 1: Cible Windows et flux de CI

**Files:**
- Create: `windows/` (généré), `.github/workflows/windows.yml`, `.gitattributes`
- Modify: `.metadata` (généré)

**Interfaces:**
- Produces: flux `windows.yml`, artefact `MyDiary-windows`.

- [ ] **Step 1:** `nix-shell --run 'flutter create --platforms=windows --project-name my_diary --org dev.lepidopterae .'`, puis `git status` : seuls `windows/` et `.metadata` changent. Titre de fenêtre `MyDiary` dans `windows/runner/main.cpp`.
- [ ] **Step 2:** `.gitattributes` : `* text=auto eol=lf`.
- [ ] **Step 3:** `windows.yml` : `push` sur `main` et `windows`, plus `workflow_dispatch` ; `permissions: contents: read` ; `actions/checkout`, `subosito/flutter-action` (`flutter-version: 3.50.1`), `flutter pub get`, `flutter test`, `flutter build windows --release`, `actions/upload-artifact` de `build/windows/x64/runner/Release` sous le nom `MyDiary-windows`. Vérifier les versions majeures courantes des trois actions dans leur documentation.
- [ ] **Step 4:** Commit `build: cible Windows et flux de construction`, `git push -u origin windows`.
- [ ] **Step 5:** Lire le résultat du run et noter les tests en échec. Attendu : des échecs de chemins. Sans accès au journal du run, demander à l'auteur `! nix-shell -p gh --run 'gh auth login'`.

### Task 2: Chemins en `/` et tests sous Windows

**Files:**
- Modify: `lib/journal_store.dart` (`save`, `_keepBoth`), `lib/backup.dart` (`_selection`)
- Test: `test/journal_store_test.dart`, `test/conflicts_test.dart`, `test/backup_test.dart`, `test/journal_index_test.dart`

**Interfaces:**
- Produces: signatures inchangées ; tout chemin relatif renvoyé (`SaveResult.path`, `listEntries`, noms du zip) ne contient que des `/`.

- [ ] **Step 1: Tests**
  - `journal_store_test` : après `save` d'une entrée neuve, `expect(result.path, isNot(contains(r'\')))` et `expect(store.listEntries(), [result.path])`.
  - `conflicts_test`, « garder les deux » : l'assertion existante sur `listEntries()` couvre le cas.
  - `backup_test`, export : les noms de l'archive sont `entry` et ses pièces jointes, sans `\`.
  - `journal_store_test`, Windows seulement (`skip: !Platform.isWindows`) : avec l'entrée ouverte sans partage de suppression (`RandomAccessFile` verrouillé), `save` lève `FileSystemException` et le texte d'origine est intact. Si Dart ne permet pas de provoquer le verrou, le noter et retirer le test.
- [ ] **Step 2:** `save` et `_keepBoth` : `p.posix.normalize` et `p.posix.join` pour les chemins relatifs.
- [ ] **Step 3:** `_selection` : relatif reconstruit par `p.posix.joinAll(p.split(p.relative(file.path, from: root)))` ; `plain` compare avec `p.equals`.
- [ ] **Step 4:** Tests à `chmod` (`journal_index_test`, `conflicts_test`, `backup_test`) : `skip: Platform.isWindows`. Tests à `Link` : sautés seulement s'ils échouent sur la machine de CI. Un autre échec est un bogue de l'appli ou du test : en chercher la cause, ne pas le sauter.
- [ ] **Step 5:** `nix-shell --run 'flutter test && flutter analyze'` : tout passe.
- [ ] **Step 6:** Commit `fix: chemins en / sous Windows`, pousser, attendre le run vert.

### Task 3: Zip autonome et guide

**Files:**
- Modify: `.github/workflows/windows.yml`, `README.md`

**Interfaces:**
- Consumes: le dossier `Release` de la tâche 1.

- [ ] **Step 1:** Avant l'artefact, copier `msvcp140.dll`, `vcruntime140.dll`, `vcruntime140_1.dll` depuis `C:\Windows\System32` dans `Release` (déploiement local décrit par la documentation Flutter pour Windows : à vérifier).
- [ ] **Step 2:** README, section « Windows » : télécharger l'artefact, tout décompresser dans un dossier, lancer `my_diary.exe`, avertissement SmartScreen (« Informations complémentaires », « Exécuter quand même »), installer Syncthing pour Windows avec démarrage automatique (source officielle à vérifier), associer, `.stignore`, corbeille des versions, découverte globale et relais désactivés comme dans le guide actuel.
- [ ] **Step 3:** Commit `docs: installation sous Windows`, pousser ; run vert et zip contenant les trois DLL.
- [ ] **Step 4:** Remettre à l'auteur la liste de la vérification à la main de la spec (« Vérification »), qui reste à faire sur un PC Windows.
