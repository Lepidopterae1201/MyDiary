import 'dart:async';
import 'dart:io';
import 'dart:ui' show AppExitResponse;

import 'package:archive/archive.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:my_diary/appearance.dart';
import 'package:my_diary/backup.dart';
import 'package:my_diary/drafts.dart';
import 'package:my_diary/entry.dart';
import 'package:my_diary/journal_index.dart';
import 'package:my_diary/journal_settings.dart';
import 'package:my_diary/journal_store.dart';
import 'package:my_diary/main.dart';
import 'package:my_diary/reminder.dart';
import 'package:my_diary/screens/edit_screen.dart';
import 'package:my_diary/screens/list_screen.dart';
import 'package:my_diary/screens/lock_screen.dart';
import 'package:my_diary/screens/memories_screen.dart';
import 'package:my_diary/screens/read_screen.dart';
import 'package:my_diary/screens/settings_screen.dart';
import 'package:my_diary/screens/setup_screen.dart';
import 'package:my_diary/widgets.dart';
import 'package:path/path.dart' as p;

class FakeDevice extends Device {
  bool access = true;
  String? picked;
  String? saved;
  List<String> files = [];
  String? archive;
  String? backups;
  DateTime? last = DateTime.now();
  int picks = 0;

  @override
  Future<String?> pickArchive() async => archive;
  @override
  Future<DateTime?> lastBackup() async => last;
  @override
  Future<void> saveLastBackup(DateTime date) async => last = date;
  @override
  Future<String?> backupFolder() async => backups;
  @override
  Future<void> saveBackupFolder(String path) async => backups = path;

  bool? askedImages;

  @override
  Future<List<String>> pickFiles({bool images = false}) async {
    askedImages = images;
    return files;
  }

  @override
  Future<bool> hasAccess() async => access;
  @override
  Future<bool> requestAccess() async => access;
  @override
  Future<String?> pickFolder([String title = '']) async {
    picks++;
    return picked;
  }

  @override
  Future<void> saveFolder(String path) async => saved = path;

  // Rappel du soir.
  bool remindable = true;
  ReminderSettings reminder = const ReminderSettings();
  ReminderPermission permission = ReminderPermission.granted;
  final scheduled = <DateTime>[];
  int cancels = 0;
  int permissionAsks = 0;
  bool notifications = true;
  bool exact = true;

  @override
  bool get canRemind => remindable;
  @override
  Future<ReminderSettings> reminderSettings() async => reminder;
  @override
  Future<void> saveReminderSettings(ReminderSettings s) async => reminder = s;
  @override
  Future<ReminderPermission> requestReminderPermission() async {
    permissionAsks++;
    return permission;
  }

  @override
  Future<bool> notificationsAllowed() async => notifications;
  @override
  Future<bool> canScheduleExactReminders() async => exact;
  @override
  Future<void> scheduleReminder(DateTime at) async => scheduled.add(at);
  @override
  Future<void> cancelReminder() async => cancels++;

  // Verrou : Android (système) ou PC (code de l'appli).
  bool system = false;
  bool lock = false;
  bool canAuth = true;
  bool authOk = true;
  int auths = 0;
  String? code;
  int checks = 0;
  bool? secure;
  DateTime clock = DateTime(2026, 12, 17, 12);

  @override
  bool get systemAuth => system;
  @override
  DateTime now() => clock;

  /// Retarde ou fait échouer la lecture de l'état du verrou.
  Completer<void>? lockGate;
  bool lockThrows = false;
  bool secureThrows = false;

  @override
  Future<bool> lockEnabled() async {
    await lockGate?.future;
    if (lockThrows) throw const FileSystemException('illisible');
    return system ? lock : code != null;
  }

  @override
  Future<void> setLockEnabled(bool on) async {
    if (system) {
      lock = on;
    } else if (!on) {
      code = null;
    }
  }

  @override
  Future<bool> canAuthenticate() async => canAuth;
  @override
  Future<bool> authenticate() async {
    auths++;
    if (authOk) authenticatedAt = clock;
    return authOk;
  }

  @override
  Future<void> setSecureScreen(bool on) async {
    if (secureThrows) throw PlatformException(code: 'secure');
    secure = on;
  }

  @override
  Future<void> setCode(String value) async => code = value;
  @override
  Future<bool> checkCode(String value) async {
    checks++;
    // Le vrai calcul dure environ 2 s.
    await Future<void>.delayed(const Duration(seconds: 2));
    return value == code;
  }
}

/// Lecture synchrone : `testWidgets` n'attend pas les vraies E/S.
class SyncStore extends JournalStore {
  SyncStore(super.root);

  @override
  Future<String> read(String path) async =>
      File(p.join(root.path, path)).readAsStringSync();
}

/// Le fichier change ailleurs juste après la lecture qui précède l'écriture.
class RacingStore extends SyncStore {
  RacingStore(super.root);

  bool race = false;

  @override
  Future<String> read(String path) async {
    final text = await super.read(path);
    if (race) {
      race = false;
      File(p.join(root.path, path)).writeAsStringSync('Autre version');
    }
    return text;
  }
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late Directory tmp;
  late Directory root;
  late JournalIndex index;
  late FakeDevice device;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('screens');
    root = Directory(p.join(tmp.path, 'journal'))..createSync();
    device = FakeDevice();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  void write(String path, String text) => File(p.join(root.path, path))
    ..createSync(recursive: true)
    ..writeAsStringSync(text);

  Future<void> start(
    WidgetTester tester, {
    String? folder,
    JournalStore Function(Directory) openStore = SyncStore.new,
    AppearanceController? appearance,
  }) async {
    // Créé ici : hors de la zone du test, sa file d'attente n'avance pas.
    index = JournalIndex(NativeDatabase.memory());
    await tester.pumpWidget(
      MyDiaryApp(
        device: device,
        index: index,
        drafts: Drafts(File(p.join(tmp.path, 'brouillon.json'))),
        folder: folder,
        openStore: openStore,
        appearance: appearance,
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Ferme le flux drift avant la fin du test (minuteur en attente).
  Future<void> stop(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> resume(WidgetTester tester) async {
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pumpAndSettle();
  }

  const entry =
      '---\ndate: 2026-12-16T21:30:45+05:00\nhumeur: 4\n'
      'etiquettes: [travail]\npersonnes: [Sam]\n---\nUne belle journée.\n';

  testWidgets('la liste montre date, humeur et extrait', (tester) async {
    write('2026/12/a.md', entry);
    await start(tester, folder: root.path);

    // L'heure affichée est celle écrite, pas sa conversion en UTC.
    expect(find.text('16 déc. 2026, 21:30 · 4/5'), findsOneWidget);
    expect(File(p.join(root.path, '.stignore')).existsSync(), isTrue);
    expect(find.text('Une belle journée.'), findsOneWidget);
    await stop(tester);
  });

  testWidgets('la lecture montre étiquettes, personnes et pièces jointes', (
    tester,
  ) async {
    write('2026/12/a.md', entry);
    write('2026/12/a/note.pdf', 'x');
    await start(tester, folder: root.path);
    await tester.tap(find.text('Une belle journée.'));
    await tester.pumpAndSettle();

    expect(find.byType(MarkdownBody), findsOneWidget);
    expect(find.text('#travail'), findsOneWidget);
    expect(find.text('Sam'), findsOneWidget);
    expect(find.text('note.pdf'), findsOneWidget);
    // La personne : une icône et le prénom.
    expect(
      find.descendant(
        of: find.widgetWithText(Chip, 'Sam'),
        matching: find.byIcon(Icons.person_outline),
      ),
      findsOneWidget,
    );
    expect(find.text('16 décembre'), findsOneWidget);
    expect(find.text('Mercredi · 21 h 30'), findsOneWidget);
    expect(find.text('Belle journée'), findsOneWidget);
    expect(find.byTooltip('Retour'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(ReadScreen), findsNothing);
    await stop(tester);
  });

  testWidgets('la fin d\'une longue entrée passe au-dessus des boutons du '
      'téléphone', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    tester.view.padding = const FakeViewPadding(bottom: 144);
    tester.view.viewPadding = const FakeViewPadding(bottom: 144);
    addTearDown(tester.view.reset);
    write('2026/12/a.md', List.generate(80, (i) => 'ligne $i').join('\n'));
    await start(tester, folder: root.path);
    await tester.tap(find.byType(ListTile));
    await tester.pumpAndSettle();

    final scroll = tester.state<ScrollableState>(find.byType(Scrollable).first);
    scroll.position.jumpTo(scroll.position.maxScrollExtent);
    await tester.pump();
    expect(
      tester.getRect(find.byType(MarkdownBody)).bottom,
      lessThanOrEqualTo(780 - 48),
    );
    await stop(tester);
  });

  testWidgets(
    'joindre une image demande des images, le trombone des fichiers',
    (tester) async {
      await start(tester, folder: root.path);
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Joindre une image'));
      await tester.pumpAndSettle();
      expect(device.askedImages, isTrue);
      await tester.tap(find.byTooltip('Joindre un fichier'));
      await tester.pumpAndSettle();
      expect(device.askedImages, isFalse);
      await stop(tester);
    },
  );

  testWidgets('les retours à la ligne sont affichés', (tester) async {
    write('2026/12/a.md', 'première\nseconde\n');
    await start(tester, folder: root.path);
    await tester.tap(find.byType(ListTile));
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byType(MarkdownBody),
        matching: find.textContaining('première\nseconde', findRichText: true),
      ),
      findsOneWidget,
    );
    await stop(tester);
  });

  testWidgets('spoilers : texte et image cachés jusqu\'au toucher', (
    tester,
  ) async {
    write('2026/12/a/x.png', 'x');
    write(
      '2026/12/a.md',
      'avant ||le secret|| après\n\n![spoiler : fin](a/x.png)\n',
    );
    await start(tester, folder: root.path);
    await tester.tap(find.byType(ListTile));
    await tester.pumpAndSettle();

    expect(find.text('Spoiler'), findsNWidgets(2));
    expect(find.textContaining('||', findRichText: true), findsNothing);
    await tester.tap(find.text('Spoiler').first);
    await tester.pumpAndSettle();
    expect(find.text('Spoiler'), findsOneWidget);
    await tester.tap(find.text('Spoiler'));
    await tester.pumpAndSettle();
    expect(find.text('Spoiler'), findsNothing);
    await stop(tester);
  });

  testWidgets('bouton Spoiler : entoure la sélection ou insère', (
    tester,
  ) async {
    write('2026/12/a.md', 'un secret\n');
    await start(tester, folder: root.path);
    await tester.tap(find.byType(ListTile));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Modifier'));
    await tester.pumpAndSettle();
    final field = find.byKey(const Key('texte'));
    final c = tester.widget<TextField>(field).controller!;
    c.selection = const TextSelection(baseOffset: 3, extentOffset: 9);
    await tester.tap(find.byTooltip('Spoiler'));
    await tester.pump();
    expect(c.text, 'un ||secret||\n');
    c.selection = const TextSelection.collapsed(offset: 0);
    await tester.tap(find.byTooltip('Spoiler'));
    await tester.pump();
    expect(c.text, '||||un ||secret||\n');
    expect(c.selection.baseOffset, 2);
    await stop(tester);
  });

  testWidgets('image http non chargée', (tester) async {
    File(p.join(tmp.path, 'dehors.png')).writeAsStringSync('x');
    write('2026/12/a/ok é.png', 'x');
    write(
      '2026/12/a.md',
      '![a](http://example.com/x.png) ![b](https://example.com/x.png) '
          '![c](data:image/png;base64,AAAA) ![d](resource:x.png) '
          '![e](../../../dehors.png) ![f](${tmp.path}/dehors.png) '
          '![g](//example.com/x.png) ![h](a/ok%20%C3%A9.png)\n',
    );
    await start(tester, folder: root.path);
    await tester.tap(find.byType(ListTile));
    await tester.pumpAndSettle();

    final providers = tester
        .widgetList<Image>(find.byType(Image))
        .map((i) => i.image)
        .toList();
    expect(providers.whereType<NetworkImage>(), isEmpty);
    expect(providers, hasLength(1));
    // Décodée à la largeur de l'écran en pixels, pas à celle de la photo.
    final resized = providers.single as ResizeImage;
    expect(resized.width, tester.view.physicalSize.width.round());
    expect(resized.allowUpscaling, isFalse);
    expect(
      (resized.imageProvider as FileImage).file.path,
      endsWith(p.join('2026', '12', 'a', 'ok é.png')),
    );
    await stop(tester);
  });

  test('localImage refuse ce qui sort du dossier de l\'entrée', () {
    final dir = p.join(root.path, '2026', '12');
    write('2026/12/a/i.png', 'x');
    write('2026/i.png', 'x');
    Link(p.join(dir, 'lien.png')).createSync(p.join(root.path, '2026/i.png'));
    File? local(String src) => localImage(dir, Uri.parse(src));

    expect(local('a/i.png'), isNotNull);
    for (final src in [
      '../i.png',
      'a/%2E%2E/%2E%2E/i.png',
      '%2E%2E%2Fi.png',
      'lien.png',
      'file:a/i.png',
      '/etc/hostname',
      '%2Fetc%2Fhostname',
      'absent.png',
      'a/%FF.png',
      'a/%00.png',
      '',
    ]) {
      expect(local(src), isNull, reason: src);
    }
  });

  testWidgets('une entrée illisible s\'affiche en texte brut', (tester) async {
    write('2026/12/a.md', '---\nhumeur: 9\n---\n**brut**\n');
    await start(tester, folder: root.path);
    await tester.tap(find.byType(ListTile));
    await tester.pumpAndSettle();

    expect(find.byType(MarkdownBody), findsNothing);
    expect(find.text('---\nhumeur: 9\n---\n**brut**\n'), findsOneWidget);
    await stop(tester);
  });

  testWidgets('le texte rendu reste lisible en thème sombre', (tester) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    write('2026/12/a.md', '# Titre\n\nParagraphe\n');
    await start(tester, folder: root.path);
    await tester.tap(find.byType(ListTile));
    await tester.pumpAndSettle();

    for (final text in ['Titre', 'Paragraphe']) {
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(
          of: find.byType(MarkdownBody),
          matching: find.text(text, findRichText: true),
        ),
      );
      Color? color;
      paragraph.text.visitChildren((span) {
        color ??= span.style?.color;
        return true;
      });
      expect(color!.computeLuminance(), greaterThan(0.5), reason: text);
    }
    await stop(tester);
  });

  testWidgets('dossier inaccessible affiche un message', (tester) async {
    write('2026/12/a.md', entry);
    await start(tester, folder: root.path);
    final moved = root.renameSync(p.join(tmp.path, 'ailleurs'));
    await resume(tester);

    expect(find.textContaining('inaccessible'), findsOneWidget);
    expect(find.text('Une belle journée.'), findsOneWidget);

    moved.renameSync(root.path);
    await tester.tap(find.text('Réessayer'));
    await tester.pumpAndSettle();
    expect(find.textContaining('inaccessible'), findsNothing);

    root.renameSync(p.join(tmp.path, 'ailleurs'));
    await resume(tester);
    device.picked = Directory(p.join(tmp.path, 'vide')).path;
    Directory(device.picked!).createSync();
    await tester.tap(find.text('Choisir un autre dossier'));
    await tester.pumpAndSettle();
    expect(device.saved, device.picked);
    expect(find.textContaining('inaccessible'), findsNothing);
    expect(find.text('Aucune entrée.'), findsOneWidget);
    await stop(tester);
  });

  testWidgets('sans autorisation, l\'index est gardé', (tester) async {
    write('2026/12/a.md', entry);
    await start(tester, folder: root.path);
    File(p.join(root.path, '2026/12/a.md')).deleteSync();
    device.access = false;
    await resume(tester);

    expect(find.textContaining('non autorisé'), findsOneWidget);
    expect(find.text('Une belle journée.'), findsOneWidget);
    await stop(tester);
  });

  testWidgets('au retour au premier plan, la liste est resynchronisée', (
    tester,
  ) async {
    await start(tester, folder: root.path);
    write('2026/12/a.md', entry);
    await resume(tester);
    expect(find.text('Une belle journée.'), findsOneWidget);
    await stop(tester);
  });

  testWidgets('premier lancement : choisir le dossier', (tester) async {
    await start(tester);
    device.access = false;
    await tester.tap(find.text('Choisir le dossier'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Autorisez'), findsOneWidget);
    expect(device.saved, isNull);

    device.access = true;
    device.picked = p.join(tmp.path, 'absent');
    await tester.tap(find.text('Choisir le dossier'));
    await tester.pumpAndSettle();
    expect(find.textContaining('inaccessible'), findsOneWidget);
    expect(device.saved, isNull);

    device.picked = root.path;
    await tester.tap(find.text('Choisir le dossier'));
    await tester.pumpAndSettle();
    expect(device.saved, root.path);
    expect(find.byType(ListScreen), findsOneWidget);
    expect(File(p.join(root.path, '.stignore')).existsSync(), isTrue);
    await stop(tester);
  });

  /// Laisse les vraies E/S (brouillon, enregistrement) se terminer.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 30; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.pumpAndSettle();
  }

  /// Laisse avancer les vraies E/S, sans l'horloge, jusqu'à [done] (5 s au
  /// plus) : sous Windows elles sont bien plus lentes.
  Future<void> waitFor(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 500; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
      if (done()) return;
    }
  }

