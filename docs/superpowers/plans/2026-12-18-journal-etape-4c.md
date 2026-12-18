# Souvenirs, « Ce jour-là » (étape 4c) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Un écran qui montre, année après année, les entrées écrites à la même date (mois et jour) que celle regardée, avec un sélecteur de date.

**Architecture:** Une fonction pure `memoriesFor` sélectionne et groupe par année les lignes de l'index (`IndexedEntry`), sans changement de schéma. Un écran `MemoriesScreen` l'affiche à partir de `watchEntries()` et ouvre les entrées avec `ReadScreen`, comme la liste.

**Tech Stack:** Flutter/Dart, drift (index existant), tests `flutter test`. Tout passe par `nix-shell --run '...'`.

**Spec:** `docs/superpowers/specs/2026-12-18-journal-etape-4c-design.md`

## Global Constraints

- Textes en français, vouvoiement, sans point d'exclamation ; dates affichées avec `formatDate` (`lib/screens/list_screen.dart`).
- Le jour d'une entrée = les 10 premiers caractères de `IndexedEntry.date` ; une date plus courte, ou qui ne revient pas identique après `DateTime.tryParse` (ex. `2026-02-30`), est ignorée.
- Seuls le mois et le jour de la date regardée comptent ; l'année en cours n'est jamais listée ; années de la plus récente à la plus ancienne ; plusieurs entrées d'une année : la plus récente d'abord (ordre de `watchEntries()`).
- Le 29 février regarde aussi le 28 février des années non bissextiles ; le 28 février d'une année non bissextile n'inclut pas le 29.
- Une année sans entrée entre la plus ancienne année avec entrée et l'année en cours : ligne « Rien d'écrit ce jour-là » ; avant la plus ancienne, rien.
- Aucune écriture dans le journal ; aucun nouveau paquet ; accessible (un libellé `Semantics` lisible par ligne : « 2025, humeur 4 sur 5, extrait… »).
- Après chaque tâche : `flutter analyze` sans message et `flutter test` verts ; ne pas laisser `dart format` toucher d'autres fichiers.

## Review Focus

- 29 février : regardé depuis le 29/02 (année bissextile) ET depuis le 28/02 d'une année non bissextile ; entrée du 29/02/2024 apparaît pour la date 29/02 et pour le 28/02 vu en année non bissextile, pas pour le 28/02 d'une année bissextile.
- Journal sans entrée à cette date, journal vide, et écran ouvert avant la première émission de l'index (indicateur de chargement, pas d'écran « Aucun souvenir » qui clignote).
- Plusieurs entrées le même jour de la même année ; entrée de l'année en cours à la même date (exclue) ; entrée à date impossible ou trop courte (ignorée, sans plantage).
- Sélecteur de date : choisir une date d'une autre année ne change que mois et jour ; annuler le sélecteur ne change rien.
- Ouvrir une entrée puis revenir : l'écran reste sur la même date ; double appui ne l'ouvre pas deux fois.

---

### Task 1: La sélection des souvenirs

**Files:**
- Create: `lib/memories.dart`
- Test: `test/memories_test.dart`

