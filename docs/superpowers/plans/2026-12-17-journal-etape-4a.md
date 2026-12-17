# Journal étape 4a : modèles et suivis — plan d'implémentation

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Commencer une entrée à partir d'un modèle et y saisir des suivis personnalisés.

**Architecture:** Les valeurs vont dans la clé `suivis` de l'en-tête. La liste des suivis et les modèles vivent dans `.mydiary/`, gérés par une classe `JournalSettings` entièrement synchrone (les tests d'écran n'attendent pas les vraies E/S).

**Tech Stack:** Flutter 3.50.1, `yaml` et `path` déjà présents.

**Spec:** `docs/superpowers/specs/2026-12-17-journal-etape-4a-design.md`

## Global Constraints

- Aucune nouvelle dépendance ; aucune autorisation INTERNET ; textes en français.
- Trois plateformes (Android, Linux, Windows) ; chemins relatifs en `/` ; commandes via `nix-shell --run '...'`.
- Ne jamais écraser un texte tapé, rendre illisible une entrée existante, ni perdre une valeur.
- Rien n'est effacé : ce qui est supprimé ou écarté va dans `.corbeille/`.
- Écritures par fichier temporaire `*.tmp` puis renommage ; un dossier de journal disparu n'est jamais recréé.
- Branche `etape-4` ; pas de fusion dans `main` sans accord de l'auteur.

## Review Focus

- `journal.yaml` illisible (édité à la main, à moitié synchronisé) : message, fichier intact, on peut écrire quand même (tâches 2 et 3).
- Brouillon d'avant cette version, sans `suivis` ni `template` : repris sans erreur (tâche 1).
- Nom de modèle impossible sur un des trois systèmes (`a/b`, `10:30`, `nul`, `.x`, doublon à la casse près) : refusé avec message (tâche 2).
- Valeur existante en texte pour un suivi devenu `nombre` : conservée, ne bloque pas l'enregistrement (tâche 3).
- « 1 234,5 » avec espaces insécables, « 12, », « abc », « 1e999 » : lu ou refusé, jamais enregistré faux (tâche 3).

---

### Task 1: Format des suivis (entrée et brouillon)

**Files:**
- Modify: `lib/entry.dart`, `lib/drafts.dart`
- Test: `test/entry_test.dart`, `test/drafts_test.dart`

**Interfaces:**
- Produces: `Map<String, Object> Entry.trackers` (valeurs `num` ou `String`, paramètre nommé `trackers`) ; `String? Draft.template` (paramètre nommé), texte du modèle inséré.

- [ ] **Step 1: Tests**
  - `parseEntry('---\nsuivis: {"Dépenses": 12.50, "Repas": "riz"}\n---\nx')` : `raw` faux, `trackers == {'Dépenses': 12.5, 'Repas': 'riz'}`, `extra` vide.
  - `serializeEntry` puis `parseEntry` : mêmes `trackers` (noms avec accents, `:`, guillemets) ; map vide : pas de ligne `suivis`.
  - `suivis: 3`, `suivis: {a: [1]}`, `suivis: {a: true}`, `suivis: {a: .nan}` : `raw` vrai.
  - Brouillon : `trackers` et `template` survivent à `write`/`read` ; un JSON sans ces clés est repris avec `{}` et `null`.
- [ ] **Step 2:** `flutter test test/entry_test.dart test/drafts_test.dart` : échec.
- [ ] **Step 3:** Implémenter. `parseEntry` retire `suivis` de `extra` avant le contrôle `_lossy`. `Entry.trackers` est transmis partout où une `Entry` est reconstruite (`JournalStore.save` compris).
- [ ] **Step 4:** `flutter test` : passe. Test à ajouter dans `test/journal_store_test.dart` : `save` conserve `trackers`.
- [ ] **Step 5:** Commit `feat: suivis dans l'en-tête des entrées`.

### Task 2: Réglages du journal (`.mydiary/`)

**Files:**
- Create: `lib/journal_settings.dart`, `test/journal_settings_test.dart`
- Modify: `lib/backup.dart` (rendre `_windowsBad` public : `windowsBad`), `lib/journal_store.dart` (commentaire « Seul code qui écrit »)
- Test: `test/backup_test.dart`