  Future<void> until(WidgetTester tester, Finder finder) async {
    await waitFor(tester, () => finder.evaluate().isNotEmpty);
    expect(finder, findsOneWidget);
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await settle(tester);
  }

  Future<void> add(WidgetTester tester, String kind, String text) async {
    await tap(tester, find.text('+ $kind'));
    await tester.enterText(find.byKey(const Key('ajout')), text);
    await tap(tester, find.text('Ajouter'));
  }

  final bodyField = find.byKey(const Key('texte'));
  File draftFile() => File(p.join(tmp.path, 'brouillon.json'));

  List<File> entries() => root
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.md') && !f.path.contains('.corbeille'))
      .toList();

  Future<void> ctrlS(WidgetTester tester) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await settle(tester);
  }

  test('la date porte le décalage, à la seconde', () {
    expect(
      isoWithOffset(DateTime(2026, 12, 16, 21, 30, 45, 123)),
      matches(RegExp(r'^2026-12-16T21:30:45[+-]\d\d:\d\d$')),
    );
  });

  testWidgets('créer une entrée l\'affiche dans la liste', (tester) async {
    write('source/note.pdf', 'x');
    final source = File(p.join(root.path, 'source/note.pdf'))
        .renameSync(p.join(tmp.path, 'note.pdf'));
    device.files = [source.path];
    await start(tester, folder: root.path);
    await tap(tester, find.byTooltip('Nouvelle entrée'));
    await tester.enterText(bodyField, 'Bonjour');
    await add(tester, 'étiquette', 'travail, sport,');
    await add(tester, 'personne', 'Sam');
    await tap(tester, find.byTooltip('Humeur 4 sur 5'));
    await tap(tester, find.byTooltip('Joindre un fichier'));
    await tap(tester, find.byTooltip('Enregistrer'));

    expect(find.byType(EditScreen), findsNothing);
    expect(find.textContaining('Bonjour'), findsOneWidget);
    final saved = parseEntry(entries().single.readAsStringSync());
    expect(saved.tags, ['travail', 'sport']);
    expect(saved.people, ['Sam']);
    expect(saved.mood, 4);
    expect(saved.date, matches(RegExp(r'T\d\d:\d\d:\d\d[+-]\d\d:\d\d$')));
    expect(saved.body, contains('note.pdf)'));
    expect(draftFile().existsSync(), isFalse);
    await stop(tester);
  });

  testWidgets('la saisie propose les étiquettes et personnes connues', (
    tester,
  ) async {
    write('2026/12/a.md', entry);
    write(
      '2026/12/b.md',
      '---\netiquettes: [sport]\npersonnes: [Alex]\n---\nVélo.\n',
    );
    await start(tester, folder: root.path);
    await tap(tester, find.byTooltip('Nouvelle entrée'));
    Finder chip(String label) => find.widgetWithText(ActionChip, label);

    await tap(tester, find.text('+ personne'));
    expect(chip('Alex'), findsOneWidget);
    expect(chip('Sam'), findsOneWidget);
    await tap(tester, chip('Sam'));
    expect(find.widgetWithText(InputChip, 'Sam'), findsOneWidget);

    // Déjà choisie : plus proposée. Le début tapé filtre, puis est remplacé.
    await tap(tester, find.text('+ personne'));
    expect(chip('Sam'), findsNothing);
    await tester.enterText(find.byKey(const Key('ajout')), 'Zoé, al');
    await tester.pumpAndSettle();
    await tap(tester, chip('Alex'));
    expect(find.widgetWithText(InputChip, 'Zoé'), findsOneWidget);
    expect(find.widgetWithText(InputChip, 'Alex'), findsOneWidget);
    expect(find.widgetWithText(InputChip, 'al'), findsNothing);

    await tap(tester, find.text('+ étiquette'));
    await tester.enterText(find.byKey(const Key('ajout')), 'TRAV');
    await tester.pumpAndSettle();
    expect(chip('sport'), findsNothing);
    await tap(tester, chip('travail'));
    expect(find.widgetWithText(InputChip, '#travail'), findsOneWidget);
    await stop(tester);
  });

  testWidgets('les photos de fin de texte sont en vignettes', (tester) async {
    write('2026/12/a/i.png', 'x');
    write('2026/12/a/j.png', 'x');
    write('2026/12/a.md', 'Texte\n\n![i](a/i.png)\n![j](a/j.png)\n');
    await start(tester, folder: root.path);
    await tap(tester, find.byType(ListTile));

    expect(find.byType(Image), findsNWidgets(2));
    expect(
      find.descendant(
        of: find.byType(MarkdownBody),
        matching: find.byType(Image),
      ),
      findsNothing,
    );
    // Ni répétées dans la liste des pièces jointes.
    expect(find.text('i.png'), findsNothing);
    await tap(tester, find.byTooltip('Agrandir i'));
    expect(find.byType(InteractiveViewer), findsOneWidget);
    await stop(tester);
  });

  testWidgets('compteur de mots, pastilles retirables, brouillon signalé', (
    tester,
  ) async {
    // Sans modèle : l'entrée neuve est vide.
    write('.mydiary/journal.yaml', 'modele: ""\n');
    await start(tester, folder: root.path);
    await tap(tester, find.byTooltip('Nouvelle entrée'));
    expect(find.text('0 mot'), findsOneWidget);
    await tester.enterText(bodyField, "Un jour d'hiver !\n![x](a/x.png)");
    await add(tester, 'personne', 'Sam, Sam');
    await tester.pump(const Duration(seconds: 2));
    await settle(tester);
    expect(find.text('3 mots'), findsOneWidget);
    expect(find.text('Brouillon enregistré'), findsOneWidget);
    expect(find.widgetWithText(InputChip, 'Sam'), findsOneWidget);
    await tap(tester, find.byTooltip('Retirer Sam'));
    expect(find.widgetWithText(InputChip, 'Sam'), findsNothing);
    await stop(tester);
  });

  final dateButton = find.byTooltip('Modifier la date');

  Future<void> pickDay(WidgetTester tester, int day) async {
    await tap(
      tester,
      find.descendant(
        of: find.byType(CalendarDatePicker),
        matching: find.text('$day'),
      ),
    );
    await tap(tester, find.text('OK'));
  }

  testWidgets(
    'nouvelle entrée à une date passée : dossier et nom à cette date',
    (tester) async {
      await start(tester, folder: root.path);
      await tap(tester, find.byTooltip('Nouvelle entrée'));
      await tester.enterText(bodyField, 'Hier');
      final now = DateTime.now();
      final past = DateTime(now.year, now.month - 1, 15);
      await tap(tester, dateButton);
      await tap(tester, find.byTooltip('Mois précédent'));
      await pickDay(tester, 15);
      await tap(tester, find.byTooltip('Enregistrer'));

      final day = isoWithOffset(past).substring(0, 10);
      final file = entries().single;
      final month = day.substring(5, 7);
      expect(
        p.split(p.relative(file.path, from: root.path)).join('/'),
        matches(RegExp('^${past.year}/$month/$day-\\d{6}\\.md\$')),
      );
      final date = parseEntry(file.readAsStringSync()).date;
      // L'heure du nom est celle de l'en-tête.
      expect(date, startsWith('${day}T'));
      expect(
        p.basename(file.path),
        '$day-${date.substring(11, 19).replaceAll(':', '')}.md',
      );
      await stop(tester);
    },
  );

  testWidgets('date d\'une entrée existante modifiée : même fichier, liste '
      'retriée', (tester) async {
    write('2024/03/a.md', '---\ndate: 2024-03-10T21:30:45+05:00\n---\nUn\n');
    write('2024/03/b.md', '---\ndate: 2024-03-05T08:00:00+01:00\n---\nDeux\n');
    await start(tester, folder: root.path);
    double top(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(top('Un'), lessThan(top('Deux')));

    await tap(tester, find.text('Un'));
    await tap(tester, find.byTooltip('Modifier'));
    await tap(tester, dateButton);
    await pickDay(tester, 3);
    await tap(tester, find.byTooltip('Enregistrer'));
    await tap(tester, find.byTooltip('Retour'));

    expect(entries(), hasLength(2));
    expect(
      parseEntry(File(p.join(root.path, '2024/03/a.md')).readAsStringSync())
          .date,
      '2024-03-03T21:30:45+05:00',
    );
    expect(top('Deux'), lessThan(top('Un')));
    await stop(tester);
  });

  testWidgets('annuler le calendrier ne change rien', (tester) async {
    await start(tester, folder: root.path);
    await tap(tester, find.byTooltip('Nouvelle entrée'));
    // Au clavier.
    Focus.of(
      tester.element(
        find.descendant(of: dateButton, matching: find.byType(Column)),
      ),
    ).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(tester);

    final picker = tester.widget<CalendarDatePicker>(
      find.byType(CalendarDatePicker),
    );
    final now = DateTime.now();
    expect(picker.firstDate, DateTime(1900));
    expect(picker.lastDate, DateTime(now.year, now.month, now.day));
    await tap(tester, find.text('Annuler'));
    await tester.pump(const Duration(seconds: 2));
    await settle(tester);

    expect(find.byType(EditScreen), findsOneWidget);
    expect(draftFile().existsSync(), isFalse);
    await stop(tester);
  });

  testWidgets('brouillon repris avec sa date', (tester) async {
    await start(tester, folder: root.path);
    await tap(tester, find.byTooltip('Nouvelle entrée'));
    await tester.enterText(bodyField, 'En cours');
    await tap(tester, dateButton);
    await tap(tester, find.byTooltip('Mois précédent'));
    await pickDay(tester, 15);
    await tap(tester, find.byTooltip('Retour'));

    await tap(tester, find.byTooltip('Nouvelle entrée'));
    await tap(tester, find.text('Reprendre'));
    await tap(tester, find.byTooltip('Enregistrer'));

    final now = DateTime.now();
    final day = isoWithOffset(DateTime(now.year, now.month - 1, 15))
        .substring(0, 10);
    expect(p.basename(entries().single.path), startsWith(day));
    expect(
      parseEntry(entries().single.readAsStringSync()).date,
      startsWith(day),
    );
    await stop(tester);
  });

  // Ne prouve quelque chose que dans un fuseau à heure d'été (Europe/Paris).
  testWidgets('heure inexistante localement : nom du fichier fidèle', (
    tester,
  ) async {
    await tester.runAsync(
      () => Drafts(draftFile())
          .write(Draft(Entry(date: '2026-03-29T02:30:00+01:00', body: 'Nuit'))),
    );
    await start(tester, folder: root.path);
    await tap(tester, find.byTooltip('Nouvelle entrée'));
    await tap(tester, find.text('Reprendre'));
    await tap(tester, find.byTooltip('Enregistrer'));
    expect(p.basename(entries().single.path), '2026-03-29-023000.md');
    await stop(tester);
  });

  testWidgets('modifier garde la date', (tester) async {
    write(
      '2026/12/a.md',
      '---\ndate: 2026-12-16T21:30:45+05:00\netiquettes: ["a, b"]\n'
          'meteo: pluie\n---\nAvant\n',
    );
    await start(tester, folder: root.path);
    await tap(tester, find.byType(ListTile));
    await tap(tester, find.byTooltip('Modifier'));
    await tester.enterText(bodyField, 'Après');
    await tap(tester, find.byTooltip('Enregistrer'));

    final saved = parseEntry(entries().single.readAsStringSync());
    expect(saved.date, '2026-12-16T21:30:45+05:00');
    expect(saved.extra, {'meteo': 'pluie'});
    // Un champ non touché n'est pas redécoupé.
    expect(saved.tags, ['a, b']);
    expect(saved.body, 'Après');
    expect(find.byType(ReadScreen), findsOneWidget);
    expect(find.text('Après', findRichText: true), findsOneWidget);
    await stop(tester);
  });

  testWidgets('supprimer demande confirmation, Annuler garde le fichier', (
    tester,
  ) async {
    write('2026/12/a.md', entry);
    await start(tester, folder: root.path);
    await tap(tester, find.byType(ListTile));
    await tap(tester, find.byTooltip('Supprimer'));
    await tap(tester, find.text('Annuler'));
    expect(entries(), hasLength(1));
    expect(find.byType(ReadScreen), findsOneWidget);

    await tap(tester, find.byTooltip('Supprimer'));
    await tap(tester, find.widgetWithText(TextButton, 'Supprimer'));
    expect(entries(), isEmpty);
    expect(
      File(p.join(root.path, '.corbeille/2026/12/a.md')).existsSync(),
      isTrue,
    );
    expect(find.byType(ReadScreen), findsNothing);
    expect(find.text('Aucune entrée.'), findsOneWidget);
    await stop(tester);
  });

  testWidgets('quitter sans enregistrer conserve le brouillon', (tester) async {
    await start(tester, folder: root.path);
    await tap(tester, find.byTooltip('Nouvelle entrée'));
    await tester.enterText(bodyField, 'En cours');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);
    expect(find.byType(EditScreen), findsNothing);
    expect(draftFile().readAsStringSync(), contains('En cours'));
    expect(entries(), isEmpty);

    await tap(tester, find.byTooltip('Nouvelle entrée'));
    await tap(tester, find.text('Reprendre'));
    expect(find.text('En cours'), findsOneWidget);
    await tap(tester, find.byTooltip('Retour'));

    await tap(tester, find.byTooltip('Nouvelle entrée'));
    await tap(tester, find.text('Abandonner'));
    expect(find.byType(EditScreen), findsOneWidget);
    expect(find.text('En cours'), findsNothing);
    expect(draftFile().existsSync(), isFalse);
    await stop(tester);
  });

  testWidgets('brouillon après 1 s et à l\'arrière-plan', (tester) async {
    await start(tester, folder: root.path);
    await tap(tester, find.byTooltip('Nouvelle entrée'));
    await tester.enterText(bodyField, 'un');
    await tester.pump(const Duration(milliseconds: 500));
    expect(draftFile().existsSync(), isFalse);
    await tester.pump(const Duration(milliseconds: 600));
    final saved = find.text('Brouillon enregistré');
    await waitFor(tester, () => saved.evaluate().isNotEmpty);
    expect(draftFile().readAsStringSync(), contains('"un"'));

    await tester.enterText(bodyField, 'deux');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(saved, findsNothing);
    // Sans avancer l'horloge d'une seconde.
    await waitFor(tester, () => saved.evaluate().isNotEmpty);
    expect(draftFile().readAsStringSync(), contains('"deux"'));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await stop(tester);
  });

  testWidgets('Ctrl+S enregistre, une seule fois', (tester) async {
    await start(tester, folder: root.path);
    await tap(tester, find.byTooltip('Nouvelle entrée'));
    await tester.enterText(bodyField, 'Au clavier');
    await ctrlS(tester);
    await waitFor(tester, () => find.byType(EditScreen).evaluate().isEmpty);

    expect(find.byType(EditScreen), findsNothing);
    expect(entries(), hasLength(1));
    await stop(tester);
  });

  testWidgets('entrée illisible : supprimable mais pas modifiable', (
    tester,
  ) async {
    write('2026/12/a.md', '---\nhumeur: 9\n---\nbrut\n');
    await start(tester, folder: root.path);
    await tap(tester, find.byType(ListTile));
    expect(find.byTooltip('Modifier'), findsNothing);
    expect(find.byTooltip('Supprimer'), findsOneWidget);
    await stop(tester);
  });

  testWidgets('conflit : nouvelle entrée et message', (tester) async {
    write('2026/12/a.md', entry);
    await start(tester, folder: root.path);
    await tap(tester, find.byType(ListTile));
    await tap(tester, find.byTooltip('Modifier'));
    await tester.enterText(bodyField, 'Ma version');
    write('2026/12/a.md', 'Autre version');
    await tap(tester, find.byTooltip('Enregistrer'));

    expect(
      find.text(
        'Le fichier a changé ailleurs : enregistré comme nouvelle entrée',
      ),
      findsOneWidget,
    );
    expect(entries(), hasLength(2));
    expect(find.text('Ma version', findRichText: true), findsOneWidget);
    await stop(tester);
  });

  testWidgets('échec d\'enregistrement : message, brouillon conservé', (
    tester,
  ) async {
    device.files = [p.join(tmp.path, 'disparu.jpg')];
    await start(tester, folder: root.path);
    await tap(tester, find.byTooltip('Nouvelle entrée'));
    await tester.enterText(bodyField, 'Précieux');
    await tap(tester, find.byTooltip('Joindre un fichier'));
    await tester.tap(find.byTooltip('Enregistrer'));
    await until(tester, find.textContaining('Pièce jointe introuvable'));
    expect(draftFile().readAsStringSync(), contains('Précieux'));
    // Le message masque le bas de l'écran pendant quelques secondes.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tap(tester, find.byTooltip('Retirer disparu.jpg'));

    root.renameSync(p.join(tmp.path, 'ailleurs'));
    await tester.tap(find.byTooltip('Enregistrer'));
    await until(tester, find.textContaining('Enregistrement impossible'));
    expect(find.byType(EditScreen), findsOneWidget);
    expect(draftFile().readAsStringSync(), contains('Précieux'));

    Directory(p.join(tmp.path, 'ailleurs')).renameSync(root.path);
    await tester.tap(find.byTooltip('Enregistrer'));
    await waitFor(tester, () => find.byType(EditScreen).evaluate().isEmpty);
    expect(entries(), hasLength(1));
    expect(draftFile().existsSync(), isFalse);
    await stop(tester);
  });

  void writeTwo() {
    write('2026/12/a.md', entry);
    write(
      '2026/12/b.md',
      '---\ndate: 2026-12-15T08:00:00+05:00\nfavori: true\n'
          'etiquettes: [sport]\npersonnes: [Alex]\n---\nUne course à vélo.\n',
    );
  }

  final search = find.byKey(const Key('recherche'));
  final first = find.textContaining('belle journée');
  final second = find.textContaining('course');

  String searchText(WidgetTester tester) =>
      tester.widget<TextField>(search).controller!.text;

  bool searchFocused(WidgetTester tester) => tester
      .widget<EditableText>(
        find.descendant(of: search, matching: find.byType(EditableText)),
      )
      .focusNode
      .hasFocus;

  Future<void> ctrlF(WidgetTester tester) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
  }

  testWidgets('la saisie filtre la liste', (tester) async {
    writeTwo();
    await start(tester, folder: root.path);
    // Seul le favori porte une étoile dans la liste.
    expect(
      find.descendant(
        of: find.widgetWithText(ListTile, 'Une course à vélo.'),
        matching: find.byIcon(Icons.star),
      ),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.star), findsOneWidget);

    await tester.enterText(search, 'VELO');
    await tester.pumpAndSettle();
    expect(second, findsOneWidget);
    expect(first, findsNothing);

    // La recherche survit à l'ouverture d'une entrée.
    await tap(tester, second);
    await tap(tester, find.byTooltip('Retour'));
    expect(searchText(tester), 'VELO');
    expect(first, findsNothing);
    await stop(tester);
  });

  testWidgets('Ctrl+F donne le focus à la recherche, Échap l\'efface', (
    tester,
  ) async {
    writeTwo();
    await start(tester, folder: root.path);
    expect(searchFocused(tester), isFalse);
    await ctrlF(tester);
    expect(searchFocused(tester), isTrue);
    await tester.enterText(search, 'vélo');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(searchText(tester), isEmpty);
    expect(first, findsOneWidget);

    // Le focus perdu reste sous les raccourcis.
    FocusManager.instance.primaryFocus!.unfocus();
    await tester.pumpAndSettle();
    await ctrlF(tester);
    expect(searchFocused(tester), isTrue);
    await stop(tester);
  });

  testWidgets('filtre personne puis Effacer', (tester) async {
    writeTwo();
    await start(tester, folder: root.path);
    expect(find.text('Effacer'), findsNothing);
    await tap(tester, find.widgetWithText(FilterChip, 'Personne'));
    await tap(tester, find.text('Sam'));

    expect(first, findsOneWidget);
    expect(second, findsNothing);
    // La pastille : une icône et le prénom.
    expect(
      find.descendant(
        of: find.widgetWithText(FilterChip, 'Sam'),
        matching: find.byIcon(Icons.person_outline),
      ),
      findsOneWidget,
    );

    await tester.enterText(search, 'belle');
    await tap(tester, find.text('Effacer'));
    expect(searchText(tester), isEmpty);
    expect(second, findsOneWidget);
    expect(find.widgetWithText(FilterChip, 'Personne'), findsOneWidget);
    await stop(tester);
  });

  testWidgets('filtres étiquette, humeur et favoris', (tester) async {
    writeTwo();
    await start(tester, folder: root.path);
    for (final (filter, value) in [
      ('Étiquette', '#travail'),
      ('Humeur', 'Belle journée'),
    ]) {
      await tap(tester, find.widgetWithText(FilterChip, filter));
      await tap(tester, find.text(value));
      expect(first, findsWidgets, reason: filter);
      expect(second, findsNothing, reason: filter);
      await tap(tester, find.text('Effacer'));
    }
    await tap(tester, find.widgetWithText(FilterChip, 'Favoris'));
    expect(second, findsOneWidget);
    expect(find.text('Une belle journée.'), findsNothing);

    // Re-choisir la valeur d'un filtre le retire.
    await tap(tester, find.widgetWithText(FilterChip, 'Favoris'));
    await tap(tester, find.widgetWithText(FilterChip, 'Personne'));
    await tap(tester, find.text('Sam'));
    await tap(tester, find.widgetWithText(FilterChip, 'Sam'));
    await tap(tester, find.widgetWithText(CheckedPopupMenuItem<String>, 'Sam'));
    expect(second, findsOneWidget);
    await stop(tester);
  });

  testWidgets('aucun résultat : « Aucune entrée trouvée. »', (tester) async {
    writeTwo();
    await start(tester, folder: root.path);
    await tester.enterText(search, 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('Aucune entrée trouvée.'), findsOneWidget);
    await stop(tester);
  });

  testWidgets('l\'étoile écrit favori: true et garde les champs inconnus', (
    tester,
  ) async {
    write(
      '2026/12/a.md',
      '---\ndate: 2026-12-16T21:30:45+05:00\nmeteo: pluie\n---\nTexte\n',
    );
    await start(tester, folder: root.path);
    await tap(tester, find.byType(ListTile));
    // Deux appuis : le second est ignoré tant que le premier écrit.
    await tester.tap(find.byTooltip('Ajouter aux favoris'));
    await tester.tap(find.byTooltip('Ajouter aux favoris'));
    await settle(tester);

    var text = entries().single.readAsStringSync();
    expect(text, contains('favori: true\n'));
    expect(parseEntry(text).extra, {'meteo': 'pluie'});
    expect(parseEntry(text).date, '2026-12-16T21:30:45+05:00');
    expect(parseEntry(text).body, 'Texte\n');
    await tap(tester, find.byTooltip('Retour'));
    // La liste est resynchronisée.
    expect(find.byIcon(Icons.star), findsOneWidget);

    await tap(tester, find.byType(ListTile));
    await tap(tester, find.byTooltip('Retirer des favoris'));
    text = entries().single.readAsStringSync();
    expect(text, isNot(contains('favori')));
    expect(parseEntry(text).extra, {'meteo': 'pluie'});
    expect(find.byTooltip('Ajouter aux favoris'), findsOneWidget);
    await stop(tester);
  });

  testWidgets('fichier changé entre-temps : message, rien d\'écrasé', (
    tester,
  ) async {
    write('2026/12/a.md', entry);
    late RacingStore store;
    await start(
      tester,
      folder: root.path,
      openStore: (dir) => store = RacingStore(dir),
    );
    await tap(tester, find.byType(ListTile));
    store.race = true;
    await tap(tester, find.byTooltip('Ajouter aux favoris'));

    expect(
      find.text(
        'Le fichier a changé ailleurs : enregistré comme nouvelle entrée',
      ),
      findsOneWidget,
    );
    expect(
      File(p.join(root.path, '2026/12/a.md')).readAsStringSync(),
      'Autre version',
    );
    expect(entries(), hasLength(2));
    // L'écran suit la copie, qui porte l'étoile.
    expect(find.byTooltip('Retirer des favoris'), findsOneWidget);
    await stop(tester);
  });

  testWidgets('échec de l\'étoile : message, fichier intact', (tester) async {
    write('2026/12/a.md', entry);
    await start(tester, folder: root.path);
    await tap(tester, find.byType(ListTile));
    File(p.join(root.path, '2026/12/a.md')).deleteSync();
    await tap(tester, find.byTooltip('Ajouter aux favoris'));

    expect(find.textContaining('Enregistrement impossible'), findsOneWidget);
    expect(entries(), isEmpty);
    await stop(tester);
  });

  testWidgets('pas d\'étoile sur une entrée raw', (tester) async {
    write('2026/12/a.md', '---\nhumeur: 9\n---\nbrut\n');
    await start(tester, folder: root.path);
    await tap(tester, find.byType(ListTile));
    expect(find.byTooltip('Ajouter aux favoris'), findsNothing);
    expect(find.byTooltip('Retirer des favoris'), findsNothing);
    await stop(tester);
  });

  testWidgets('une valeur de filtre disparue reste retirable', (tester) async {
    writeTwo();
    await start(tester, folder: root.path);
    for (final (filter, value, before, after) in [
      ('Personne', 'Sam', 'personnes: [Sam]', 'personnes: [sam]'),
      ('Étiquette', '#travail', 'etiquettes: [travail]', 'etiquettes: []'),
    ]) {
      write('2026/12/a.md', entry);
      await resume(tester);
      await tap(tester, find.widgetWithText(FilterChip, filter));
      await tap(tester, find.text(value));
      write('2026/12/a.md', entry.replaceFirst(before, after));
      await resume(tester);

      await tap(tester, find.widgetWithText(FilterChip, value));
      // La valeur choisie reste au menu, cochée, même si sa casse a changé.
      final checked = find.byWidgetPredicate(
        (w) => w is CheckedPopupMenuItem<String> && w.checked,
      );
      expect(checked, findsOneWidget, reason: filter);
      expect(tester.takeException(), isNull);
      await tap(tester, checked);
      expect(find.text('Effacer'), findsNothing, reason: filter);
    }
    // Dernière valeur disparue : plus rien d'autre au menu.
    write('2026/12/a.md', entry);
    write('2026/12/b.md', 'Sans rien\n');
    await resume(tester);
    await tap(tester, find.widgetWithText(FilterChip, 'Personne'));
    await tap(tester, find.text('Sam'));
    write('2026/12/a.md', 'Plus personne\n');
    await resume(tester);
    await tap(tester, find.widgetWithText(FilterChip, 'Sam'));
    await tap(tester, find.byType(CheckedPopupMenuItem<String>));
    expect(find.text('Effacer'), findsNothing);
    await stop(tester);
  });

  testWidgets('petit écran : l\'en-tête défile avec la liste', (tester) async {
    tester.view.physicalSize = const Size(740, 360);
    tester.view.devicePixelRatio = 1;
    tester.view.viewInsets = const FakeViewPadding(bottom: 180);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    writeTwo();
    await start(tester, folder: root.path);
    expect(tester.takeException(), isNull);

    final list = find.byType(CustomScrollView);
    await tester.drag(list, const Offset(0, -2000));
    await tester.pumpAndSettle();
    expect(second.hitTestable(), findsOneWidget);
    expect(search.hitTestable(), findsNothing);

    await ctrlF(tester);
    expect(searchFocused(tester), isTrue);
    expect(search.hitTestable(), findsOneWidget);
    await stop(tester);
  });

  testWidgets('revenir d\'une entrée ne rouvre pas le clavier', (tester) async {
    writeTwo();
    await start(tester, folder: root.path);
    await tester.enterText(search, 'vélo');
    await tester.pumpAndSettle();
    expect(searchFocused(tester), isTrue);
    await tap(tester, second);
    await tap(tester, find.byTooltip('Retour'));

    expect(searchFocused(tester), isFalse);
    expect(tester.testTextInput.isVisible, isFalse);
    await ctrlF(tester);
    expect(searchFocused(tester), isTrue);
    await stop(tester);
  });

  testWidgets('la dernière entrée reste au-dessus du bouton et de la barre', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 700);
    tester.view.padding = const FakeViewPadding(bottom: 48);
    tester.view.viewPadding = const FakeViewPadding(bottom: 48);
    addTearDown(tester.view.reset);
    for (var i = 10; i < 25; i++) {
      write('2026/12/$i.md', '---\ndate: 2026-12-$i\n---\nJour $i\n');
    }
    await start(tester, folder: root.path);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -3000));
    await tester.pumpAndSettle();

    final last = tester.getRect(find.widgetWithText(ListTile, 'Jour 10'));
    final button = tester.getRect(find.byType(FloatingActionButton));
    expect(button.bottom, lessThanOrEqualTo(700 - 48));
    expect(last.bottom, lessThanOrEqualTo(button.top));
    await stop(tester);
  });

  testWidgets('revenir de l\'éditeur ne rouvre pas le clavier', (tester) async {
    await start(tester, folder: root.path);
    write('2026/12/a.md', entry);
    await resume(tester);
    await tester.enterText(search, 'belle');
    await tester.pumpAndSettle();
    await tap(tester, find.byTooltip('Nouvelle entrée'));
    await tap(tester, find.byTooltip('Retour'));

    expect(searchFocused(tester), isFalse);
    expect(tester.testTextInput.isVisible, isFalse);
    await stop(tester);
  });

  /// Laisse avancer les vraies E/S (isolats) jusqu'à voir [finder].
  Future<void> settings(WidgetTester tester) async {
    await start(tester, folder: root.path);
    await tester.tap(find.byTooltip('Réglages'));
    await tester.pumpAndSettle();
  }

  Directory folder(String name) =>
      Directory(p.join(tmp.path, name))..createSync();

  List<String> zipped(Directory dir) {
    final zip = dir.listSync().single as File;
    return [
      for (final f in ZipDecoder().decodeBytes(zip.readAsBytesSync())) f.name,
    ]..sort();
  }

  testWidgets('Sauvegarder crée une archive et mémorise la date', (
    tester,
  ) async {
    write('2026/12/a.md', entry);
    final dest = folder('sauvegardes');
    device
      ..last = null
      ..picked = dest.path;
    await settings(tester);
    expect(find.textContaining('Aucune sauvegarde.'), findsOneWidget);

    // Double appui : une seule sauvegarde, et l'écran ne se quitte pas.
    await tester.tap(find.text('Sauvegarder maintenant'));
    await tester.tap(find.text('Sauvegarder maintenant'));
    await tester.pump();
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.tap(find.byTooltip('Retour'));
    await tester.pump();
    expect(find.byType(SettingsScreen), findsOneWidget);

    await until(tester, find.textContaining('Sauvegarde enregistrée'));
    expect(device.picks, 1);
    expect(zipped(dest), ['2026/12/a.md']);
    expect(device.backups, dest.path);
    expect(device.last, isNotNull);
    expect(find.textContaining('Dernière sauvegarde :'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsNothing);
    await stop(tester);
  });

  testWidgets('échec : message, date inchangée', (tester) async {
    write('2026/12/a.md', entry);
    final old = DateTime(2026, 1, 2, 3, 4);
    device
      ..last = old
      ..backups = root.path;
    await settings(tester);
    await tester.tap(find.text('Sauvegarder maintenant'));

    await until(
      tester,
      find.text('La destination ne peut pas être dans le journal.'),
    );
    expect(device.last, old);
    // Le dossier en échec est oublié : il sera redemandé.
    expect(device.backups, '');
    await stop(tester);
  });

  testWidgets('sans autorisation, rien n\'est sauvegardé', (tester) async {
    await settings(tester);
    device.access = false;
    await tester.tap(find.text('Sauvegarder maintenant'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Autorisez l\'accès'), findsOneWidget);
    expect(device.picks, 0);
    await stop(tester);
  });

  testWidgets('rappel après 8 jours, pas après 6 ni sans entrée', (
    tester,
  ) async {
    const reminder = 'Aucune sauvegarde depuis plus de 7 jours.';
    for (final (days, has, shown) in [
      (8, true, true),
      (6, true, false),
      (8, false, false),
    ]) {
      if (has) {
        write('2026/12/a.md', entry);
      } else {
        File(p.join(root.path, '2026/12/a.md')).deleteSync();
      }
      device.last = DateTime.now().subtract(Duration(days: days, hours: 1));
      await start(tester, folder: root.path);
      expect(find.text(reminder), shown ? findsOneWidget : findsNothing);
      await stop(tester);
    }
  });

  testWidgets('Restaurer propose d\'ouvrir le dossier', (tester) async {
    write('2026/12/a.md', entry);
    final zips = folder('zips');
    final archive = await tester.runAsync(
      () => createBackup(root, zips, DateTime(2026)),
    );
    final target = folder('restaure');
    device
      ..archive = archive!.path
      ..picked = target.path;
    await settings(tester);
    await tester.tap(find.text('Restaurer une sauvegarde'));
    // L'indicateur tourne sous le dialogue : `pumpAndSettle` n'aboutirait pas.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('dossier vide'), findsOneWidget);
    await tester.tap(find.text('Choisir le dossier'));

    await until(tester, find.text('Ouvrir'));
    expect(File(p.join(target.path, '2026/12/a.md')).existsSync(), isTrue);
    // Rien ne change sans confirmation.
    expect(device.saved, isNull);
    await tester.tap(find.text('Ouvrir'));
    await tester.pumpAndSettle();
    expect(device.saved, target.path);
    expect(find.byType(SettingsScreen), findsNothing);
    expect(
      tester.widget<ListScreen>(find.byType(ListScreen)).store.root.path,
      target.path,
    );
    await stop(tester);
  });

  testWidgets('Exporter les résultats n\'apparaît que pendant une recherche', (
    tester,
  ) async {
    write('2026/12/a.md', entry);
    write('2026/12/b.md', 'Autre chose.\n');
    final dest = folder('exports');
    device.picked = dest.path;
    await start(tester, folder: root.path);
    expect(find.text('Exporter les résultats'), findsNothing);
    await tester.enterText(find.byKey(const Key('recherche')), 'belle');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Exporter les résultats'));

    await until(tester, find.textContaining('Export enregistré'));
    expect(zipped(dest), ['2026/12/a.md']);
    await stop(tester);
  });

  testWidgets('changer de dossier depuis les réglages', (tester) async {
    final other = folder('autre');
    device.picked = other.path;
    await settings(tester);
    await tester.tap(find.text('Changer le dossier du journal'));
    await tester.pumpAndSettle();
    expect(device.saved, other.path);
    expect(find.byType(SettingsScreen), findsNothing);
    expect(
      tester.widget<ListScreen>(find.byType(ListScreen)).store.root.path,
      other.path,
    );
    await stop(tester);
  });

  testWidgets('changer le dossier des sauvegardes, hors du journal', (
    tester,
  ) async {
    final old = folder('ancien'), next = folder('nouveau');
    device
      ..backups = old.path
      ..picked = root.path;
    await settings(tester);
    expect(find.textContaining('Dossier : ${old.path}'), findsOneWidget);

    await tester.tap(find.text('Changer le dossier des sauvegardes'));
    await tester.pumpAndSettle();
    expect(
      find.text('La destination ne peut pas être dans le journal.'),
      findsOneWidget,
    );
    expect(device.backups, old.path);

    device.access = false;
    device.picked = next.path;
    await tester.tap(find.text('Changer le dossier des sauvegardes'));
    await tester.pumpAndSettle();
    expect(device.backups, old.path);

    device.access = true;
    await tester.tap(find.text('Changer le dossier des sauvegardes'));
    await tester.pumpAndSettle();
    expect(device.backups, next.path);
    expect(find.textContaining('Dossier : ${next.path}'), findsOneWidget);
    await stop(tester);
  });

  testWidgets('pas de restauration dans le journal', (tester) async {
    write('2026/12/a.md', entry);
    final zips = folder('zips');
    final archive = await tester.runAsync(
      () => createBackup(root, zips, DateTime(2026)),
    );
    final inside = Directory(p.join(root.path, 'vide'))..createSync();
    final link = Link(p.join(tmp.path, 'lien'))..createSync(inside.path);
    device.archive = archive!.path;
    await settings(tester);
    for (final target in [inside.path, link.path]) {
      device.picked = target;
      await tester.tap(find.text('Restaurer une sauvegarde'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text('Choisir le dossier'));
      await until(
        tester,
        find.text(
          'Le dossier de restauration ne peut pas être dans le journal.',
        ),
      );
      expect(inside.listSync(), isEmpty);
    }
    await stop(tester);
  });

  testWidgets('un brouillon en attente empêche de changer de journal', (
    tester,
  ) async {
    const refusal =
        'Un brouillon est en attente : reprenez-le ou abandonnez-le avant '
        'de changer de journal.';
    final zips = folder('zips');
    write('2026/12/a.md', entry);
    final archive = await tester.runAsync(
      () => createBackup(root, zips, DateTime(2026)),
    );
    final other = folder('autre');
    await tester.runAsync(
      () => Drafts(draftFile()).write(
        Draft(Entry(date: '2026-12-17T10:00:00+01:00', body: 'En cours')),
      ),
    );
    device
      ..archive = archive!.path
      ..picked = other.path;
    await settings(tester);

    await tester.tap(find.text('Changer le dossier du journal'));
    await until(tester, find.text(refusal));
    expect(device.saved, isNull);
    expect(find.byType(SettingsScreen), findsOneWidget);

    await tester.tap(find.text('Restaurer une sauvegarde'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Choisir le dossier'));
    await until(tester, find.text('Ouvrir'));
    await tester.tap(find.text('Ouvrir'));
    await until(tester, find.text(refusal));
    expect(device.saved, isNull);
    expect(draftFile().existsSync(), isTrue);
    await stop(tester);
  });

  testWidgets('double appui : un seul écran de réglages', (tester) async {
    await start(tester, folder: root.path);
    // Appel direct : deux activations avant que la route ne bloque le toucher.
    final button = tester.widget<IconButton>(
      find.widgetWithIcon(IconButton, Icons.settings_outlined),
    );
    button.onPressed!();
    button.onPressed!();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Retour'));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsNothing);
    await stop(tester);
  });

  final lockTitle = find.text('MyDiary est verrouillé');
  final codeField = find.widgetWithText(TextField, 'Code');

  Future<void> ctrlL(WidgetTester tester) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
  }

  Future<void> unlock(WidgetTester tester, String code) async {
    await tester.enterText(codeField, code);
    await tester.tap(find.text('Déverrouiller'));
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
  }

  Future<void> lockedEditor(WidgetTester tester) async {
    device.code = '1234';
    await start(tester, folder: root.path);
    await unlock(tester, '1234');
    await tap(tester, find.byTooltip('Nouvelle entrée'));
    await ctrlL(tester);
  }

  testWidgets('bouton retour sans effet sous le verrou', (tester) async {
    await lockedEditor(tester);
    expect(await tester.binding.handlePopRoute(), isTrue);
    await settle(tester);
    await unlock(tester, '1234');
    expect(find.byType(EditScreen), findsOneWidget);
    await stop(tester);
  });

  testWidgets('geste retour sans effet sous le verrou', (tester) async {
    await lockedEditor(tester);
    Future<void> send(String method, [Object? args]) =>
        tester.binding.defaultBinaryMessenger.handlePlatformMessage(
          SystemChannels.backGesture.name,
          const StandardMethodCodec().encodeMethodCall(
            MethodCall(method, args),
          ),
          (_) {},
        );
    await send('startBackGesture', <String, Object>{
      'touchOffset': <double>[5, 300],
      'progress': 0.0,
      'swipeEdge': 0,
    });
    await send('commitBackGesture');
    await settle(tester);
    await unlock(tester, '1234');
    expect(find.byType(EditScreen), findsOneWidget);
    await stop(tester);
  });

  final cover = find.byKey(const Key('cache'));

  Future<void> states(WidgetTester tester, List<AppLifecycleState> list) async {
    list.forEach(tester.binding.handleAppLifecycleStateChanged);
  }

  const leave = [AppLifecycleState.inactive, AppLifecycleState.hidden];
  const back = [AppLifecycleState.inactive, AppLifecycleState.resumed];

  testWidgets('Android : écran masqué dès le départ en arrière-plan', (
    tester,
  ) async {
    device
      ..system = true
      ..lock = true;
    await start(tester, folder: root.path);
    await states(tester, leave);
    // Les images sont suspendues : il faut en avoir forcé une.
    expect(tester.binding.hasScheduledFrame, isTrue);
    await tester.pump();
    expect(cover, findsOneWidget);
    // Retour rapide (sélecteur de fichiers, invite système) : rien de bloqué.
    device.clock = device.clock.add(const Duration(seconds: 30));
    await states(tester, back);
    await tester.pumpAndSettle();
    expect(cover, findsNothing);
    expect(lockTitle, findsNothing);

    device.authOk = false;
    await states(tester, leave);
    device.clock = device.clock.add(const Duration(minutes: 2));
    await states(tester, back);
    await tester.pumpAndSettle();
    expect(cover, findsNothing);
    expect(lockTitle, findsOneWidget);
    await stop(tester);
  });

  testWidgets('Android, verrou désactivé : pas de masque', (tester) async {
    device.system = true;
    await start(tester, folder: root.path);
    await states(tester, leave);
    await tester.pump();
    expect(cover, findsNothing);
    await states(tester, back);
    await stop(tester);
  });

  testWidgets('Android : verrou activé depuis peu, masqué aussi', (
    tester,
  ) async {
    device.system = true;
    await start(tester, folder: root.path);
    device.lock = true;
    await states(tester, leave);
    await tester.idle();
    expect(tester.binding.hasScheduledFrame, isTrue);
    await tester.pump();
    expect(cover, findsOneWidget);
    await states(tester, back);
    await stop(tester);
  });

  testWidgets('réglages pas encore lus : le code existant reste exigé', (
    tester,
  ) async {
    device.code = '1234';
    await start(tester, folder: root.path);
    await unlock(tester, '1234');
    final gate = device.lockGate = Completer<void>();
    await tap(tester, find.byTooltip('Réglages'));
    await tester.tap(
      find.widgetWithText(SwitchListTile, 'Verrouiller l\'appli'),
    );
    await tester.pump();
    gate.complete();
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'Nouveau code'), findsNothing);
    expect(find.widgetWithText(TextField, 'Code actuel'), findsOneWidget);
    await tester.tap(find.text('Annuler'));
    await tester.pumpAndSettle();
    expect(device.code, '1234');
    await stop(tester);
  });

  testWidgets('état illisible : Ctrl+L et l\'inactivité verrouillent', (
    tester,
  ) async {
    device.code = '1234';
    await start(tester, folder: root.path);
    await unlock(tester, '1234');
    device.lockThrows = true;
    await ctrlL(tester);
    expect(lockTitle, findsOneWidget);
    await unlock(tester, '1234');
    device.clock = device.clock.add(const Duration(minutes: 5));
    await tester.pump(const Duration(seconds: 30));
    await tester.pumpAndSettle();
    expect(lockTitle, findsOneWidget);
    await stop(tester);
  });

  testWidgets('écran sécurisé en échec, verrou désactivé : ouvert', (
    tester,
  ) async {
    device.secureThrows = true;
    await start(tester, folder: root.path);
    expect(lockTitle, findsNothing);
    await stop(tester);
  });

  testWidgets('désactivé par défaut', (tester) async {
    write('2026/12/a.md', entry);
    await start(tester, folder: root.path);
    expect(find.text('Une belle journée.'), findsOneWidget);
    expect(lockTitle, findsNothing);
    await ctrlL(tester);
    expect(lockTitle, findsNothing);
    expect(device.secure, false);
    await stop(tester);
  });

  testWidgets('ouverture verrouillée : aucune entrée visible', (tester) async {
    write('2026/12/a.md', entry);
    device.code = '1234';
    await start(tester, folder: root.path);
    expect(lockTitle, findsOneWidget);
    expect(find.text('Une belle journée.'), findsNothing);
    expect(find.byTooltip('Réglages'), findsNothing);
    expect(find.bySemanticsLabel('Une belle journée.'), findsNothing);
    await stop(tester);
  });

  testWidgets('mauvais code reste verrouillé', (tester) async {
    write('2026/12/a.md', entry);
    device.code = '1234';
    await start(tester, folder: root.path);

    await tester.enterText(codeField, '0000');
    // Envois répétés pendant la vérification : un seul calcul.
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    await tester.tap(find.text('Déverrouiller'));
    await tester.pump();
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(device.checks, 1);
    expect(find.text('Code incorrect.'), findsOneWidget);
    expect(lockTitle, findsOneWidget);
    expect(find.text('Une belle journée.'), findsNothing);

    await unlock(tester, '1234');
    expect(lockTitle, findsNothing);
    expect(find.text('Une belle journée.'), findsOneWidget);
    // Les raccourcis marchent dès le déverrouillage.
    await ctrlF(tester);
    expect(searchFocused(tester), isTrue);
    await stop(tester);
  });

  testWidgets('saisie conservée après déverrouillage', (tester) async {
    device.code = '1234';
    await start(tester, folder: root.path);
    await unlock(tester, '1234');
    await tap(tester, find.byTooltip('Nouvelle entrée'));
    await tester.enterText(bodyField, 'En cours');
    await ctrlL(tester);
    expect(find.text('En cours'), findsNothing);

    // Fenêtre fermée sous le verrou : le brouillon est écrit.
    final exit = tester.binding.handleRequestAppExit();
    await settle(tester);
    expect(await exit, AppExitResponse.exit);
    expect(draftFile().readAsStringSync(), contains('En cours'));

    await unlock(tester, '1234');
    expect(find.text('En cours'), findsOneWidget);
    // Le focus revient au texte.
    expect(
      FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<EditScreen>(),
      isNotNull,
    );
    await stop(tester);
  });

  testWidgets('Ctrl+L verrouille sur PC, et 5 min sans activité', (
    tester,
  ) async {
    write('2026/12/a.md', entry);
    device.code = '1234';
    await start(tester, folder: root.path);
    await unlock(tester, '1234');
    await ctrlL(tester);
    expect(lockTitle, findsOneWidget);
    await unlock(tester, '1234');

    device.clock = device.clock.add(const Duration(minutes: 4));
    await tester.pump(const Duration(seconds: 30));
    expect(lockTitle, findsNothing);
    // Une activité repousse l'échéance.
    await tester.sendKeyEvent(LogicalKeyboardKey.shiftLeft);
    device.clock = device.clock.add(const Duration(minutes: 4));
    await tester.pump(const Duration(seconds: 30));
    expect(lockTitle, findsNothing);
    device.clock = device.clock.add(const Duration(minutes: 1));
    await tester.pump(const Duration(seconds: 30));
    await tester.pumpAndSettle();
    expect(lockTitle, findsOneWidget);
    expect(find.text('Une belle journée.'), findsNothing);
    await stop(tester);
  });

  testWidgets('rien n\'est atteignable sous le verrou (Ctrl+S, Tab, dialogue '
      'ouvert)', (tester) async {
    device.code = '1234';
    await start(tester, folder: root.path);
    await unlock(tester, '1234');
    await tap(tester, find.byTooltip('Nouvelle entrée'));
    await tester.enterText(bodyField, 'Secret');
    await tap(tester, find.text('+ étiquette'));
    expect(find.text('Ajouter'), findsOneWidget);
    await ctrlL(tester);
    expect(find.text('Ajouter'), findsNothing);

    for (var i = 0; i < 6; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final context = FocusManager.instance.primaryFocus?.context;
      expect(context?.findAncestorWidgetOfExactType<LockScreen>(), isNotNull);
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await ctrlS(tester);
    expect(entries(), isEmpty);
    expect(find.text('Secret'), findsNothing);

    await unlock(tester, '1234');
    expect(find.text('Ajouter'), findsOneWidget);
    await stop(tester);
  });

  testWidgets(
    'Android : demandé à l\'ouverture et après 1 min en arrière-plan',
    (tester) async {
      write('2026/12/a.md', entry);
      device
        ..system = true
        ..lock = true;
      await start(tester, folder: root.path);
      // Demandé tout de suite, accepté.
      expect(device.auths, 1);
      expect(device.secure, true);
      expect(find.text('Une belle journée.'), findsOneWidget);

      Future<void> away(Duration time) async {
        for (final state in [
          AppLifecycleState.inactive,
          AppLifecycleState.hidden,
          AppLifecycleState.paused,
        ]) {
          tester.binding.handleAppLifecycleStateChanged(state);
        }
        device.clock = device.clock.add(time);
        for (final state in [
          AppLifecycleState.hidden,
          AppLifecycleState.inactive,
          AppLifecycleState.resumed,
        ]) {
          tester.binding.handleAppLifecycleStateChanged(state);
        }
        await tester.pumpAndSettle();
      }

      // Sélecteur de fichiers : moins d'une minute, pas de verrou.
      await away(const Duration(seconds: 50));
      expect(lockTitle, findsNothing);

      device.authOk = false;
      await away(const Duration(minutes: 2));
      expect(lockTitle, findsOneWidget);
      expect(device.auths, 2);
      expect(find.text('Une belle journée.'), findsNothing);

      // Le code du téléphone ouvre une autre activité : pas de nouveau verrou.
      device.authOk = true;
      await tester.tap(find.text('Déverrouiller'));
      await away(const Duration(minutes: 2));
      expect(lockTitle, findsNothing);
      expect(device.auths, 3);
      await stop(tester);
    },
  );

  testWidgets('Android : téléphone sans verrouillage, verrou à désactiver', (
    tester,
  ) async {
    device
      ..system = true
      ..lock = true
      ..canAuth = false;
    await start(tester, folder: root.path);
    expect(lockTitle, findsOneWidget);
    expect(device.auths, 0);
    expect(find.textContaining('plus de verrouillage'), findsOneWidget);
    await tester.tap(find.text('Désactiver le verrou'));
    await tester.pumpAndSettle();
    expect(lockTitle, findsNothing);
    expect(device.lock, false);
    expect(device.secure, false);
    await stop(tester);
  });

  final lockSwitch = find.widgetWithText(
    SwitchListTile,
    'Verrouiller l\'appli',
  );

  testWidgets('écran sécurisé en échec : le verrou se désactive quand même', (
    tester,
  ) async {
    device
      ..system = true
      ..lock = true
      ..canAuth = false
      ..secureThrows = true;
    await start(tester, folder: root.path);
    await tester.tap(find.text('Déverrouiller'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Désactiver le verrou'));
    await tester.pumpAndSettle();
    expect(device.lock, false);
    expect(find.text('Désactiver le verrou'), findsNothing);
    await stop(tester);
  });

  testWidgets('écran sécurisé en échec : l\'interrupteur suit le réglage', (
    tester,
  ) async {
    device
      ..system = true
      ..secureThrows = true;
    await start(tester, folder: root.path);
    await tester.tap(find.byTooltip('Réglages'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(SwitchListTile, 'Verrouiller l\'appli'),
    );
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<SwitchListTile>(
            find.widgetWithText(SwitchListTile, 'Verrouiller l\'appli'),
          )
          .value,
      true,
    );
    expect(find.text('Verrou activé.'), findsOneWidget);
    await stop(tester);
  });

  testWidgets('Android sans verrouillage système : activation refusée', (
    tester,
  ) async {
    device
      ..system = true
      ..canAuth = false;
    await settings(tester);
    await tester.tap(lockSwitch);
    await tester.pumpAndSettle();
    expect(find.textContaining('verrouillage d\'écran'), findsOneWidget);
    expect(device.lock, false);
    expect(device.auths, 0);

    device.canAuth = true;
    await tester.tap(lockSwitch);
    await tester.pumpAndSettle();
    expect(device.lock, true);
    expect(device.secure, true);
    expect(device.auths, 1);

    // Désactiver demande aussi le système.
    device.authOk = false;
    await tester.tap(lockSwitch);
    await tester.pumpAndSettle();
    expect(device.lock, true);
    await stop(tester);
  });

  testWidgets('PC : code saisi deux fois, désactiver demande le code', (
    tester,
  ) async {
    await settings(tester);
    expect(find.text('Changer le code'), findsNothing);
    await tester.tap(lockSwitch);
    await tester.pumpAndSettle();
    final first = find.widgetWithText(TextField, 'Nouveau code');
    final second = find.widgetWithText(TextField, 'Confirmer le code');
    await tester.enterText(first, '123');
    await tester.enterText(second, '123');
    await tester.tap(find.text('Valider'));
    await tester.pumpAndSettle();
    expect(find.text('Au moins 4 caractères.'), findsOneWidget);
    await tester.enterText(first, '1234');
    await tester.enterText(second, '1235');
    await tester.tap(find.text('Valider'));
    await tester.pumpAndSettle();
    expect(find.text('Les deux codes diffèrent.'), findsOneWidget);
    expect(device.code, isNull);
    await tester.enterText(second, '1234');
    await tester.tap(find.text('Valider'));
    await tester.pumpAndSettle();
    expect(device.code, '1234');
    expect(find.text('Changer le code'), findsOneWidget);

    // Changer : le code actuel d'abord.
    await tester.tap(find.text('Changer le code'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Code actuel'),
      '0000',
    );
    await tester.tap(find.text('Valider'));
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('Code incorrect.'), findsOneWidget);
    expect(find.text('Nouveau code'), findsNothing);
    expect(device.code, '1234');

    // Désactiver : mauvais puis bon code.
    await tester.tap(lockSwitch);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Code actuel'),
      '1234',
    );
    await tester.tap(find.text('Valider'));
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(device.code, isNull);
    expect(find.text('Changer le code'), findsNothing);
    await stop(tester);
  });

  test('chemin réel d\'une archive choisie', () {
    String? path(String uri) => archivePath(Uri.parse(uri));
    const docs = 'content://com.android.externalstorage.documents/document';
    expect(
      path('file:///home/a%20b.zip'),
      Platform.isWindows ? r'\home\a b.zip' : '/home/a b.zip',
    );
    expect(
      path('$docs/primary%3ADownload%2Fj.zip'),
      '/storage/emulated/0/Download/j.zip',
    );
    expect(path('$docs/1A2B-3C4D%3Aj.zip'), '/storage/1A2B-3C4D/j.zip');
    expect(path('$docs/home%3Aj.zip'), '/storage/emulated/0/Documents/j.zip');
    expect(
      path(
        'content://com.android.providers.downloads.documents/document/'
        'raw%3A%2Fstorage%2Femulated%2F0%2FDownload%2Fj.zip',
      ),
      '/storage/emulated/0/Download/j.zip',
    );
    expect(
      path(
        'content://com.android.providers.downloads.documents/document/msf%3A12',
      ),
      isNull,
    );
  });

  group('suivis', () {
    const config =
        'suivis:\n'
        '  - {nom: Dépenses, type: nombre, unite: "€"}\n'
        '  - {nom: Sport, type: nombre, unite: min}\n'
        '  - {nom: Repas, type: texte}\n';
    Finder field(String name) => find.byKey(Key('suivi-$name'));

    test('parseNumber accepte la virgule, refuse le reste', () {
      expect(parseNumber('12,50'), 12.5);
      expect(parseNumber('1 234,5'), 1234.5);
      expect(parseNumber('1\u00A0234,5'), 1234.5);
      expect(parseNumber('1\u202F234,5'), 1234.5);
      expect(parseNumber('45'), isA<int>().having((n) => n, 'valeur', 45));
      expect(parseNumber('12,'), 12);
      expect(parseNumber('100'), 100);
      expect(parseNumber('0,1'), 0.1);
      expect(parseNumber('-3'), -3);
      expect(parseNumber('007'), 7);
      expect(parseNumber('123456789012345'), 123456789012345);
      // Au-delà de 15 chiffres, le nombre enregistré ne serait pas celui tapé.
      for (final lossy in [
        '1234567890123456,7',
        '12345678901234567',
        '99999999999999999999',
      ]) {
        expect(parseNumber(lossy), isNull, reason: lossy);
      }
      expect(parseNumber('-3.5'), -3.5);
      for (final bad in ['', ' ', 'abc', '1e999', 'NaN', 'Infinity', '1,2,3']) {
        expect(parseNumber(bad), isNull, reason: bad);
      }
      expect(formatNumber(12.5), '12,5');
      expect(formatNumber(12.0), '12');
      expect(formatNumber(45), '45');
    });

    testWidgets('saisie enregistrée, champ vidé retiré', (tester) async {
      write('.mydiary/journal.yaml', config);
      write(
        '2026/12/a.md',
        '---\nsuivis: {"Dépenses": 3, "Repas": "riz"}\n---\nAvant\n',
      );
      await start(tester, folder: root.path);
      await tap(tester, find.byTooltip('Nouvelle entrée'));
      expect(find.text('Dépenses'), findsOneWidget);
      await tester.enterText(field('Dépenses'), '12,50');
      await tap(tester, find.byTooltip('Enregistrer'));
      final created = entries().firstWhere((f) => !f.path.endsWith('a.md'));
      expect(created.readAsStringSync(), contains('suivis: {"Dépenses":12.5}'));

      await tap(tester, find.textContaining('Avant'));
      await tap(tester, find.byTooltip('Modifier'));
      await tester.enterText(field('Dépenses'), '');
      await tap(tester, find.byTooltip('Enregistrer'));
      final saved = parseEntry(
        File(p.join(root.path, '2026/12/a.md')).readAsStringSync(),
      );
      expect(saved.trackers, {'Repas': 'riz'});
      await stop(tester);
    });

    testWidgets('saisie illisible : message, rien enregistré, brouillon', (
      tester,
    ) async {
      write('.mydiary/journal.yaml', config);
      await start(tester, folder: root.path);
      await tap(tester, find.byTooltip('Nouvelle entrée'));
      await tester.enterText(field('Dépenses'), 'abc');
      await tester.tap(find.byTooltip('Enregistrer'));
      await until(tester, find.text('« Dépenses » n\'est pas un nombre.'));
      expect(find.byType(EditScreen), findsOneWidget);
      expect(entries(), isEmpty);
      expect(draftFile().readAsStringSync(), contains('abc'));
      await stop(tester);
    });

    testWidgets('valeur ancienne non numérique ou sans définition gardée', (
      tester,
    ) async {
      write('.mydiary/journal.yaml', config);
      write(
        '2026/12/a.md',
        '---\nsuivis: {"Sport": "une heure", "Humeur du chat": 7}\n---\n'
            'Avant\n',
      );
      await start(tester, folder: root.path);
      await tap(tester, find.textContaining('Avant'));
      expect(find.text('Sport : une heure'), findsOneWidget);
      expect(find.text('Humeur du chat : 7'), findsOneWidget);
      await tap(tester, find.byTooltip('Modifier'));
      expect(find.widgetWithText(TextField, 'Humeur du chat'), findsOneWidget);
      await tester.enterText(bodyField, 'Après');
      await tap(tester, find.byTooltip('Enregistrer'));
      expect(find.byType(EditScreen), findsNothing);
      final saved = parseEntry(entries().single.readAsStringSync());
      expect(saved.body, 'Après');
      expect(saved.trackers, {'Sport': 'une heure', 'Humeur du chat': 7});
      await stop(tester);
    });

    testWidgets('la lecture montre valeur et unité', (tester) async {
      write('.mydiary/journal.yaml', config);
      write(
        '2026/12/a.md',
        '---\nsuivis: {"Dépenses": 12.5, "Repas": "salade"}\n---\nTexte\n',
      );
      await start(tester, folder: root.path);
      await tap(tester, find.textContaining('Texte'));
      expect(find.text('Dépenses : 12,5 €'), findsOneWidget);
      expect(find.text('Repas : salade'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('journal.yaml illisible : message, valeurs gardées', (
      tester,
    ) async {
      write('.mydiary/journal.yaml', 'suivis: [');
      write('2026/12/a.md', '---\nsuivis: {"Dépenses": 12.5}\n---\nAvant\n');
      await start(tester, folder: root.path);
      await tap(tester, find.textContaining('Avant'));
      expect(find.text('Dépenses : 12,5'), findsOneWidget);
      await tap(tester, find.byTooltip('Modifier'));
      expect(find.text('Liste des suivis illisible.'), findsOneWidget);
      await tester.enterText(bodyField, 'Après');
      await tap(tester, find.byTooltip('Enregistrer'));
      final saved = parseEntry(entries().single.readAsStringSync());
      expect(saved.body, 'Après');
      expect(saved.trackers, {'Dépenses': 12.5});
      await stop(tester);
    });

    testWidgets('journal.yaml illisible : saisie non numérique bloquée', (
      tester,
    ) async {
      write('.mydiary/journal.yaml', 'suivis: [');
      write('2026/12/a.md', '---\nsuivis: {"Dépenses": 12.5}\n---\nAvant\n');
      await start(tester, folder: root.path);
      await tap(tester, find.textContaining('Avant'));
      await tap(tester, find.byTooltip('Modifier'));
      await tester.enterText(field('Dépenses'), 'abc');
      await tester.tap(find.byTooltip('Enregistrer'));
      await until(tester, find.text('« Dépenses » n\'est pas un nombre.'));
      expect(find.byType(EditScreen), findsOneWidget);
      expect(parseEntry(entries().single.readAsStringSync()).trackers, {
        'Dépenses': 12.5,
      });
      await stop(tester);
    });

    testWidgets('brouillon repris : nombre sans définition toujours vérifié', (
      tester,
    ) async {
      write('2026/12/a.md', '---\nsuivis: {"Pas": 7}\n---\nAvant\n');
      await start(tester, folder: root.path);
      await tap(tester, find.textContaining('Avant'));
      await tap(tester, find.byTooltip('Modifier'));
      await tester.enterText(field('Pas'), 'abc');
      await tap(tester, find.byTooltip('Retour'));
      await tap(tester, find.byTooltip('Modifier'));
      await tap(tester, find.text('Reprendre'));
      await tester.tap(find.byTooltip('Enregistrer'));
      await until(tester, find.text('« Pas » n\'est pas un nombre.'));
      expect(find.byType(EditScreen), findsOneWidget);
      expect(parseEntry(entries().single.readAsStringSync()).trackers, {
        'Pas': 7,
      });
      await stop(tester);
    });
  });

  group('modèles', () {
    final soir = builtInTemplates['Le soir']!;
    final trois = builtInTemplates['Trois bonnes choses']!;
    String body(WidgetTester tester) =>
        tester.widget<TextField>(bodyField).controller!.text;
    Future<void> choose(WidgetTester tester, String name) async {
      await tap(tester, find.byTooltip('Modèle'));
      await tap(tester, find.text(name).last);
    }

    testWidgets('nouvelle entrée : modèle par défaut ; existante : inchangée', (
      tester,
    ) async {
      write('2026/12/a.md', entry);
      await start(tester, folder: root.path);
      await tap(tester, find.byTooltip('Nouvelle entrée'));
      expect(body(tester), soir);
      expect(find.byTooltip('Modèle'), findsOneWidget);
      await tap(tester, find.byTooltip('Retour'));
      expect(draftFile().existsSync(), isFalse);

      await tap(tester, find.text('Une belle journée.'));
      await tap(tester, find.byTooltip('Modifier'));
      expect(body(tester), 'Une belle journée.\n');
      expect(find.byTooltip('Modèle'), findsNothing);
      await stop(tester);
    });

    testWidgets('intacte : ni fichier ni brouillon', (tester) async {
      await start(tester, folder: root.path);
      await tap(tester, find.byTooltip('Nouvelle entrée'));
      await ctrlS(tester);
      expect(find.byType(EditScreen), findsNothing);
      expect(entries(), isEmpty);
      expect(draftFile().existsSync(), isFalse);

      await tap(tester, find.byTooltip('Nouvelle entrée'));
      await tester.enterText(bodyField, '${soir}Fini.');
      await tester.pump(const Duration(seconds: 2));
      await waitFor(tester, draftFile().existsSync);
      expect(draftFile().existsSync(), isTrue);
      await tester.enterText(bodyField, soir);
      await tester.pump(const Duration(seconds: 2));
      await waitFor(tester, () => !draftFile().existsSync());
      expect(draftFile().existsSync(), isFalse);
      await tap(tester, find.byTooltip('Retour'));
      expect(entries(), isEmpty);
      expect(draftFile().existsSync(), isFalse);
      await stop(tester);
    });

    testWidgets('humeur sur le modèle : enregistrée', (tester) async {
      await start(tester, folder: root.path);
      await tap(tester, find.byTooltip('Nouvelle entrée'));
      await tap(tester, find.byTooltip('Humeur 4 sur 5'));
      await tap(tester, find.byTooltip('Enregistrer'));
      final saved = parseEntry(entries().single.readAsStringSync());
      expect(saved.mood, 4);
      expect(saved.body, soir);
      await stop(tester);
    });

    testWidgets('choisir un modèle ne touche pas un texte tapé', (
      tester,
    ) async {
      await start(tester, folder: root.path);
      await tap(tester, find.byTooltip('Nouvelle entrée'));
      await choose(tester, 'Trois bonnes choses');
      expect(body(tester), trois);
      await choose(tester, 'Aucun');
      expect(body(tester), '');
      await choose(tester, 'Le soir');
      expect(body(tester), soir);

      await tester.enterText(bodyField, 'Mon texte');
      await choose(tester, 'Trois bonnes choses');
      expect(body(tester), 'Mon texte\n\n$trois');
      await choose(tester, 'Aucun');
      expect(body(tester), 'Mon texte\n\n$trois');
      await stop(tester);
    });

    testWidgets('défaut aucun ou supprimé : entrée vide', (tester) async {
      write('.mydiary/journal.yaml', 'modele: ""\n');
      await start(tester, folder: root.path);
      await tap(tester, find.byTooltip('Nouvelle entrée'));
      expect(body(tester), '');
      await tap(tester, find.byTooltip('Retour'));

      write('.mydiary/journal.yaml', 'modele: Disparu\n');
      await tap(tester, find.byTooltip('Nouvelle entrée'));
      expect(body(tester), '');
      await stop(tester);
    });

    testWidgets('un brouillon repris garde son texte', (tester) async {
      await start(tester, folder: root.path);
      await tap(tester, find.byTooltip('Nouvelle entrée'));
      await tester.enterText(bodyField, 'En cours');
      await tap(tester, find.byTooltip('Retour'));
      await tap(tester, find.byTooltip('Nouvelle entrée'));
      await tap(tester, find.text('Reprendre'));
      expect(body(tester), 'En cours');
      await stop(tester);
    });
  });

  group('conflits', () {
    const entry = '2026/12/2026-12-16-213045.md';
    String copyOf(String path, [String device = 'ABC2DEF']) =>
        '${p.withoutExtension(path)}'
        '.sync-conflict-20261217-101500-$device.md';
    final copy = copyOf(entry);
    const mine =
        '---\nhumeur: 4\netiquettes: ["ici"]\npersonnes: ["Ana"]\n---\n'
        'Écrit sur le PC.';
    const theirs =
        '---\nhumeur: 2\netiquettes: ["là"]\npersonnes: ["Bo"]\n---\n'
        'Écrit sur le téléphone.';
    const keepThis = 'Garder celle-ci';
    const both = 'Garder les deux';
    const trash = 'Mettre à la corbeille';
    const changed = 'Cette entrée a changé : relisez les deux versions.';

    bool there(String path) => File(p.join(root.path, path)).existsSync();
    String text(String path) =>
        File(p.join(root.path, path)).readAsStringSync();

    /// Atteint le bouton à la tabulation puis l'active.
    Future<void> press(WidgetTester tester, String label, [int nth = 0]) async {
      final button = tester.element(
        find.ancestor(
          of: find.text(label).at(nth),
          matching: find.bySubtype<ButtonStyleButton>(),
        ),
      );
      bool focused() {
        final context = FocusManager.instance.primaryFocus?.context;
        var inside = context == button;
        context?.visitAncestorElements((e) {
          inside = inside || e == button;
          return !inside;
        });
        return inside;
      }

      for (var i = 0; i < 30 && !focused(); i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      expect(focused(), isTrue, reason: '$label inaccessible au clavier');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
    }

    Future<void> open(
      WidgetTester tester, {
      JournalStore Function(Directory) openStore = SyncStore.new,
    }) async {
      await start(tester, folder: root.path, openStore: openStore);
      await press(tester, 'Voir');
    }

    testWidgets('bandeau absent sans conflit', (tester) async {
      write(entry, mine);
      await start(tester, folder: root.path);
      expect(find.textContaining('deux versions'), findsNothing);
      expect(find.text('Voir'), findsNothing);
      await stop(tester);
    });

    testWidgets('bandeau compte les entrées, pas les fichiers', (tester) async {
      write(entry, mine);
      write(copy, theirs);
      write(copyOf(entry, 'XYZ7XYZ'), theirs);
      await start(tester, folder: root.path);
      expect(find.text('1 entrée a deux versions'), findsOneWidget);
      write(copyOf('2026/12/autre.md'), theirs);
      await resume(tester);
      expect(find.text('2 entrées ont deux versions'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('les deux versions affichées en entier', (tester) async {
      write(entry, mine);
      write(copy, theirs);
      await open(tester);
      for (final shown in [
        'Écrit sur le PC.',
        'Écrit sur le téléphone.',
        'Belle journée',
        'Journée maussade',
        '#ici',
        '#là',
        'Ana',
        'Bo',
      ]) {
        expect(find.text(shown), findsOneWidget, reason: shown);
      }
      expect(find.textContaining('Modifiée le '), findsNWidgets(2));
      expect(find.text(keepThis), findsNWidgets(2));
      expect(find.text(trash), findsNothing);
      Offset at(String s) => tester.getTopLeft(find.text(s));
      // 800 px : côte à côte.
      expect(at('Écrit sur le PC.').dy, at('Écrit sur le téléphone.').dy);
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpAndSettle();
      expect(at('Écrit sur le PC.').dx, at('Écrit sur le téléphone.').dx);
      expect(tester.takeException(), isNull);
      await stop(tester);
    });

    for (final (name, label, nth, kept, entries) in [
      ('garder l\'original', keepThis, 0, mine, 1),
      ('garder la copie', keepThis, 1, theirs, 1),
      ('garder les deux', both, 0, mine, 2),
    ]) {
      testWidgets('chaque choix au clavier retire le bandeau : $name', (
        tester,
      ) async {
        write(entry, mine);
        write(copy, theirs);
        await open(tester);
        await press(tester, label, nth);
        expect(find.textContaining('deux versions'), findsNothing);
        expect(there(copy), isFalse);
        expect(text(entry), kept);
        expect(find.byType(ListTile), findsNWidgets(entries));
        await stop(tester);
      });
    }

    for (final (label, survives) in [(keepThis, true), (trash, false)]) {
      testWidgets('original absent : $label', (tester) async {
        write(copy, theirs);
        await open(tester);
        expect(find.text('Écrit sur le téléphone.'), findsOneWidget);
        expect(find.text(keepThis), findsOneWidget);
        expect(find.text(both), findsNothing);
        await press(tester, label);
        expect(find.textContaining('deux versions'), findsNothing);
        expect(there(copy), isFalse);
        expect(there(entry), survives);
        expect(there('.corbeille/$copy'), !survives);
        await stop(tester);
      });
    }

    testWidgets('changement entre-temps : message et rechargement', (
      tester,
    ) async {
      write(entry, mine);
      write(copy, theirs);
      await open(tester);
      write(entry, 'Changé ailleurs.');
      await press(tester, keepThis, 1);
      expect(find.text(changed), findsOneWidget);
      expect(find.text('Changé ailleurs.'), findsOneWidget);
      expect(text(entry), 'Changé ailleurs.');
      expect(text(copy), theirs);
      await press(tester, keepThis, 1);
      expect(text(entry), theirs);
      expect(find.text('Voir'), findsNothing);
      await stop(tester);
    });

    testWidgets('deux conflits sur une entrée, l\'un après l\'autre', (
      tester,
    ) async {
      write(entry, mine);
      write(copy, theirs);
      write(copyOf(entry, 'XYZ7XYZ'), 'Troisième version.');
      await open(tester);
      await press(tester, keepThis);
      expect(find.text('1 entrée a deux versions'), findsOneWidget);
      await press(tester, 'Voir');
      expect(find.text('Troisième version.'), findsOneWidget);
      await press(tester, keepThis);
      expect(find.textContaining('deux versions'), findsNothing);
      await stop(tester);
    });

    testWidgets('version illisible : message, et les autres restent '
        'accessibles', (tester) async {
      write(entry, mine);
      File(p.join(root.path, copy)).writeAsBytesSync([0xff, 0xfe, 0x00]);
      await open(tester);
      expect(find.textContaining('Lecture impossible.'), findsOneWidget);
      expect(find.text(keepThis), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      // Une version lisible passe avant l'illisible.
      write(copyOf(entry, 'XYZ7XYZ'), theirs);
      await resume(tester);
      await press(tester, 'Voir');
      expect(find.text('Écrit sur le téléphone.'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('colonnes nommées, original disparu signalé', (tester) async {
      write(entry, mine);
      write(copy, theirs);
      await open(tester);
      Offset at(String s) => tester.getTopLeft(find.text(s));
      expect(at('Version actuelle').dx, lessThan(at('Version en conflit').dx));
      expect(find.text('L\'entrée d\'origine n\'existe plus.'), findsNothing);
      File(p.join(root.path, entry)).deleteSync();
      await press(tester, keepThis, 1);
      expect(find.text('Version actuelle'), findsNothing);
      expect(find.text('Version en conflit'), findsOneWidget);
      expect(find.text('L\'entrée d\'origine n\'existe plus.'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('date d\'entrée, favori et clés inconnues visibles', (
      tester,
    ) async {
      write(entry, '---\ndate: 2026-12-16T21:30:00+01:00\n---\nPareil.');
      write(
        copy,
        '---\ndate: 2026-12-15T08:05:00+01:00\nfavori: true\n'
        'meteo: "pluie"\nlieux: ["gare"]\n---\nPareil.',
      );
      await open(tester);
      for (final shown in [
        '16 déc. 2026, 21:30',
        '15 déc. 2026, 08:05',
        'meteo: "pluie"',
        'lieux: ["gare"]',
      ]) {
        expect(find.text(shown), findsOneWidget, reason: shown);
      }
      expect(find.bySemanticsLabel(RegExp('Favori')), findsOneWidget);
      await stop(tester);
    });

    testWidgets('les suivis des deux versions visibles', (tester) async {
      write('.mydiary/journal.yaml', 'suivis: [');
      write(entry, '---\nsuivis: {"Dépenses": 12.5}\n---\nPareil.');
      write(copy, '---\nsuivis: {"Dépenses": 8, "Repas": "riz"}\n---\nPareil.');
      await open(tester);
      for (final shown in ['Dépenses : 12,5', 'Dépenses : 8', 'Repas : riz']) {
        expect(find.text(shown), findsOneWidget, reason: shown);
      }
      await stop(tester);
    });

    testWidgets('étiquettes et noms longs à la ligne, marge du système', (
      tester,
    ) async {
      final long = List.filled(20, 'long').join(' ');
      write(entry, mine);
      write(
        copy,
        '---\netiquettes: ["$long"]\npersonnes: ["$long Bo"]\n---\nx',
      );
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      tester.view.padding = const FakeViewPadding(bottom: 48);
      addTearDown(tester.view.reset);
      await open(tester);
      for (final shown in ['#$long', '$long Bo']) {
        expect(tester.getSize(find.text(shown)).height, greaterThan(30));
      }
      final padding = tester
          .widget<SingleChildScrollView>(find.byType(SingleChildScrollView))
          .padding!;
      expect(padding.resolve(TextDirection.ltr).bottom, 80);
      expect(tester.takeException(), isNull);
      await stop(tester);
    });

    testWidgets('original illisible : nommé, et ne bloque pas les autres', (
      tester,
    ) async {
      File(p.join(root.path, entry))
        ..createSync(recursive: true)
        ..writeAsBytesSync([0xff, 0xfe, 0x00]);
      write(copy, theirs);
      await open(tester);
      expect(find.text('Lecture impossible.\n$entry'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      // Triée après : « Voir » doit sauter la première.
      write(copyOf('2026/12/zz.md'), 'Dernière.');
      await resume(tester);
      await press(tester, 'Voir');
      expect(find.text('Dernière.'), findsOneWidget);
      await stop(tester);
    });
  });

  group('rafraîchissement', () {
    const path = '2026/12/a.md';

    Future<void> wait(WidgetTester tester) async {
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
    }

    Future<void> open(WidgetTester tester, String text) async {
      write(path, text);
      await start(tester, folder: root.path);
      await tester.tap(find.byType(ListTile));
      await tester.pumpAndSettle();
    }

    testWidgets('un fichier arrivé apparaît dans les 10 s', (tester) async {
      write(path, entry);
      await start(tester, folder: root.path);
      await tester.enterText(find.byKey(const Key('recherche')), 'e');
      await tester.pumpAndSettle();
      final focus = FocusManager.instance.primaryFocus;
      write('2026/12/b.md', 'Arrivée\n');
      await wait(tester);

      expect(find.text('Arrivée'), findsOneWidget);
      expect(find.text('Effacer'), findsOneWidget);
      expect(FocusManager.instance.primaryFocus, focus);
      await stop(tester);
    });

    testWidgets('un conflit arrivé fait apparaître le bandeau', (tester) async {
      write(path, entry);
      await start(tester, folder: root.path);
      write('2026/12/a.sync-conflict-20261217-101010-ABCDEFG.md', 'Autre');
      await wait(tester);

      expect(find.text('1 entrée a deux versions'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('l\'entrée ouverte suit le fichier', (tester) async {
      final lines = List.generate(80, (i) => 'ligne $i').join('\n');
      await open(tester, lines);
      await tester.drag(
        find.byType(SingleChildScrollView),
        const Offset(0, -300),
      );
      await tester.pumpAndSettle();
      ScrollPosition scroll() =>
          tester.state<ScrollableState>(find.byType(Scrollable).last).position;
      final at = scroll().pixels;
      expect(at, greaterThan(0));
      write(path, '$lines\najout\n');
      await wait(tester);

      expect(find.textContaining('ajout', findRichText: true), findsOneWidget);
      expect(scroll().pixels, at);
      await stop(tester);
    });

    testWidgets('une photo arrivée après le texte s\'affiche', (tester) async {
      await open(tester, 'Texte\n\n![i](a/i.png)\n');
      expect(find.byType(Image), findsNothing);
      write('2026/12/a/i.png', 'x');
      await wait(tester);

      expect(find.byType(Image), findsOneWidget);
      await stop(tester);
    });

    testWidgets(
      'entrée ouverte supprimée ailleurs : « Cette entrée n\'existe plus. », '
      'sans plantage',
      (tester) async {
        await open(tester, entry);
        File(p.join(root.path, path)).deleteSync();
        await wait(tester);

        expect(find.text('Cette entrée n\'existe plus.'), findsOneWidget);
        expect(find.byTooltip('Supprimer'), findsNothing);
        expect(find.byTooltip('Modifier'), findsNothing);
        expect(tester.takeException(), isNull);

        write(path, 'Revenue\n');
        await wait(tester);
        expect(
          find.textContaining('Revenue', findRichText: true),
          findsOneWidget,
        );
        await stop(tester);
      },
    );

    testWidgets('dossier ou autorisation perdus : le texte reste affiché', (
      tester,
    ) async {
      await open(tester, 'Texte\n');
      device.access = false;
      write(path, 'Autre\n');
      await wait(tester);
      expect(find.textContaining('Texte', findRichText: true), findsOneWidget);

      device.access = true;
      root.renameSync(p.join(tmp.path, 'ailleurs'));
      await wait(tester);
      expect(find.textContaining('Texte', findRichText: true), findsOneWidget);
      expect(find.text('Cette entrée n\'existe plus.'), findsNothing);
      await stop(tester);
    });

    testWidgets('supprimer une entrée changée entre-temps : rien de supprimé', (
      tester,
    ) async {
      await open(tester, 'Ancien\n');
      await tester.tap(find.byTooltip('Supprimer'));
      await tester.pumpAndSettle();
      write(path, 'Nouveau\n');
      await wait(tester);
      // Sous le dialogue, ce que l'auteur confirme ne bouge pas.
      expect(find.textContaining('Ancien', findRichText: true), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Supprimer'));
      await tester.pumpAndSettle();

      expect(File(p.join(root.path, path)).readAsStringSync(), 'Nouveau\n');
      expect(find.textContaining('rien n\'a été supprimé'), findsOneWidget);
      expect(
        find.textContaining('Nouveau', findRichText: true),
        findsOneWidget,
      );
      await stop(tester);
    });

    testWidgets('rien en arrière-plan', (tester) async {
      write(path, entry);
      await start(tester, folder: root.path);
      await states(tester, [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
      ]);
      write('2026/12/b.md', 'Arrivée\n');
      await tester.pump(const Duration(seconds: 30));
      final rows = await index.select(index.indexedEntries).get();

      expect(rows, hasLength(1));
      await states(tester, [
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]);
      await stop(tester);
    });

    testWidgets('éditeur ouvert : saisie intacte', (tester) async {
      await open(tester, 'Ancien\n');
      await tester.tap(find.byTooltip('Modifier'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'Ma saisie');
      write(path, 'Nouveau\n');
      await wait(tester);

      expect(find.text('Ma saisie'), findsOneWidget);
      await stop(tester);
    });
  });

  group('réglages des suivis et modèles', () {
    JournalSettings journal() => JournalSettings(root);
    Future<void> open(WidgetTester tester, String tile) async {
      await settings(tester);
      await tester.scrollUntilVisible(find.text(tile), 200);
      await tester.pumpAndSettle();
      await tap(tester, find.text(tile));
    }

    Future<void> escape(WidgetTester tester) async {
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
    }

    Future<void> addTracker(WidgetTester tester, String name) async {
      await tap(tester, find.byTooltip('Ajouter un suivi'));
      await tester.enterText(find.byKey(const Key('suivi-nom')), name);
      await tap(tester, find.text('Ajouter'));
    }

    testWidgets('créer un suivi : écrit et proposé dans une entrée', (
      tester,
    ) async {
      await open(tester, 'Suivis');
      expect(find.text('Aucun suivi.'), findsOneWidget);
      await tap(tester, find.byTooltip('Ajouter un suivi'));
      await tester.enterText(find.byKey(const Key('suivi-nom')), ' Sport ');
      await tester.enterText(find.byKey(const Key('suivi-unite')), 'min');
      await tap(tester, find.text('Ajouter'));
      final sport = journal().read().trackers.single;
      expect(
        (sport.name, sport.type, sport.unit),
        ('Sport', TrackerType.number, 'min'),
      );
      expect(find.text('Sport'), findsOneWidget);

      // Vide ou déjà pris : refusé, la fenêtre reste ouverte.
      await addTracker(tester, '  ');
      expect(find.text('Donnez un nom au suivi.'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('suivi-nom')), 'sPORT');
      await tap(tester, find.text('Ajouter'));
      expect(find.text('Ce suivi existe déjà.'), findsOneWidget);
      await tap(tester, find.text('Texte'));
      expect(find.byKey(const Key('suivi-unite')), findsNothing);
      await tester.enterText(find.byKey(const Key('suivi-nom')), 'Repas');
      await tap(tester, find.text('Ajouter'));
      expect(
        [for (final t in journal().read().trackers) (t.name, t.type, t.unit)],
        [
          ('Sport', TrackerType.number, 'min'),
          ('Repas', TrackerType.text, null),
        ],
      );

      await escape(tester);
      expect(find.byType(SettingsScreen), findsOneWidget);
      await escape(tester);
      await tap(tester, find.byTooltip('Nouvelle entrée'));
      expect(find.byKey(const Key('suivi-Sport')), findsOneWidget);
      expect(find.byKey(const Key('suivi-Repas')), findsOneWidget);
      await stop(tester);
    });

    testWidgets('supprimer un suivi : confirmé, entrées inchangées', (
      tester,
    ) async {
      write(
        '.mydiary/journal.yaml',
        'suivis:\n  - {nom: Sport, type: nombre, unite: min}\n'
            '  - {nom: Repas, type: texte}\n',
      );
      const text = '---\nsuivis: {"Sport": 45}\n---\nCourse\n';
      write('2026/12/a.md', text);
      await open(tester, 'Suivis');
      expect(find.text('Nombre, en min'), findsOneWidget);
      await tap(tester, find.byTooltip('Supprimer « Sport »'));
      await tap(tester, find.text('Annuler'));
      expect(journal().read().trackers, hasLength(2));
      await tap(tester, find.byTooltip('Supprimer « Sport »'));
      await tap(tester, find.text('Supprimer'));
      expect(find.text('Sport'), findsNothing);
      expect([for (final t in journal().read().trackers) t.name], ['Repas']);
      expect(File(p.join(root.path, '2026/12/a.md')).readAsStringSync(), text);
      await stop(tester);
    });

    testWidgets('journal.yaml illisible : message, aucun ajout', (
      tester,
    ) async {
      write('.mydiary/journal.yaml', 'suivis: [');
      await open(tester, 'Suivis');
      expect(find.textContaining('illisible'), findsOneWidget);
      expect(find.byTooltip('Ajouter un suivi'), findsNothing);
      await escape(tester);
      await tester.scrollUntilVisible(find.text('Modèles'), 200);
      await tap(tester, find.text('Modèles'));
      expect(find.textContaining('illisible'), findsOneWidget);
      await tester.tap(find.text('Modèle par défaut'));
      await tester.pumpAndSettle();
      expect(find.byType(SimpleDialog), findsNothing);
      expect(
        File(p.join(root.path, '.mydiary/journal.yaml')).readAsStringSync(),
        'suivis: [',
      );
      await stop(tester);
    });

    testWidgets('modèles : créer, modifier, supprimer, choisir le défaut', (
      tester,
    ) async {
      await open(tester, 'Modèles');
      double top(String name) => tester.getTopLeft(find.text(name)).dy;

      await tap(tester, find.byTooltip('Nouveau modèle'));
      final name = find.byKey(const Key('modele-nom'));
      final body = find.byKey(const Key('modele-texte'));
      await tester.enterText(body, 'Mon début');
      for (final (bad, error) in [
        ('.cache', 'Le nom ne peut pas commencer par un point.'),
        ('le SOIR', 'Ce modèle existe déjà'),
      ]) {
        await tester.enterText(name, bad);
        await tap(tester, find.byTooltip('Enregistrer'));
        expect(find.text(error), findsOneWidget, reason: bad);
        expect(find.text('Mon début'), findsOneWidget);
      }
      await tester.enterText(name, 'Avant');
      await tap(tester, find.byTooltip('Enregistrer'));
      expect(journal().templates()['Avant'], 'Mon début');
      // Les fournis d'abord, dans l'ordre de la spec.
      final order = [...builtInTemplates.keys, 'Avant'];
      for (var i = 1; i < order.length; i++) {
        expect(top(order[i - 1]) < top(order[i]), isTrue, reason: order[i]);
      }

      await tap(tester, find.text('Idées'));
      expect(find.byKey(const Key('modele-nom')), findsNothing);
      await tester.enterText(body, 'Nouvelles idées');
      await tap(tester, find.byTooltip('Enregistrer'));
      expect(journal().templates()['Idées'], 'Nouvelles idées');

      await tap(tester, find.byTooltip('Supprimer « La semaine »'));
      await tap(tester, find.text('Annuler'));
      expect(journal().templates(), contains('La semaine'));
      await tap(tester, find.byTooltip('Supprimer « La semaine »'));
      await tap(tester, find.text('Supprimer'));
      expect(journal().templates(), isNot(contains('La semaine')));
      expect(find.text('La semaine'), findsNothing);
      expect(
        Directory(p.join(root.path, '.corbeille'))
            .listSync(recursive: true)
            .any((f) => p.basename(f.path).startsWith('La semaine')),
        isTrue,
      );

      await tap(tester, find.text('Modèle par défaut'));
      await tap(tester, find.text('Avant').last);
      expect(journal().read().defaultTemplate, 'Avant');
      await tap(tester, find.text('Modèle par défaut'));
      await tap(tester, find.text('Aucun').last);
      expect(journal().read().defaultTemplate, isNull);

      await escape(tester);
      expect(find.byType(SettingsScreen), findsOneWidget);
      await escape(tester);
      // Même ordre dans l'éditeur.
      await tap(tester, find.byTooltip('Nouvelle entrée'));
      await tap(tester, find.byTooltip('Modèle'));
      final menu = [
        'Le soir',
        'Trois bonnes choses',
        'Idées',
        'Avant',
        'Aucun',
      ];
      for (var i = 1; i < menu.length; i++) {
        expect(top(menu[i - 1]) < top(menu[i]), isTrue, reason: menu[i]);
      }
      await stop(tester);
    });

    testWidgets(
      'modèle changé ailleurs : message, texte gardé, rien d\'écrasé',
      (tester) async {
        await open(tester, 'Modèles');
        await tap(tester, find.text('Le soir'));
        final body = find.byKey(const Key('modele-texte'));
        await tester.enterText(body, 'Ma version');
        write('.mydiary/modeles/Le soir.md', 'Autre version');
        await tap(tester, find.byTooltip('Enregistrer'));
        expect(find.textContaining('a changé'), findsOneWidget);
        expect(find.text('Ma version'), findsOneWidget);
        expect(journal().templates()['Le soir'], 'Autre version');

        // Quitter avec un texte non enregistré : demandé, Continuer le garde.
        await escape(tester);
        await tap(tester, find.text('Continuer'));
        expect(find.text('Ma version'), findsOneWidget);
        await tap(tester, find.byTooltip('Retour'));
        await tap(tester, find.text('Abandonner'));
        expect(find.text('Ma version'), findsNothing);
        expect(find.text('Modèle par défaut'), findsOneWidget);

        // Sans modification, Échap revient directement.
        await tap(tester, find.text('Le soir'));
        await escape(tester);
        expect(find.text('Modèle par défaut'), findsOneWidget);
        await stop(tester);
      },
    );

    testWidgets('fermer la fenêtre pendant la saisie d\'un modèle : demandé', (
      tester,
    ) async {
      write('.mydiary/journal.yaml', 'modele: Disparu\n');
      await open(tester, 'Modèles');
      expect(find.text('Aucun (« Disparu » introuvable)'), findsOneWidget);
      await tap(tester, find.byTooltip('Nouveau modèle'));
      await tester.enterText(find.byKey(const Key('modele-texte')), 'Tapé');

      // Une seule question, même avec Échap puis la fermeture.
      await escape(tester);
      var exit = tester.binding.handleRequestAppExit();
      await settle(tester);
      expect(find.text('Continuer'), findsOneWidget);
      expect(await exit, AppExitResponse.cancel);
      await tap(tester, find.text('Continuer'));

      exit = tester.binding.handleRequestAppExit();
      await settle(tester);
      await tap(tester, find.text('Continuer'));
      expect(await exit, AppExitResponse.cancel);
      expect(find.text('Tapé'), findsOneWidget);

      exit = tester.binding.handleRequestAppExit();
      await settle(tester);
      await tap(tester, find.text('Abandonner'));
      expect(await exit, AppExitResponse.exit);
      await stop(tester);
    });

    testWidgets('les boutons ont des info-bulles', (tester) async {
      await open(tester, 'Modèles');
      for (final button in tester.widgetList<IconButton>(
        find.byType(IconButton),
      )) {
        expect(button.tooltip, isNotNull);
      }
      await escape(tester);
      await tap(tester, find.text('Suivis'));
      expect(find.byTooltip('Ajouter un suivi'), findsOneWidget);
      expect(find.byTooltip('Retour'), findsOneWidget);
      await stop(tester);
    });
  });

  group('Ce jour-là', () {
    String two(int n) => '$n'.padLeft(2, '0');
    void day(int year, int month, int d, String body, [String extra = '']) =>
        write(
          '$year/${two(month)}/$year${two(month)}${two(d)}.md',
          '---\ndate: $year-${two(month)}-${two(d)}\n$extra---\n$body\n',
        );

    // L'écran seul, à une date fixe : indépendant du calendrier du jour.
    Future<void> direct(WidgetTester tester, {bool sync = true}) async {
      tester.view.physicalSize = const Size(1080, 2340);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      index = JournalIndex(NativeDatabase.memory());
      final store = SyncStore(root);
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('fr'),
          supportedLocales: const [Locale('fr')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: MemoriesScreen(
            store: store,
            drafts: Drafts(File(p.join(tmp.path, 'brouillon.json'))),
            device: device,
            index: index,
            onChanged: () async {},
            today: DateTime(2026, 12, 18),
          ),
        ),
      );
      if (!sync) return;
      await tester.runAsync(() => index.sync(store));
      await settle(tester);
    }

    Future<void> pick(WidgetTester tester, String text) async {
      await tap(tester, find.byTooltip('Choisir une date'));
      await tap(tester, find.byIcon(Icons.edit_outlined));
      await tester.enterText(find.byType(TextField), text);
      await tap(tester, find.text('OK'));
    }

    testWidgets('années, année vide, autre date absente, retour', (
      tester,
    ) async {
      day(2025, 12, 18, 'Premier souvenir', 'humeur: 4\netiquettes: [sport]\n');
      day(2023, 12, 18, 'Troisième souvenir');
      day(2025, 12, 15, 'Autre jour');
      await direct(tester);
      expect(find.textContaining('Premier souvenir'), findsOneWidget);
      expect(find.textContaining('4/5'), findsOneWidget);
      expect(find.textContaining('sport'), findsOneWidget);
      expect(find.textContaining('Troisième souvenir'), findsOneWidget);
      expect(find.text("Rien d'écrit ce jour-là"), findsOneWidget);
      expect(find.textContaining('Autre jour'), findsNothing);
      expect(
        find.bySemanticsLabel(RegExp('2025, humeur 4 sur 5')),
        findsOneWidget,
      );

      await tap(tester, find.textContaining('Premier souvenir'));
      expect(find.byType(ReadScreen), findsOneWidget);
      await tap(tester, find.byTooltip('Retour'));
      expect(find.byType(ReadScreen), findsNothing);
      expect(find.textContaining('Premier souvenir'), findsOneWidget);
      expect(find.text('18 décembre'), findsOneWidget);
      await stop(tester);
    });

    // Date réelle du jour : sans entrée, valable tous les jours.
    testWidgets('aucun souvenir, depuis le bouton de la liste', (tester) async {
      tester.view.physicalSize = const Size(1080, 2340);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await start(tester, folder: root.path);
      await tap(tester, find.byTooltip('Ce jour-là'));
      expect(find.byType(MemoriesScreen), findsOneWidget);
      expect(find.text('Aucun souvenir à cette date.'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('choisir une date, annuler', (tester) async {
      day(2025, 12, 17, 'Hier autrefois');
      await direct(tester);
      expect(find.text('Aucun souvenir à cette date.'), findsOneWidget);

      await tap(tester, find.byTooltip('Choisir une date'));
      await tap(tester, find.text('Annuler'));
      expect(find.text('Aucun souvenir à cette date.'), findsOneWidget);

      await pick(tester, '17/12/2026');
      expect(find.textContaining('Hier autrefois'), findsOneWidget);
      expect(find.text('17 décembre'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('indicateur avant la première émission', (tester) async {
      await direct(tester, sync: false);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await stop(tester);
    });

    testWidgets('29 février', (tester) async {
      day(2024, 2, 29, 'Jour bissextile');
      day(2025, 2, 28, 'Veille');
      await direct(tester);
      await pick(tester, '29/02/2024');
      expect(find.textContaining('Jour bissextile'), findsOneWidget);
      expect(find.textContaining('Veille'), findsOneWidget);
      expect(find.text('29 février'), findsOneWidget);
      await stop(tester);
    });
  });

  group('statistiques', () {
    const config =
        'suivis:\n'
        '  - {nom: Dépenses, type: nombre, unite: "€"}\n'
        '  - {nom: Sport, type: nombre, unite: min}\n'
        '  - {nom: Repas, type: texte}\n';
    String two(int n) => '$n'.padLeft(2, '0');
    void day(DateTime d, String suivis, [String name = '']) => write(
      '${d.year}/${two(d.month)}/${d.year}${two(d.month)}${two(d.day)}$name.md',
      '---\ndate: ${d.year}-${two(d.month)}-${two(d.day)}\n'
          'suivis: $suivis\n---\nTexte\n',
    );
    final now = DateTime.now();

    Future<void> open(WidgetTester tester) async {
      await start(tester, folder: root.path);
      await tap(tester, find.byTooltip('Statistiques'));
    }

    testWidgets('total du mois, suivi texte absent, période changée', (
      tester,
    ) async {
      write('.mydiary/journal.yaml', config);
      day(now, '{"Dépenses": 12.5, "Repas": "riz"}', 'a');
      day(now, '{"Dépenses": 7}', 'b');
      await open(tester);
      expect(find.text('Dépenses'), findsOneWidget);
      expect(find.textContaining('19,5 €'), findsWidgets);
      expect(find.text('Repas'), findsNothing);

      await tap(tester, find.text('3 mois'));
      expect(tester.takeException(), isNull);
      expect(find.textContaining('19,5 €'), findsWidgets);
      await stop(tester);
    });

    testWidgets('sans suivi nombre : renvoi vers les réglages', (tester) async {
      write(
        '.mydiary/journal.yaml',
        'suivis:\n  - {nom: Repas, type: texte}\n',
      );
      await open(tester);
      expect(find.textContaining('Réglages'), findsOneWidget);
      expect(find.textContaining('Suivis'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('suivi sans valeur', (tester) async {
      write('.mydiary/journal.yaml', config);
      await open(tester);
      expect(find.text('Rien noté sur cette période'), findsWidgets);
      await stop(tester);
    });

    testWidgets('une année de données sur 360 px : pas de débordement', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      write('.mydiary/journal.yaml', config);
      for (var i = 0; i < 365; i++) {
        day(now.subtract(Duration(days: i)), '{"Sport": 30, "Dépenses": 2}');
      }
      await open(tester);
      await tap(tester, find.text('Année'));
      expect(tester.takeException(), isNull);
      await stop(tester);
    });

    testWidgets('la carte Sport a un libellé lisible', (tester) async {
      write('.mydiary/journal.yaml', config);
      for (var i = 0; i < 5; i++) {
        day(now.subtract(Duration(days: i)), '{"Sport": 54}');
      }
      await open(tester);
      await tap(tester, find.text('3 mois'));
      expect(
        find.bySemanticsLabel('Sport : 270 min, 5 jours avec une valeur'),
        findsOneWidget,
      );
      await stop(tester);
    });

    testWidgets('semaines de signes opposés : pas de plantage', (tester) async {
      write('.mydiary/journal.yaml', config);
      day(now, '{"Dépenses": 20}', 'a');
      day(now.subtract(const Duration(days: 14)), '{"Dépenses": -5}', 'b');
      await open(tester);
      await tap(tester, find.text('3 mois'));
      expect(tester.takeException(), isNull);
      await stop(tester);
    });

    testWidgets('sommes décimales et singulier', (tester) async {
      write('.mydiary/journal.yaml', config);
      day(now, '{"Dépenses": 1.1}', 'a');
      day(now, '{"Dépenses": 2.2}', 'b');
      await open(tester);
      expect(find.textContaining('3,3 €'), findsWidgets);
      expect(find.textContaining('3,3000'), findsNothing);
      expect(find.textContaining('0 jour'), findsWidgets);
      expect(find.textContaining('0 jours'), findsNothing);
      expect(find.bySemanticsLabel(RegExp('1 jour avec')), findsOneWidget);
      await stop(tester);
    });

    testWidgets('journal vide : état normal après la première émission', (
      tester,
    ) async {
      write('.mydiary/journal.yaml', config);
      await open(tester);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Rien noté sur cette période'), findsWidgets);
      await stop(tester);
    });

    // Pas de chmod sous Windows.
    testWidgets('dossier des suivis illisible : message', (tester) async {
      write('.mydiary/journal.yaml', config);
      // Sans droit de lecture, la liste du dossier lève FileSystemException.
      final dir = p.join(root.path, '.mydiary');
      Process.runSync('chmod', ['000', dir]);
      addTearDown(() => Process.runSync('chmod', ['755', dir]));
      await open(tester);
      expect(tester.takeException(), isNull);
      expect(find.textContaining('illisible'), findsOneWidget);
      await stop(tester);
    }, skip: Platform.isWindows);
  });

  group('apparence', () {
    const mine = '---\nhumeur: 4\n---\nÉcrit sur le PC.';
    const theirs = '---\nhumeur: 2\n---\nÉcrit sur le téléphone.';
    const path = '2026/12/2026-12-16-213045.md';

    /// Style effectif (hérité compris) des morceaux de texte contenant [text].
    List<TextStyle> bodies(WidgetTester tester, String text, [Type? inside]) {
      final found = <TextStyle>[];
      void walk(InlineSpan span, TextStyle style) {
        if (span is! TextSpan) return;
        final own = span.style == null ? style : style.merge(span.style);
        if (span.text?.contains(text) ?? false) found.add(own);
        span.children?.forEach((c) => walk(c, own));
      }

      for (final r in tester.widgetList<RichText>(
        find.descendant(
          of: inside == null
              ? find.byType(Navigator).last
              : find.byType(inside),
          matching: find.byType(RichText),
        ),
      )) {
        walk(r.text, const TextStyle());
      }
      return found;
    }

    testWidgets('lecture : police, taille et mode choisis, en direct', (
      tester,
    ) async {
      write(path, '---\nhumeur: 4\n---\nUne **belle** *journée*.\n\n# Titre\n');
      final c = AppearanceController(
        initial: const Appearance(
          font: 'caveat',
          size: 24,
          mode: ThemeMode.dark,
        ),
      );
      await start(tester, folder: root.path, appearance: c);
      await tap(tester, find.textContaining('belle'));
      expect(
        tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
        ThemeMode.dark,
      );
      var style = bodies(tester, 'journée', MarkdownBody).single;
      expect(style.fontFamily, 'Caveat');
      expect(style.fontSize, 24);

      await c.set(c.value.copyWith(font: 'lora', size: 20));
      await tester.pumpAndSettle();
      style = bodies(tester, 'journée', MarkdownBody).single;
      expect(style.fontFamily, 'Lora');
      expect(style.fontSize, 20);
      expect(tester.takeException(), isNull);
      await stop(tester);
    });

    testWidgets('lecture : les titres suivent police et taille', (
      tester,
    ) async {
      write(
        path,
        '---\nhumeur: 4\n---\nCorps\n\n# H1\n\n## H2\n\n### H3\n\n#### H4\n',
      );
      final c = AppearanceController();
      await start(tester, folder: root.path, appearance: c);
      await tap(tester, find.textContaining('Corps').first);
      TextStyle h(String t) => bodies(tester, t, MarkdownBody).single;
      // Valeurs d'avant la personnalisation, pour la taille 18.
      expect(
        [
          for (final t in ['H1', 'H2', 'H3', 'H4']) h(t).fontSize,
        ],
        [24.0, 22.0, 16.0, 16.0],
      );
      await c.set(c.value.copyWith(font: 'caveat', size: 26));
      await tester.pumpAndSettle();
      for (final t in ['H1', 'H2', 'H3', 'H4']) {
        expect(h(t).fontFamily, 'Caveat', reason: t);
      }
      // h3 et h4 sont plus petits que le corps par défaut (16 pour 18).
      for (final t in ['H1', 'H2']) {
        expect(h(t).fontSize!, greaterThan(26), reason: t);
      }
      expect(h('H3').fontSize, closeTo(16 * 26 / 18, 0.01));
      await c.set(c.value.copyWith(font: 'lora'));
      await tester.pumpAndSettle();
      expect(h('H2').fontFamily, 'Lora');
      await stop(tester);
    });

    testWidgets('éditeur et conflit suivent la taille choisie', (tester) async {
      write(path, mine);
      write(
        '2026/12/2026-12-16-213045.sync-conflict-20261217-101500-ABC2DEF.md',
        theirs,
      );
      final c = AppearanceController(
        initial: const Appearance(font: 'kalam', size: 22),
      );
      await start(tester, folder: root.path, appearance: c);
      await tap(tester, find.text('Voir'));
      expect(bodies(tester, 'Écrit sur le téléphone.').single.fontSize, 22);
      await tap(tester, find.byTooltip('Retour'));
      await tap(tester, find.byTooltip('Nouvelle entrée'));
      final field = tester
          .widgetList<EditableText>(find.byType(EditableText))
          .where(
            (e) => e.style.fontFamily == 'Kalam' && e.style.fontSize == 22,
          );
      expect(field, isNotEmpty);
      await stop(tester);
    });

    for (final size in [14.0, 26.0]) {
      testWidgets('taille $size à 360 px sans débordement', (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        write(path, '---\nhumeur: 4\n---\n${'Une **belle** *journée*. ' * 20}');
        for (final f in fonts) {
          final c = AppearanceController(
            initial: Appearance(font: f.id, size: size),
          );
          await start(tester, folder: root.path, appearance: c);
          await tap(tester, find.textContaining('belle').first);
          await tap(tester, find.byTooltip('Modifier'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: f.id);
          await stop(tester);
        }
      });
    }
  });

  group('écran Apparence', () {
    /// La liste est paresseuse : amène [f] à l'écran avant de s'en servir.
    Future<Finder> reveal(WidgetTester tester, Finder f) async {
      await tester.scrollUntilVisible(
        f,
        300,
        scrollable: find.descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      return f;
    }

    Future<AppearanceController> open(
      WidgetTester tester, {
      Appearance initial = const Appearance(),
      bool phone = true,
    }) async {
      if (phone) {
        tester.view.physicalSize = const Size(1080, 2340);
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);
      }
      final c = AppearanceController(initial: initial);
      await start(tester, folder: root.path, appearance: c);
      await tap(tester, find.byTooltip('Réglages'));
      await tap(tester, await reveal(tester, find.text('Apparence')));
      return c;
    }

    TextStyle preview(WidgetTester tester) =>
        tester.widget<Text>(find.byKey(const Key('apercu'))).style!;

    testWidgets('Réglages ouvre l\'écran', (tester) async {
      await open(tester);
      expect(find.byType(AppBar), findsOneWidget);
      expect(find.widgetWithText(AppBar, 'Apparence'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('Sombre : thème sombre et contrôleur', (tester) async {
      final c = await open(tester);
      await tap(tester, find.text('Sombre'));
      expect(c.value.mode, ThemeMode.dark);
      expect(
        tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
        ThemeMode.dark,
      );
      await stop(tester);
    });

    testWidgets('accent Bleu : couleur principale', (tester) async {
      final c = await open(tester);
      await tap(tester, find.bySemanticsLabel('Bleu'));
      expect(c.value.accent, 'bleu');
      final context = tester.element(find.byType(AppBar));
      expect(Theme.of(context).colorScheme.primary, accentFor('bleu').light);
      await stop(tester);
    });

    testWidgets('police Caveat : aperçu', (tester) async {
      final c = await open(tester);
      await tap(tester, find.text('Caveat'));
      expect(c.value.font, 'caveat');
      expect(preview(tester).fontFamily, 'Caveat');
      await stop(tester);
    });

    testWidgets('curseur : taille, bornes et valeur annoncée', (tester) async {
      final c = await open(tester);
      final handle = tester.ensureSemantics();
      expect(preview(tester).fontSize, 18);
      await reveal(tester, find.byType(Slider));
      await tester.drag(find.byType(Slider), const Offset(5000, 0));
      await tester.pumpAndSettle();
      expect(c.value.size, 26);
      expect(preview(tester).fontSize, 26);
      expect(find.semantics.byValue('26 points'), findsOneWidget);
      await tester.drag(find.byType(Slider), const Offset(-5000, 0));
      await tester.pumpAndSettle();
      expect(c.value.size, 14);
      expect(preview(tester).fontSize, 14);
      handle.dispose();
      await stop(tester);
    });

    testWidgets('chaque police dans sa famille, manuscrites signalées', (
      tester,
    ) async {
      await open(tester);
      for (final f in fonts) {
        final name = await reveal(tester, find.text(f.name));
        expect(name, findsOneWidget, reason: f.id);
        expect(tester.widget<Text>(name).style?.fontFamily, f.family);
      }
      expect(find.textContaining('manuscrite'), findsNWidgets(4));
      expect(
        find.text('manuscrite, moins confortable sur un long texte'),
        findsNWidgets(4),
      );
      await stop(tester);
    });

    testWidgets('Rétablir remet les défauts', (tester) async {
      final c = await open(
        tester,
        initial: const Appearance(
          mode: ThemeMode.dark,
          accent: 'rose',
          font: 'kalam',
          size: 24,
        ),
      );
      await tap(tester, await reveal(tester, find.text('Rétablir')));
      expect(c.value, const Appearance());
      await stop(tester);
    });

    testWidgets('aperçu épinglé : toujours à l\'écran et à jour', (
      tester,
    ) async {
      final c = await open(tester);
      const screen = Rect.fromLTWH(0, 0, 360, 780);
      void visible(String why) {
        final r = tester.getRect(find.byKey(const Key('apercu')));
        expect(
          screen.contains(r.topLeft) && screen.contains(r.bottomRight),
          isTrue,
          reason: '$why $r',
        );
      }

      visible('départ');
      await tap(tester, find.text('Sombre'));
      visible('thème');
      await tap(tester, find.bySemanticsLabel('Bleu'));
      visible('accent');
      await tap(tester, await reveal(tester, find.text('Caveat')));
      visible('police');
      expect(preview(tester).fontFamily, 'Caveat');
      await tester.drag(find.byType(Slider), const Offset(5000, 0));
      await tester.pumpAndSettle();
      visible('taille');
      expect(preview(tester).fontSize, 26);
      expect(c.value.size, 26);
      await stop(tester);
    });

    testWidgets('pastille accent : activable par l\'accessibilité', (
      tester,
    ) async {
      final c = await open(tester);
      final handle = tester.ensureSemantics();
      tester.semantics.tap(find.semantics.byLabel('Bleu'));
      await tester.pumpAndSettle();
      expect(c.value.accent, 'bleu');
      handle.dispose();
      await stop(tester);
    });

    testWidgets('Rétablir inactif quand tout est par défaut', (tester) async {
      final c = await open(tester);
      final b = find.widgetWithText(OutlinedButton, 'Rétablir');
      await reveal(tester, b);
      expect(tester.widget<OutlinedButton>(b).onPressed, isNull);
      await c.set(c.value.copyWith(mode: ThemeMode.dark));
      await tester.pumpAndSettle();
      await reveal(tester, b);
      expect(tester.widget<OutlinedButton>(b).onPressed, isNotNull);
      await stop(tester);
    });

    testWidgets('aperçu pleine largeur sur grand écran', (tester) async {
      for (final size in [14.0, 26.0]) {
        tester.view.physicalSize = const Size(1200, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await open(tester, initial: Appearance(size: size), phone: false);
        expect(
          tester
              .getSize(
                find.ancestor(
                  of: find.byKey(const Key('apercu')),
                  matching: find.byType(Card),
                ),
              )
              .width,
          tester.getSize(find.byType(ListView)).width - 32, // marges
          reason: '$size',
        );
        await stop(tester);
      }
    });

    testWidgets('aperçu : trait à la couleur de l\'accent', (tester) async {
      await open(tester);
      Color bar() => tester
          .widget<Container>(find.byKey(const Key('apercu-accent')))
          .color!;
      expect(bar(), accentFor('vert-bleu').light);
      await tap(tester, find.bySemanticsLabel('Bleu'));
      expect(bar(), accentFor('bleu').light);
      await stop(tester);
    });

    testWidgets('l\'aperçu a des accents et des chiffres', (tester) async {
      await open(tester);
      expect(
        tester.widget<Text>(find.byKey(const Key('apercu'))).data,
        contains('Été à Noël, 12 345'),
      );
      await stop(tester);
    });

    for (final scale in [1.0, 2.0]) {
      testWidgets('360 px, échelle $scale : pas de débordement', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearAllTestValues);
        for (final f in fonts) {
          final c = await open(
            tester,
            initial: Appearance(font: f.id, size: 26),
            phone: false,
          );
          expect(tester.takeException(), isNull, reason: f.id);
          await tester.drag(find.byType(ListView), const Offset(0, -3000));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: f.id);
          expect(c.value.font, f.id);
          await stop(tester);
        }
      });
    }
  });

  group('Rappel du soir', () {
    // 17 décembre 2026, 12 h (horloge de FakeDevice).
    final today21 = DateTime(2026, 12, 17, 21);
    final tomorrow21 = DateTime(2026, 12, 18, 21);

    Future<Finder> reveal(WidgetTester tester, Finder f) async {
      await tester.scrollUntilVisible(
        f,
        300,
        scrollable: find.descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      return f;
    }

    Future<void> openSettings(WidgetTester tester) async {
      await start(tester, folder: root.path);
      await tap(tester, find.byTooltip('Réglages'));
      await reveal(tester, find.text('Rappel du soir'));
    }

    Finder toggle() => find.widgetWithText(SwitchListTile, 'Rappel du soir');

    testWidgets('la synchro programme aujourd\'hui sans entrée du jour', (
      tester,
    ) async {
      device.reminder = const ReminderSettings(enabled: true);
      write('2026/12/a.md', entry);
      await start(tester, folder: root.path);
      expect(device.scheduled, isNotEmpty);
      expect(device.scheduled.last, today21);
      await stop(tester);
    });

    testWidgets('une entrée du jour reporte à demain', (tester) async {
      device.reminder = const ReminderSettings(enabled: true);
      write('2026/12/b.md', '---\ndate: 2026-12-17T08:00:00+01:00\n---\nTôt\n');
      await start(tester, folder: root.path);
      expect(device.scheduled, isNotEmpty);
      expect(device.scheduled.every((d) => d == tomorrow21), isTrue);
      await stop(tester);
    });

    testWidgets('enregistrer une entrée aujourd\'hui reprogramme demain', (
      tester,
    ) async {
      // L'éditeur date l'entrée à l'heure réelle : l'horloge suit le jour réel.
      final n = DateTime.now();
      device.clock = DateTime(n.year, n.month, n.day);
      device.reminder = const ReminderSettings(enabled: true);
      await start(tester, folder: root.path);
      expect(device.scheduled.last, DateTime(n.year, n.month, n.day, 21));
      await tap(tester, find.byTooltip('Nouvelle entrée'));
      await tester.enterText(bodyField, 'Bonjour');
      await tap(tester, find.byTooltip('Enregistrer'));
      expect(device.scheduled.last, DateTime(n.year, n.month, n.day + 1, 21));
      await stop(tester);
    });

    testWidgets('désactivé : la synchro annule', (tester) async {
      await start(tester, folder: root.path);
      expect(device.scheduled, isEmpty);
      expect(device.cancels, greaterThan(0));
      await stop(tester);
    });

    testWidgets('l\'heure par défaut est 21:00, interrupteur éteint', (
      tester,
    ) async {
      await openSettings(tester);
      expect(find.text('21:00'), findsOneWidget);
      expect(tester.widget<SwitchListTile>(toggle()).value, isFalse);
      await stop(tester);
    });

    testWidgets('activer demande la permission puis programme', (tester) async {
      await openSettings(tester);
      device.scheduled.clear();
      await tap(tester, toggle());
      expect(device.permissionAsks, 1);
      expect(device.reminder, const ReminderSettings(enabled: true));
      expect(tester.widget<SwitchListTile>(toggle()).value, isTrue);
      expect(device.scheduled.last, today21);
      await stop(tester);
    });

    testWidgets('permission refusée : interrupteur éteint et message', (
      tester,
    ) async {
      device.permission = ReminderPermission.denied;
      await openSettings(tester);
      await tap(tester, toggle());
      expect(tester.widget<SwitchListTile>(toggle()).value, isFalse);
      expect(device.reminder.enabled, isFalse);
      expect(find.textContaining('réglages d\'Android'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('alarmes exactes refusées : activé, heure approximative', (
      tester,
    ) async {
      device.permission = ReminderPermission.grantedInexact;
      await openSettings(tester);
      await tap(tester, toggle());
      expect(tester.widget<SwitchListTile>(toggle()).value, isTrue);
      expect(find.textContaining('quelques minutes'), findsOneWidget);
      expect(device.scheduled.last, today21);
      await stop(tester);
    });

    testWidgets('notifications révoquées : la note le dit', (tester) async {
      device.reminder = const ReminderSettings(enabled: true);
      device.notifications = false;
      await openSettings(tester);
      expect(tester.widget<SwitchListTile>(toggle()).value, isTrue);
      expect(
        find.text(
          'Notifications refusées : autorisez-les dans les réglages d\'Android',
        ),
        findsOneWidget,
      );
      await stop(tester);
    });

    testWidgets('alarmes exactes coupées : la note revient à la réouverture', (
      tester,
    ) async {
      device.reminder = const ReminderSettings(enabled: true);
      device.exact = false;
      await openSettings(tester);
      expect(find.textContaining('quelques minutes'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('tout autorisé : aucune note', (tester) async {
      device.reminder = const ReminderSettings(enabled: true);
      await openSettings(tester);
      expect(find.textContaining('quelques minutes'), findsNothing);
      expect(find.textContaining('Notifications refusées'), findsNothing);
      await stop(tester);
    });

    testWidgets('changer l\'heure reprogramme', (tester) async {
      device.reminder = const ReminderSettings(enabled: true);
      await openSettings(tester);
      device.scheduled.clear();
      await tap(tester, find.text('Heure du rappel'));
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), '18');
      await tester.enterText(fields.at(1), '30');
      await tap(tester, find.text('OK'));
      expect(device.reminder.minutes, 18 * 60 + 30);
      expect(find.text('18:30'), findsOneWidget);
      expect(device.scheduled.last, DateTime(2026, 12, 17, 18, 30));
      await stop(tester);
    });

    testWidgets('désactiver annule', (tester) async {
      device.reminder = const ReminderSettings(enabled: true);
      await openSettings(tester);
      final before = device.cancels;
      await tap(tester, toggle());
      expect(device.reminder.enabled, isFalse);
      expect(device.cancels, greaterThan(before));
      await stop(tester);
    });

    testWidgets('hors téléphone : inactive avec la mention', (tester) async {
      device.remindable = false;
      await openSettings(tester);
      expect(find.text('Disponible sur le téléphone'), findsOneWidget);
      await tap(tester, toggle());
      expect(device.permissionAsks, 0);
      expect(tester.widget<SwitchListTile>(toggle()).value, isFalse);
      await stop(tester);
    });

    for (final scale in [1.0, 2.0]) {
      testWidgets('360 px, échelle $scale : pas de débordement', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearAllTestValues);
        device.permission = ReminderPermission.grantedInexact;
        await openSettings(tester);
        await tap(tester, toggle());
        await reveal(tester, find.text('Heure du rappel'));
        expect(tester.takeException(), isNull);
        await stop(tester);
      });
    }
  });
}