**Interfaces:**
- Consumes: `IndexedEntry` de `lib/journal_index.dart`.
- Produces:
  - `class MemoryYear { MemoryYear(this.year, this.entries); final int year; final List<IndexedEntry> entries; }` — `entries` vide = « Rien d'écrit ».
  - `List<MemoryYear> memoriesFor(List<IndexedEntry> rows, DateTime day, DateTime today)` — `rows` dans l'ordre de `watchEntries()` ; `day` donne mois et jour ; résultat de l'année la plus récente (avant l'année de `today`) à la plus ancienne avec entrée, années vides comprises ; `[]` s'il n'y a aucune entrée à cette date.

- [ ] **Step 1: Write the failing tests** dans `test/memories_test.dart`, avec une fabrique `IndexedEntry` minimale (voir `test/stats_test.dart`, fonction `row`), `today = DateTime(2026, 12, 18)` :
  - entrées le 18 déc. 2025 et 2023, jour = 18 déc. → deux `MemoryYear` pour 2025 (1 entrée) puis 2024 (vide) puis 2023 (1 entrée) ; l'entrée du 18 déc. 2026 et celle du 19 déc. 2025 n'y sont pas ;
  - deux entrées le 18 déc. 2025 (ordre d'entrée conservé dans `entries`) ;
  - 29 févr. : `day = 29 févr.` → l'entrée du 29/02/2024 apparaît (année 2024) et celle du 28/02/2025 apparaît aussi (2025 non bissextile) ; `day = 28 févr.` → l'entrée du 28/02/2025 apparaît, celle du 29/02/2024 n'apparaît pas ;
  - dates ignorées : `''`, `'2025-12'`, `'2025-02-30'`, `'2025-1x-18'` ne plantent pas et n'apparaissent pas ;
  - aucune entrée à cette date → `[]`.
- [ ] **Step 2: Run** `nix-shell --run 'flutter test test/memories_test.dart'`. Expected: échec (fichier absent).
- [ ] **Step 3: Implement** `lib/memories.dart` : pour chaque ligne, jour = 10 premiers caractères, validé comme dans `lib/stats.dart` (`DateTime.tryParse` puis formatage identique) ; garder l'année si `(mois, jour)` correspond à `day`, avec la règle du 29/02 : pour une année `y`, la date cible est `(day.month, day.day)` sauf si c'est le 29/02 et `y` non bissextile → 28/02, et pour `day` = 28/02 et `y` bissextile la cible reste 28/02 (le 29/02 n'est pas inclus). Grouper par année, exclure l'année de `today`, remplir les années vides entre la plus ancienne et `today.year - 1`, trier du plus récent au plus ancien.
- [ ] **Step 4: Run** `nix-shell --run 'flutter test test/memories_test.dart'`. Expected: PASS.
- [ ] **Step 5: Commit** `feat: sélection des souvenirs d'une même date`

### Task 2: L'écran « Ce jour-là » et le bouton

**Files:**
- Create: `lib/screens/memories_screen.dart`
- Modify: `lib/screens/list_screen.dart` (bouton dans l'AppBar, avant « Statistiques »), `README.md`
- Test: `test/screens_test.dart`

**Interfaces:**
- Consumes: `memoriesFor`, `MemoryYear` (Task 1) ; `JournalIndex.watchEntries()` ; `ReadScreen` (mêmes paramètres que dans `list_screen.dart`, méthode `_row`) ; `formatDate`.
- Produces: `class MemoriesScreen extends StatefulWidget { const MemoriesScreen({super.key, required this.store, required this.drafts, required this.device, required this.index, required this.onChanged}); }` (types : `JournalStore`, `Drafts`, `Device`, `JournalIndex`, `VoidCallback`/`Future<void> Function()` comme `ReadScreen.onChanged`). Bouton `IconButton(tooltip: 'Ce jour-là', icon: Icons.history)` dans la liste.

- [ ] **Step 1: Write the failing tests** dans `test/screens_test.dart` (même harnais que le groupe `statistiques` : `FakeDevice`, `start`, `stop`, écran 1080×2340 à ratio 3). Les dates des entrées sont construites à partir de `DateTime.now()` (jour du mois et mois d'aujourd'hui, années −1 et −3) :
  - ouvrir `Ce jour-là` montre les années −1 et −3 avec extrait, l'humeur « 4/5 » et les étiquettes, la ligne « Rien d'écrit ce jour-là » pour l'année −2, et pas d'entrée d'une autre date ;
  - toucher la ligne de l'année −1 ouvre `ReadScreen` ; revenir retrouve l'écran sur la même date ;
  - journal sans entrée à cette date : « Aucun souvenir à cette date. » ;
  - le bouton calendrier de l'écran ouvre un `showDatePicker` ; choisir une autre date (mois/jour d'une entrée d'une autre date) l'affiche, l'annuler ne change rien ;
  - libellé `Semantics` d'une ligne du type « 2025, humeur 4 sur 5 » (`find.bySemanticsLabel` avec un `RegExp`) ;
  - indicateur de chargement avant la première émission (un seul `pump` après l'ouverture) ;
  - le 29 février : journal avec une entrée du 29/02/2024 ; l'écran ouvert sur le sélecteur du 29/02 la montre.
- [ ] **Step 2: Run** `nix-shell --run 'flutter test test/screens_test.dart --plain-name "Ce jour-là"'`. Expected: échec (bouton absent).
- [ ] **Step 3: Implement** `lib/screens/memories_screen.dart` : `StreamBuilder` sur `watchEntries()` (créé une fois, `late final`), `!snapshot.hasData` → `CircularProgressIndicator` ; titre « Ce jour-là » et sous-titre de la date regardée (« 18 décembre », format français comme `DateHeader` de `lib/widgets.dart` si réutilisable) ; bouton `IconButton(tooltip: 'Choisir une date', icon: Icons.calendar_today)` qui appelle `showDatePicker` (`initialDate` = date regardée, dates de 2000 à aujourd'hui) ; une `Card` ou `ListTile` par entrée groupée par année (année en titre de section) ; l'ouverture reprend le code de `_row` de la liste (même `ReadScreen`, garde contre le double appui `_opening`) ; `Semantics` par ligne. Dans `list_screen.dart`, ouvrir l'écran comme `_stats` (garde `_opening`). Ajouter à `README.md`, avant « ## Statistiques » ou après, une section « Ce jour-là » de trois lignes.
- [ ] **Step 4: Run** `nix-shell --run 'flutter test && flutter analyze'`. Expected: tout vert, aucun message.
- [ ] **Step 5: Commit** `feat: écran Ce jour-là des souvenirs`

### Task 3: Vérification finale

- [ ] **Step 1:** `nix-shell --run 'flutter test && flutter analyze && flutter build apk --release --target-platform android-arm64'`. Expected: tout vert, APK construit.