**Interfaces:**
- Produces:
  - `enum TrackerType { number, text }` ; `class Tracker { String name; TrackerType type; String? unit; }`
  - `class JournalConfig { List<Tracker> trackers; String? defaultTemplate; }`
  - `class JournalSettings { JournalSettings(Directory root);`
    `JournalConfig read();` (`FormatException` si le fichier principal est illisible)
    `void update(JournalConfig Function(JournalConfig) change);`
    `Map<String, String> templates();` (nom → texte)
    `void saveTemplate(String name, String text, {String? original});` (`original` nul : création ; sinon le texte lu à l'ouverture, et `TemplateChanged` si le fichier diffère)
    `void deleteTemplate(String name); }`
  - `String? templateNameError(String name)` ; `const Map<String, String> builtInTemplates` (quatre entrées, textes copiés de la spec, « Modèles fournis »).

Format de `journal.yaml` :

```yaml
suivis:
  - {nom: "Dépenses", type: nombre, unite: "€"}
  - {nom: "Repas", type: texte}
modele: "Le soir"
```

Clé `modele` absente : « Le soir ». Chaîne vide : aucun (`defaultTemplate == null`).

- [ ] **Step 1: Tests**
  - Dossier neuf : `read()` sans suivi, défaut « Le soir » ; `templates()` = les quatre ; rien n'est écrit (`.mydiary` n'existe pas).
  - `update` puis `read` : mêmes suivis, unités, accents, « aucun » modèle par défaut.
  - `journal.sync-conflict-20261217-101500-ABC2DEF.yaml` à côté : `read()` réunit les suivis par nom (le principal l'emporte), défaut du principal ; après `update`, la copie est dans `.corbeille/.mydiary/`.
  - Principal illisible : `read` et `update` lèvent `FormatException`, octets inchangés. Copie en conflit illisible : ignorée et laissée en place.
  - Première modification d'un modèle : les quatre fichiers existent. `deleteTemplate` : fichier dans `.corbeille/.mydiary/modeles/`. Les quatre supprimés : `templates()` vide.
  - `saveTemplate` sans `original` sur un nom existant, même à la casse près : `FileSystemException`, contenu intact.
  - `templateNameError` non nul pour `''`, `'a/b'`, `r'a\b'`, `'10:30'`, `'nul'`, `'.x'`, `'x.'` ; nul pour `'Le soir'`.
  - Racine absente : `update` et `saveTemplate` lèvent, rien n'est créé.
  - `createBackup` contient `.mydiary/journal.yaml` et un modèle.
- [ ] **Step 2:** `flutter test test/journal_settings_test.dart` : échec.
- [ ] **Step 3:** Implémenter ; lecture avec `loadYaml`, écriture avec `jsonEncode` pour chaque chaîne.
- [ ] **Step 4:** `flutter test && flutter analyze` : passe.
- [ ] **Step 5:** Commit `feat: réglages du journal, suivis et modèles`.

### Task 3: Saisir et afficher les suivis

**Files:**
- Modify: `lib/screens/edit_screen.dart`, `lib/screens/read_screen.dart`, `lib/screens/conflict_screen.dart`, `lib/widgets.dart`
- Test: `test/screens_test.dart`

**Interfaces:**
- Consumes: `Entry.trackers`, `JournalSettings.read()`, `Tracker`.
- Produces: `num? parseNumber(String)`, `String formatNumber(num)` (virgule, pas de `,0`), `class TrackerValues extends StatelessWidget` (`values`, `trackers`), dans `widgets.dart` ; `EditScreen` reçoit `List<Tracker> trackers`.

- [ ] **Step 1: Tests**
  - `parseNumber` : `'12,50'` → 12.5 ; `'1 234,5'` et insécables → 1234.5 ; `'45'` → `int` ; `'12,'` → 12 ; `''`, `'abc'`, `'1e999'`, `'NaN'` → `null`.
  - Saisie de « Dépenses » (champ `Key('suivi-Dépenses')`) puis enregistrement : le fichier contient `suivis: {"Dépenses":12.5}` ; champ vidé : pas de clé.
  - « abc » : message `« Dépenses » n'est pas un nombre.`, rien d'enregistré, brouillon gardé avec « abc ».
  - Entrée existante avec `"Sport": "une heure"` pour un suivi devenu nombre, texte modifié : enregistrée, valeur intacte.
  - Valeur sans définition : affichée dans l'éditeur, conservée.
  - Lecture : « Dépenses : 12,5 € ». Écran des conflits : les valeurs des deux versions sont visibles.
  - `journal.yaml` illisible : message `Liste des suivis illisible.`, l'entrée s'écrit et garde ses valeurs.
- [ ] **Step 2:** `flutter test test/screens_test.dart` : échec.
- [ ] **Step 3:** Implémenter. Champs sous les étiquettes et personnes. Une saisie non lisible reste en `String` dans `trackers` ; l'enregistrement est bloqué si un suivi `nombre` porte une `String` illisible **différente** de celle de `parseEntry(draft.original)`.
- [ ] **Step 4:** `flutter test && flutter analyze` : passe.
- [ ] **Step 5:** Commit `feat: saisie et lecture des suivis`.

### Task 4: Modèles dans l'éditeur

**Files:**
- Modify: `lib/screens/edit_screen.dart`
- Test: `test/screens_test.dart`

**Interfaces:**
- Consumes: `JournalSettings.templates()`, `read().defaultTemplate`, `Draft.template`.
- Produces: `EditScreen` reçoit `Map<String, String> templates`.

Une entrée est « intacte » si elle est neuve, que `template != null`, que le texte égale `template`, et qu'elle n'a ni humeur, ni étiquette, ni personne, ni suivi, ni pièce jointe.

- [ ] **Step 1: Tests**
  - Nouvelle entrée : le texte est celui de « Le soir ». Entrée existante : texte inchangé, pas de bouton « Modèle ».
  - Intacte : retour ou Ctrl+S ne crée ni fichier ni brouillon. Modifiée puis remise à l'état intact : le brouillon est effacé.
  - « Modèle » → autre modèle sur texte intact : remplacé ; après saisie : ajouté à la fin après une ligne vide, saisie intacte ; « Aucun » : vide un texte intact, ne touche pas un texte saisi.
  - Défaut « aucun », ou défaut supprimé : entrée vide. Un brouillon repris garde son texte.
- [ ] **Step 2:** `flutter test test/screens_test.dart` : échec.
- [ ] **Step 3:** Implémenter ; bouton `Icons.description_outlined`, info-bulle « Modèle », dans la barre du bas. Adapter les tests existants qui supposent une entrée neuve vide (journal de test avec `modele: ""`).
- [ ] **Step 4:** `flutter test && flutter analyze` : passe.
- [ ] **Step 5:** Commit `feat: modèles à la création d'une entrée`.

### Task 5: Réglages à l'écran

**Files:**
- Create: `lib/screens/trackers_screen.dart`, `lib/screens/templates_screen.dart`
- Modify: `lib/screens/settings_screen.dart`, `README.md`
- Test: `test/screens_test.dart`

**Interfaces:**
- Consumes: `JournalSettings`, `templateNameError`.
- Produces: `TrackersScreen({required Directory root})`, `TemplatesScreen({required Directory root})`, ouverts par les tuiles « Suivis » et « Modèles » des réglages.

- [ ] **Step 1: Tests**
  - Créer « Sport » (Nombre, « min ») : présent dans `journal.yaml` et proposé dans une nouvelle entrée. Nom vide ou déjà pris (casse ignorée) : refusé.
  - Supprimer un suivi (après confirmation) : retiré de la liste, les entrées ne changent pas.
  - Créer, modifier, supprimer un modèle (après confirmation) ; choisir le défaut, « Aucun » compris ; nom invalide : message de `templateNameError`.
  - `journal.yaml` illisible : message, aucune action d'ajout.
  - Échap revient aux réglages ; les boutons ont des info-bulles.
  - Modèle modifié ailleurs pendant la saisie (`TemplateChanged`) : message, le texte tapé reste à l'écran, rien n'est écrasé. Les quatre modèles fournis s'affichent dans l'ordre de la spec.
- [ ] **Step 2:** `flutter test test/screens_test.dart` : échec.
- [ ] **Step 3:** Implémenter en reprenant la structure de `settings_screen.dart` (`contentWidth`, Échap, `FocusScope`). Pas de renommage.
- [ ] **Step 4:** README : modèles, suivis, dossier `.mydiary/`.
- [ ] **Step 5:** `flutter test && flutter analyze && flutter build linux && flutter build apk --release` : passent.
- [ ] **Step 6:** Commit `feat: réglages des suivis et des modèles`.
