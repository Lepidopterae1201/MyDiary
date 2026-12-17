# Statistiques des suivis (étape 4b) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Un écran « Statistiques » qui montre, pour chaque suivi de type nombre, le total de la période, celui de la période précédente et la régularité (jours avec une valeur par semaine).

**Architecture:** L'index SQLite garde les suivis de chaque entrée (colonne JSON, schéma 3, table recréée par la migration existante). Un module pur `lib/stats.dart` calcule les cartes à partir des lignes de l'index ; l'écran les affiche avec des widgets simples.

**Tech Stack:** Flutter/Dart, drift (génération via build_runner, `lib/journal_index.g.dart` est versionné), tests `flutter test`. Tout passe par `nix-shell --run '...'`.

**Spec:** `docs/superpowers/specs/2026-12-17-journal-etape-4b-design.md`

## Global Constraints

- Textes à l'écran en français, vouvoiement, sans point d'exclamation ; nombres avec `formatNumber` (virgule), unité du suivi après le nombre.
- Le jour d'une entrée = les 10 premiers caractères de `IndexedEntry.date` (aucune conversion de fuseau).
- Un jour compte pour la régularité si la somme du jour pour ce suivi est `> 0`. Aucun seuil réglable.
- Semaines du lundi au dimanche. Seuls les suivis `TrackerType.number` encore définis dans `journal.yaml` ont une carte.
- Aucune écriture dans le journal ; aucun nouveau paquet ; accessible (libellés `Semantics` lisibles, pas seulement un dessin).
- Périodes : `month` = 1 mois, `quarter` = 3 mois, `year` = 12 mois (libellés « Mois », « 3 mois », « Année »). Période courante = du 1er du mois (aujourd'hui moins `mois − 1` mois) jusqu'à aujourd'hui inclus. Période précédente = du 1er du mois (aujourd'hui moins `mois` mois) jusqu'au même quantième (limité à la longueur du mois) du mois d'aujourd'hui moins `mois` mois, inclus.
- Après chaque tâche : `flutter analyze` sans message et `flutter test` verts.

## Review Focus

- Entrée brute, illisible ou sans suivis : `trackers = {}`, aucun plantage, aucune valeur comptée.
- Valeur texte dans un suivi nombre (« beaucoup ») : ignorée ; valeur négative (remboursement) : somme normale, mais ne compte pas comme jour actif si la somme du jour est ≤ 0.
- Plusieurs entrées le même jour : sommées en un seul jour (un jour actif, pas deux).
- Changement d'année (janvier, période précédente en décembre) et fin de mois (31 mars → 28 février).
- Écran sans suivi nombre, sans valeur sur la période, ou avant la première synchro de l'index ; 52 barres d'une année tiennent dans la largeur d'un téléphone (360 px) sans débordement.

---

### Task 1: Les suivis dans l'index

**Files:**
- Modify: `lib/journal_index.dart`, regenerate `lib/journal_index.g.dart`
- Test: `test/journal_index_test.dart`

**Interfaces:**
- Produces: `IndexedEntry.trackers` de type `Map<String, Object>` (valeurs `num` ou `String`) ; `schemaVersion => 3`.

