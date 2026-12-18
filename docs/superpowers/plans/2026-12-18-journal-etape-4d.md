# Personnalisation de l'apparence (étape 4d) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Réglages d'apparence propres à chaque appareil : thème (Système, Clair, Sombre), couleur d'accentuation, police du texte du journal (huit au choix), taille du texte (14 à 26).

**Architecture:** `lib/appearance.dart` porte les valeurs (`Appearance`), les catalogues (`accents`, `fonts`) et un `AppearanceController` (`ChangeNotifier`) qui enregistre dans `SharedPreferencesAsync`. `MyDiaryApp` reconstruit son `MaterialApp` à chaque changement ; `proseStyle(context)` lit police et taille dans une `ThemeExtension`. Un nouvel écran « Apparence » (Réglages) règle le tout avec aperçu.

**Tech Stack:** Flutter/Dart, `shared_preferences` (déjà dépendance), polices TTF incluses dans `assets/fonts/`. Tout passe par `nix-shell --run '...'`.

**Spec:** `docs/superpowers/specs/2026-12-18-journal-etape-4d-design.md`

## Global Constraints

- Textes en français, vouvoiement, sans point d'exclamation.
- Réglages **propres à l'appareil** : `SharedPreferencesAsync`, jamais dans le dossier du journal ; aucun nouveau paquet.
- Défauts = apparence actuelle : `ThemeMode.system`, accent `vert-bleu` (clair `0xFF2F5D62`, sombre `0xFF93C3C6`), police `literata`, taille `18`.
- Taille : de 14 à 26, par pas de 1. Valeur enregistrée inconnue ou hors bornes → défaut.
- Huit polices, toutes OFL avec accents français ; fichiers et licence dans `assets/fonts/` (`OFL-<Nom>.txt`), pris dans `https://raw.githubusercontent.com/google/fonts/main/ofl/` : `atkinsonhyperlegible/AtkinsonHyperlegible-Regular.ttf` et `-Italic.ttf` ; `lora/Lora[wght].ttf` et `Lora-Italic[wght].ttf` ; `caveat/Caveat[wght].ttf` ; `kalam/Kalam-Regular.ttf` ; `patrickhand/PatrickHand-Regular.ttf` ; `shantellsans/ShantellSans[BNCE,INFM,SPAC,wght].ttf` ; chaque `OFL.txt` du même dossier. Renommer sans crochets (ex. `Lora.ttf`, `Lora-Italic.ttf`, `Caveat.ttf`, `ShantellSans.ttf`). Familles Flutter : `Literata`, `SourceSans3`, `AtkinsonHyperlegible`, `Lora`, `Caveat`, `Kalam`, `PatrickHand`, `ShantellSans`. L'interface reste en `SourceSans3`.
- Accents : six couleurs (Vert-bleu, Bleu, Violet, Rose, Orange, Vert), chacune avec une valeur pour le papier clair et une pour le fond sombre ; contraste ≥ 4,5:1 avec le papier (`0xFFF7F2E7` clair, `0xFF1B1A17` sombre).
- Accessible : libellés sur chaque choix, curseur qui annonce sa valeur.
- Après chaque tâche : `flutter analyze` sans message et `flutter test` verts ; ne pas laisser `dart format` toucher d'autres fichiers ; un test qui utilise `chmod` ou un chemin Windows est ignoré sous Windows.

## Review Focus

