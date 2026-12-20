# Rappel du soir (étape 4e) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Un rappel quotidien, le soir, à l'heure que l'auteur règle (21 h 00 par défaut), qui se tait si une entrée existe déjà pour le jour même. Téléphone seulement.

**Architecture:** Une fonction pure calcule la date du prochain rappel. Un `refreshReminder` (lib/reminder.dart) lit les réglages et l'index, puis demande à `Device` de programmer ou d'annuler une notification locale. `Device` porte la partie plateforme (plugin `flutter_local_notifications`, permissions) et est remplacé par une fausse dans les tests. `ListScreen` appelle `refreshReminder` après chaque synchronisation de l'index (ouverture, retour au premier plan, enregistrement). Une tuile « Rappel du soir » dans Réglages règle l'interrupteur et l'heure.

**Tech Stack:** Flutter/Dart, `flutter_local_notifications`, `timezone`, `shared_preferences`. Tout passe par `nix-shell --run '...'`.

**Spec:** `docs/superpowers/specs/2026-12-18-journal-etape-4e-design.md`

## Global Constraints

- Textes en français, vouvoiement, sans point d'exclamation. Notification : titre « MyDiary », texte « Et si vous écriviez quelques lignes ce soir ? ».
- Un seul rappel programmé à la fois (identifiant fixe), répété chaque jour (`DateTimeComponents.time`), remplacé à chaque recalcul ; désactivé par défaut ; heure par défaut 21 h 00, réglable à la minute près (sélecteur d'heure 24 h).
- Réglages **propres à l'appareil** (`SharedPreferencesAsync`), jamais dans le dossier du journal. Clés : `rappel.actif`, `rappel.minutes` (minutes depuis minuit, 0 à 1439 ; valeur inconnue → 1260).
- Prochain rappel : s'il existe une entrée pour aujourd'hui (jour = 10 premiers caractères de `IndexedEntry.date`, comme `lib/stats.dart`/`lib/memories.dart`, comparé à la date locale), ou si l'heure d'aujourd'hui est passée ou égale à `now` → demain à l'heure choisie ; sinon aujourd'hui à l'heure choisie.
- Android seulement : `Device.canRemind` vrai sur Android, faux ailleurs ; sur PC la tuile est visible mais inactive avec la mention « Disponible sur le téléphone ».
- La permission de notifications (Android 13+) et celle des alarmes exactes ne sont demandées qu'à l'activation de l'interrupteur. Refus de notifications → l'interrupteur reste éteint avec un message. Alarmes exactes refusées → rappel programmé quand même, avec la mention que l'heure peut varier de quelques minutes.
- Aucune permission réseau ; permissions Android ajoutées : `POST_NOTIFICATIONS`, `RECEIVE_BOOT_COMPLETED`, `SCHEDULE_EXACT_ALARM` (le constructeur vérifie dans la documentation du plugin et d'Android si `USE_EXACT_ALARM` est plus adaptée et justifie son choix dans le rapport).
- Après chaque tâche : `flutter analyze` sans message et `flutter test` verts ; ne pas laisser `dart format` toucher d'autres fichiers ; les tests ne dépendent pas de la date réelle (horloge injectée via `Device.now()`).

## Review Focus

- Entrée écrite aujourd'hui avant l'heure → prochain rappel demain ; aucune entrée et heure passée → demain ; heure exactement égale à maintenant → demain ; 23 h 59 → minuit passé ; changement d'heure (jour de 23 h ou 25 h) : l'heure locale visée reste correcte.
- Désactiver annule la notification ; réactiver reprogramme ; changer l'heure reprogramme ; supprimer toutes les entrées du jour (corbeille) ré-arme le rappel du jour à la prochaine synchro.
- Redémarrage du téléphone : le récepteur de démarrage du plugin est déclaré dans le manifeste (sinon le rappel est perdu) ; toucher la notification ouvre l'appli sans planter ni contourner le verrouillage.
- Index pas encore synchronisé au moment du calcul (liste vide au démarrage) : ne pas programmer un rappel d'aujourd'hui à tort alors que l'entrée existe — vérifier l'ordre (programmer après la fin de `index.sync`).
- Permissions refusées ou retirées dans les réglages d'Android après coup : l'appli ne plante pas et la tuile affiche l'état réel.
- Valeurs enregistrées corrompues (`rappel.minutes` = « abc », 5000, -3) → défaut.

---

### Task 1: Calcul, réglages et partie plateforme

**Files:**
- Create: `lib/reminder.dart`
- Modify: `lib/screens/setup_screen.dart` (classe `Device`), `pubspec.yaml` (dépendances), `android/app/src/main/AndroidManifest.xml`, `lib/main.dart` (initialisation du plugin sur Android avant `runApp`)
- Test: `test/reminder_test.dart`

**Interfaces:**
- Produces:
  - `DateTime nextReminder({required DateTime now, required int minutes, required bool entryToday})` (voir règle ci-dessus ; résultat en heure locale).
  - `class ReminderSettings { const ReminderSettings({this.enabled = false, this.minutes = 1260}); final bool enabled; final int minutes; }` (égalité par valeur).
  - Dans `Device` : `bool get canRemind` (`Platform.isAndroid`) ; `Future<ReminderSettings> reminderSettings()` ; `Future<void> saveReminderSettings(ReminderSettings s)` ; `Future<ReminderPermission> requestReminderPermission()` avec `enum ReminderPermission { granted, grantedInexact, denied }` (`grantedInexact` = notifications autorisées, alarmes exactes refusées) ; `Future<void> scheduleReminder(DateTime at)` ; `Future<void> cancelReminder()` ; `Future<void> initReminders()` (appelée par `main()` sur Android).
  - `Future<void> refreshReminder(Device device, List<IndexedEntry> rows)` dans `lib/reminder.dart` : si `!device.canRemind` ou réglage désactivé → `cancelReminder()` ; sinon `scheduleReminder(nextReminder(now: device.now(), minutes: …, entryToday: …))`. Ne lève jamais (capture et ignore une erreur de plateforme).

- [ ] **Step 1: Write the failing tests** (`test/reminder_test.dart`) : `nextReminder` : heure future sans entrée → aujourd'hui ; heure future avec entrée aujourd'hui → demain ; heure passée → demain ; heure == now → demain ; `minutes` 1439 et 0 ; passage mensuel et annuel (31 déc. → 1er janv.) ; jour de changement d'heure (26 oct. 2026, 29 mars 2026, `DateTime` locaux) → l'heure locale visée est conservée (`hour`/`minute` du résultat). `refreshReminder` avec une fausse `Device` (sous-classe de test enregistrant les appels `scheduleReminder`/`cancelReminder`, `now()` fixé, `canRemind` réglable) : désactivé → annule, rien de programmé ; activé sans entrée → programme aujourd'hui 21 h ; activé avec entrée aujourd'hui (ligne `IndexedEntry` de date du jour) → programme demain ; `canRemind` faux → annule ; une entrée d'hier ou de demain ne compte pas ; date illisible dans une ligne (`''`, `'2026-12'`, `'2026-02-30'`) ne plante pas et ne compte pas ; une exception de `scheduleReminder` est avalée. Réglages : lecture/écriture avec `SharedPreferencesAsync` en mémoire (même mise en place que `test/appearance_test.dart`), `rappel.minutes` = 'abc', '5000', '-3' → 1260.
- [ ] **Step 2: Run** `nix-shell --run 'flutter test test/reminder_test.dart'`. Expected: échec de compilation.
- [ ] **Step 3: Implement** : fonctions pures et `refreshReminder` dans `lib/reminder.dart` ; méthodes de `Device` (réelles : `flutter_local_notifications` avec `zonedSchedule` en `AndroidScheduleMode.exactAllowWhileIdle` si les alarmes exactes sont autorisées, sinon `inexactAllowWhileIdle` ; date convertie en `tz.TZDateTime` à partir de l'instant UTC pour ne pas dépendre d'une base de fuseaux ; canal « Rappel du soir » ; notification qui, touchée, ouvre l'appli) ; dépendances `flutter_local_notifications` et `timezone` ; manifeste (permissions et récepteurs de démarrage/planification du plugin, d'après sa documentation actuelle — vérifier avec Context7) ; `main()` appelle `device.initReminders()` avant `runApp`.
- [ ] **Step 4: Run** `nix-shell --run 'flutter test && flutter analyze && flutter build apk --release --target-platform android-arm64'`. Expected: vert et APK construit.
- [ ] **Step 5: Commit** `feat: calcul et programmation du rappel du soir`

### Task 2: La tuile « Rappel du soir » et le câblage

**Files:**
- Modify: `lib/screens/list_screen.dart` (appel de `refreshReminder` à la fin de `_sync`, après `index.sync`), `lib/screens/settings_screen.dart` (tuile), `README.md`
- Test: `test/screens_test.dart`

**Interfaces:**
- Consumes: Task 1.
- Produces: tuile `SwitchListTile` « Rappel du soir » avec sous-titre (heure choisie ou état) et bouton d'heure.

- [ ] **Step 1: Write the failing tests** (harnais existant, `FakeDevice` étendu avec les méthodes de rappel et `canRemind` réglable, `now()` fixé à une date fixe) : après la première synchro de la liste avec le rappel activé et sans entrée aujourd'hui → `scheduleReminder` reçoit aujourd'hui 21 h ; une entrée datée d'aujourd'hui dans le journal → demain ; enregistrer une entrée aujourd'hui via l'éditeur (la liste se resynchronise) → reprogrammé pour demain ; Réglages : activer l'interrupteur appelle `requestReminderPermission` puis programme ; permission refusée → interrupteur éteint et message ; `grantedInexact` → activé avec la mention d'heure approximative ; changer l'heure via le sélecteur (`showTimePicker`, saisie 24 h) reprogramme à l'heure choisie ; désactiver appelle `cancelReminder` ; `canRemind` faux → tuile inactive avec « Disponible sur le téléphone » ; l'heure par défaut affichée est « 21:00 » ; aucun débordement à 360 px.
- [ ] **Step 2: Run** `nix-shell --run 'flutter test test/screens_test.dart --plain-name "Rappel"'`. Expected: échec.
- [ ] **Step 3: Implement** : `_sync` de `ListScreen` appelle `refreshReminder(widget.device, rows)` avec les lignes de l'index après `index.sync` (lire une fois `index.watchEntries().first` ou la requête déjà utilisée ; ne pas programmer avant la fin de la synchro) ; la tuile dans `settings_screen.dart` (placée après « Apparence ») lit/écrit `reminderSettings`, déclenche `refreshReminder` à chaque changement (la liste du journal est connue via l'`index` que `SettingsScreen` reçoit ou via un callback `onRemind` fourni par `ListScreen` — choix du constructeur, en gardant les écrans testables) ; README : section « Rappel du soir » de quelques lignes (téléphone seulement, permissions, limite Syncthing).
- [ ] **Step 4: Run** `nix-shell --run 'flutter test && flutter analyze'`. Expected: vert.
- [ ] **Step 5: Commit** `feat: tuile Rappel du soir`

### Task 3: Vérification finale

- [ ] **Step 1:** `nix-shell --run 'flutter test && flutter analyze && flutter build apk --release --target-platform android-arm64'`. Expected: tout vert, APK construit. La vérification sur le téléphone (notification réelle à l'heure) reste à faire par l'auteur.