- [ ] **Step 1: Write the failing tests** in `test/journal_index_test.dart`, groupe existant : (a) une entrée avec `suivis: {"Sport": 45, "Repas": "riz"}` donne `row.trackers == {'Sport': 45, 'Repas': 'riz'}` après `index.sync(store)` ; (b) une entrée sans suivis donne `{}` ; (c) une entrée illisible (fichier non UTF-8, comme le test existant d'illisible s'il y en a un, sinon en-tête YAML cassé) donne `{}` sans exception ; (d) modifier le fichier en retirant les suivis met la ligne à `{}`.
- [ ] **Step 2: Run** `nix-shell --run 'flutter test test/journal_index_test.dart'`. Expected: échec de compilation (`trackers` inconnu).
- [ ] **Step 3: Implement** dans `lib/journal_index.dart` : `class TrackersConverter extends TypeConverter<Map<String, Object>, String>` (JSON, sur le modèle de `StringsConverter`) ; colonne `TextColumn get trackers => text().map(const TrackersConverter()).withDefault(const Constant('{}'))()` ; remplir `trackers: entry?.trackers ?? {}` dans `_sync` ; `schemaVersion => 3`. Régénérer : `nix-shell --run 'dart run build_runner build --delete-conflicting-outputs'`.
- [ ] **Step 4: Run** `nix-shell --run 'flutter test'`. Expected: tout vert (les tests existants qui construisent des `IndexedEntry` à la main, s'il y en a, reçoivent `trackers: {}`).
- [ ] **Step 5: Commit** `feat: les suivis dans l'index`

### Task 2: Le calcul des statistiques

**Files:**
- Create: `lib/stats.dart`
- Test: `test/stats_test.dart`

**Interfaces:**
- Consumes: `IndexedEntry` (Task 1), `Tracker`, `TrackerType` de `lib/journal_settings.dart`.
- Produces:
  - `enum StatsPeriod { month(1), quarter(3), year(12); final int months; }`
  - `class TrackerStats { Tracker tracker; num total; num previousTotal; int activeDays; int previousActiveDays; List<num> weeklyTotals; List<int> weeklyActiveDays; bool get isEmpty => total == 0 && activeDays == 0 && previousTotal == 0 && previousActiveDays == 0; }` — `weeklyTotals` et `weeklyActiveDays` ont une valeur par semaine (lundi→dimanche) de la période courante, de la semaine de son premier jour jusqu'à celle d'aujourd'hui, en ne comptant que les jours de la période.
  - `List<TrackerStats> computeStats(List<IndexedEntry> rows, List<Tracker> trackers, StatsPeriod period, DateTime today)` — un élément par suivi `TrackerType.number`, dans l'ordre de `trackers`.

- [ ] **Step 1: Write the failing tests** dans `test/stats_test.dart`, avec une fabrique `IndexedEntry` minimale (`row(date, trackers)`), `today = DateTime(2026, 12, 17)` (jeudi) sauf indication :
  - `month` : Sport 30 le 2 déc., 45 le 3 déc. et 15 le 3 déc. (autre entrée) → `total == 90`, `activeDays == 2`, `weeklyTotals` par semaine (semaine du 30 nov. : 90, celles des 7 et 14 déc. : 0), `weeklyActiveDays == [2, 0, 0]`.
  - Période précédente en `month` : du 1er au 17 nov. incluse, 18 nov. exclue.
  - Régularité : somme du jour = 0 ou négative ne compte pas ; texte « beaucoup » ignoré (total inchangé).
  - Changement d'année : `today = DateTime(2027, 1, 10)`, `month` → précédente = 1er au 10 déc. 2026.
  - Fin de mois : `today = DateTime(2026, 3, 31)`, `month` → précédente = 1er au 28 févr. 2026 (clamp).
  - `year` : `today = 2026-12-17` → courante du 1er janv. 2026 au 17 déc. ; précédente du 1er janv. 2025 au 17 déc. 2025 ; `weeklyTotals.length` entre 50 et 53.
  - Suivi texte absent du résultat ; suivi défini sans aucune valeur → carte avec `isEmpty == true` ; valeur d'un suivi supprimé du `journal.yaml` ignorée.
  - Date au format d'une entrée avec décalage (`2026-12-16T23:30:45-05:00`) : jour = `2026-12-16`.
- [ ] **Step 2: Run** `nix-shell --run 'flutter test test/stats_test.dart'`. Expected: échec (fichier absent).
- [ ] **Step 3: Implement** `lib/stats.dart`. Approche : construire, par suivi, une `Map<String, num>` jour (`'aaaa-mm-jj'`) → somme à partir de `row.date.substring(0, 10)` et des valeurs `num` ; calculer les bornes en clés `aaaa-mm-jj` (comparaison de chaînes) avec `DateTime(y, m − n, 1)` (Dart normalise les mois hors 1..12) et `DateTime(y, m + 1, 0).day` pour le clamp ; parcourir les jours de la période courante pour remplir les semaines (index de semaine = nombre de jours depuis le lundi de la semaine du premier jour, divisé par 7 ; utiliser `DateTime.utc` pour éviter les décalages d'heure d'été).
- [ ] **Step 4: Run** `nix-shell --run 'flutter test test/stats_test.dart'`. Expected: PASS.
- [ ] **Step 5: Commit** `feat: calcul des statistiques des suivis`

### Task 3: L'écran Statistiques

**Files:**
- Create: `lib/screens/stats_screen.dart`
- Modify: `lib/screens/list_screen.dart` (bouton dans l'AppBar, avant « Réglages »)
- Test: `test/screens_test.dart`

**Interfaces:**
- Consumes: `computeStats`, `StatsPeriod`, `TrackerStats` (Task 2) ; `JournalIndex.watchEntries()` ; `JournalSettings(root).read().trackers` ; `formatNumber`, `SettingsPage`-style structure de `lib/widgets.dart` si elle convient (sinon `Scaffold` + `contentWidth` comme `ReadScreen`).
- Produces: `class StatsScreen extends StatefulWidget { const StatsScreen({super.key, required this.index, required this.root}); final JournalIndex index; final Directory root; }`. Bouton `IconButton(tooltip: 'Statistiques', icon: Icons.bar_chart)` dans la liste.

- [ ] **Step 1: Write the failing tests** dans `test/screens_test.dart` (dossier `root` temporaire, `FakeDevice` existant, écran 1080×2340 à ratio 3 comme les tests existants) :
  - journal avec `.mydiary/journal.yaml` définissant « Dépenses » (nombre, unité €) et « Repas » (texte), deux entrées du mois en cours avec Dépenses 12,5 et 7 : ouvrir `Statistiques` depuis la liste montre « Dépenses », « 19,5 € », pas de carte « Repas » ;
  - changer la période (`SegmentedButton` « 3 mois ») recalcule sans erreur ;
  - sans suivi nombre défini : message renvoyant vers Réglages, Suivis ;
  - suivi sans valeur : « Rien noté sur cette période » ;
  - une année de données quotidiennes sur un écran 360 px de large : `tester.takeException()` est `null` (pas de débordement) ;
  - `Semantics` : la carte Sport expose un libellé du type « Sport : 270 min, 5 jours avec une valeur » (chercher par `find.bySemanticsLabel`).
- [ ] **Step 2: Run** `nix-shell --run 'flutter test test/screens_test.dart'`. Expected: échec (bouton absent).
- [ ] **Step 3: Implement** `lib/screens/stats_screen.dart` : `StreamBuilder` sur `widget.index.watchEntries()` + `JournalSettings(root).read().trackers` (lu une fois dans `initState`, erreur `FormatException` affichée comme message) ; `SegmentedButton<StatsPeriod>` (« Mois », « 3 mois », « Année », défaut `month`) ; une `Card` par `TrackerStats` : nom et unité, total en gros, « précédente : … », puis deux rangées de barres dessinées avec `Row` de `Expanded(Container)` à hauteur proportionnelle (une pour `weeklyTotals`, une pour `weeklyActiveDays`, titrées « Total par semaine » et « Jours avec une valeur par semaine »), chaque rangée enveloppée dans un `Semantics(label: …)` qui résume en texte et `ExcludeSemantics` sur le dessin. Barres de largeur flexible : 52 barres tiennent à 360 px. `computeStats(..., DateTime.now())` appelé dans `build`. Dans `list_screen.dart`, ouvrir l'écran avec le garde `_opening` déjà utilisé par `_settings`.
- [ ] **Step 4: Run** `nix-shell --run 'flutter test && flutter analyze'`. Expected: tout vert, aucun message.
- [ ] **Step 5: Commit** `feat: écran des statistiques des suivis`

### Task 4: Vérification finale

**Files:** `README.md` (une ligne dans la liste des fonctions, si elle existe).

- [ ] **Step 1:** `nix-shell --run 'flutter test && flutter analyze && flutter build apk --release --target-platform android-arm64'`. Expected: tout vert, APK construit.
- [ ] **Step 2:** `git status` propre après commit `docs: statistiques dans le README`.