- Préférences corrompues ou inconnues (taille « abc », accent supprimé, thème inconnu) : défaut, sans plantage ; premier lancement sans rien d'enregistré.
- Changement de thème, d'accent, de police ou de taille appliqué immédiatement à toute l'appli (liste, lecture, éditeur, conflits) sans redémarrer, et relu au lancement suivant ; pas de flash de l'ancien thème au démarrage.
- Contraste de chaque accent sur papier clair et sombre (calculé dans un test, pas à l'œil) ; texte du bouton ou du fond d'accent lisible.
- Police manquante dans `pubspec.yaml` ou fichier absent : un test échoue (famille déclarée + fichier présent).
- Taille extrême (14 et 26) : l'éditeur et la lecture ne débordent pas sur 360 px de large ; combinée à l'échelle de texte du système.
- « Rétablir » remet les quatre valeurs par défaut et les enregistre ; l'aperçu reflète police, taille et accent choisis.

---

### Task 1: Les valeurs, les catalogues et l'enregistrement

**Files:**
- Create: `lib/appearance.dart`, `assets/fonts/` (polices et `OFL-*.txt`), modify `pubspec.yaml` (familles)
- Test: `test/appearance_test.dart`

**Interfaces:**
- Produces:
  - `class AccentColor { const AccentColor(this.id, this.name, this.light, this.dark); final String id, name; final Color light, dark; }` ; `const accents = [...]` (6, le premier `vert-bleu`) ; `AccentColor accentFor(String id)` (défaut si inconnu).
  - `class FontChoice { const FontChoice(this.id, this.name, this.family, {this.handwritten = false}); ... }` ; `const fonts = [...]` (8, le premier `literata`) ; `FontChoice fontFor(String id)`.
  - `class Appearance { const Appearance({this.mode = ThemeMode.system, this.accent = 'vert-bleu', this.font = 'literata', this.size = 18}); final ThemeMode mode; final String accent, font; final double size; static const minSize = 14.0, maxSize = 26.0; Appearance copyWith({...}); }` (égalité par valeur).
  - `class AppearanceController extends ChangeNotifier { AppearanceController({Appearance initial = const Appearance(), SharedPreferencesAsync? prefs}); static Future<AppearanceController> load([SharedPreferencesAsync? prefs]); Appearance get value; Future<void> set(Appearance a); Future<void> reset(); }` — `prefs == null` : rien n'est enregistré (tests, démarrage sans préférences) ; clés `apparence.theme`, `apparence.accent`, `apparence.police`, `apparence.taille`.
  - `class AppearanceScope extends InheritedNotifier<AppearanceController> { ...; static AppearanceController of(BuildContext) }`.

- [ ] **Step 1: Write the failing tests** dans `test/appearance_test.dart` : défauts ; `set` puis `load` sur le même `SharedPreferencesAsync` en mémoire (voir comment les tests existants ou la doc `shared_preferences` mettent en place `SharedPreferencesAsyncPlatform` en mémoire) redonne les valeurs ; valeurs inconnues (`apparence.taille` = `'abc'`, hors bornes `99`, accent `'zzz'`, thème `'zzz'`) → défauts ; `reset()` enregistre les défauts et notifie ; `set` notifie ses écouteurs ; contraste de chaque accent avec le papier ≥ 4,5 (formule de luminance relative WCAG, fonction de test) en clair et en sombre ; chaque famille de `fonts` est déclarée dans `pubspec.yaml` (lire le fichier) et chaque `asset:` listé existe ; chaque police du catalogue a son fichier `OFL-<Nom>.txt` ; `fonts.length == 8`, `accents.length == 6`, ids uniques.
- [ ] **Step 2: Run** `nix-shell --run 'flutter test test/appearance_test.dart'`. Expected: échec de compilation (fichier absent).
- [ ] **Step 3: Implement** : télécharger les polices et licences listées (curl, en `-f` ; vérifier chaque fichier téléchargé : taille plausible, signature TTF `00 01 00 00` ou `true`/`OTTO`, licence contenant « SIL OPEN FONT LICENSE ») ; déclarer les familles dans `pubspec.yaml` (italique en `style: italic`) ; écrire `lib/appearance.dart` (teintes des accents à choisir pour passer le contraste ; valeurs `vert-bleu` imposées ci-dessus).
- [ ] **Step 4: Run** le test ciblé puis `nix-shell --run 'flutter test && flutter analyze'`. Expected: vert.
- [ ] **Step 5: Commit** `feat: valeurs et enregistrement de l'apparence, huit polices`

### Task 2: L'apparence appliquée à toute l'appli

**Files:**
- Modify: `lib/theme.dart`, `lib/main.dart`
- Test: `test/screens_test.dart` (ou `test/theme_test.dart` pour la partie pure)

**Interfaces:**
- Consumes: Task 1.
- Produces: `ThemeData carnetTheme(Brightness brightness, [Appearance appearance = const Appearance()])` (accent selon la luminosité) ; `class ProseTheme extends ThemeExtension<ProseTheme> { ProseTheme(this.family, this.size); ... }` ajoutée par `carnetTheme` ; `proseStyle(BuildContext)` lit cette extension (famille, taille), avec repli `Literata`/18 si absente ; `MyDiaryApp({..., AppearanceController? appearance})`.

- [ ] **Step 1: Write the failing tests** : `carnetTheme(Brightness.light, Appearance(accent: 'bleu'))` a `colorScheme.primary` égal à la valeur claire de l'accent ; sombre → valeur sombre ; défaut = couleurs actuelles (`0xFF2F5D62` / `0xFF93C3C6`) ; `proseStyle` donne `fontFamily`/`fontSize` de l'extension, repli sans extension ; test d'écran : `MyDiaryApp(appearance: AppearanceController(initial: Appearance(font: 'caveat', size: 24, mode: ThemeMode.dark)))` ouvert sur une entrée en lecture → le texte du journal a `Caveat` et 24, le `MaterialApp` est sombre ; changer `controller.set(...)` pendant que l'écran est ouvert applique la nouvelle taille sans redémarrer ; la vue d'un conflit et l'éditeur utilisent aussi la taille choisie ; 14 et 26 sur 360 px sans exception.
- [ ] **Step 2: Run** les tests ciblés. Expected: échec.
- [ ] **Step 3: Implement** : `carnetTheme` prend l'accent (remplace `accent` en dur) et ajoute `extensions: [ProseTheme(...)]` ; `MyDiaryApp` : `late final _appearance = widget.appearance ?? AppearanceController();` (dispose seulement s'il l'a créé), `build` enveloppe `MaterialApp` dans `ListenableBuilder(listenable: _appearance, ...)` avec `themeMode`, `theme`, `darkTheme`, et place `AppearanceScope(notifier: _appearance, child: LockGate(...))` dans `builder` (au-dessus du Navigator, pour que tous les écrans le trouvent) ; `main()` : `final appearance = await AppearanceController.load();` avant `runApp` et le passe à `MyDiaryApp`. `DateHeader` (`widgets.dart`, titre décoratif en `serif`) reste inchangé.
- [ ] **Step 4: Run** `nix-shell --run 'flutter test && flutter analyze'`. Expected: vert.
- [ ] **Step 5: Commit** `feat: l'apparence choisie s'applique à toute l'appli`

### Task 3: L'écran « Apparence »

**Files:**
- Create: `lib/screens/appearance_screen.dart`
- Modify: `lib/screens/settings_screen.dart` (tuile « Apparence » avant « Suivis »), `README.md`
- Test: `test/screens_test.dart`

**Interfaces:**
- Consumes: `AppearanceScope.of(context)`, `accents`, `fonts`, `Appearance`, `proseStyle`.
- Produces: `class AppearanceScreen extends StatelessWidget/StatefulWidget` (sans paramètre requis).

- [ ] **Step 1: Write the failing tests** (harnais du groupe `statistiques`, écran 1080×2340 à ratio 3) : Réglages → « Apparence » ouvre l'écran ; choisir « Sombre » met l'appli en thème sombre et l'enregistre dans le contrôleur ; choisir l'accent « Bleu » change `colorScheme.primary` ; choisir « Caveat » change la police de l'aperçu ; déplacer le curseur change la taille de l'aperçu (de 18 à une autre valeur, bornes 14 et 26 respectées) et son libellé sémantique annonce la valeur ; chaque nom de police est écrit dans sa propre famille ; les manuscrites portent la mention « manuscrite » (texte ou sous-titre) ; « Rétablir » remet les défauts ; l'aperçu contient des accents et des chiffres (« Été à Noël, 12 345 » ou équivalent) ; rien de plus de 360 px de large ne déborde (`takeException()` nul).
- [ ] **Step 2: Run** `nix-shell --run 'flutter test test/screens_test.dart --plain-name "Apparence"'`. Expected: échec.
- [ ] **Step 3: Implement** `lib/screens/appearance_screen.dart` (même structure que `lib/screens/trackers_screen.dart`/`SettingsPage` pour la page ; `SegmentedButton<ThemeMode>` pour le thème ; pastilles de couleur avec `Semantics(label: nom, selected: …)` pour l'accent ; liste radio des polices, chaque nom dans sa famille et mention « manuscrite » pour les `handwritten` ; `Slider` de 14 à 26, `divisions: 12`, `semanticFormatterCallback`, valeur affichée ; aperçu dans une carte avec `proseStyle`-équivalent construit depuis les valeurs du contrôleur ; bouton « Rétablir »). Chaque modification appelle `controller.set` (enregistrement immédiat). Ajouter dans `README.md` une section « Apparence » de trois lignes (réglages propres à l'appareil, huit polices, taille).
- [ ] **Step 4: Run** `nix-shell --run 'flutter test && flutter analyze'`. Expected: vert.
- [ ] **Step 5: Commit** `feat: écran Apparence`

### Task 4: Vérification finale

- [ ] **Step 1:** `nix-shell --run 'flutter test && flutter analyze && flutter build apk --release --target-platform android-arm64'`. Expected: tout vert, APK construit (≈ +2,8 Mo).
