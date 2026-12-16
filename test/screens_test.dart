import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:my_diary/drafts.dart';
import 'package:my_diary/entry.dart';
import 'package:my_diary/journal_index.dart';
import 'package:my_diary/journal_store.dart';
import 'package:my_diary/main.dart';
import 'package:my_diary/screens/edit_screen.dart';
import 'package:my_diary/screens/list_screen.dart';
import 'package:my_diary/screens/read_screen.dart';
import 'package:my_diary/screens/setup_screen.dart';
import 'package:path/path.dart' as p;

class FakeDevice extends Device {
  bool access = true;
  String? picked;
  String? saved;
  List<String> files = [];

  @override
  Future<List<String>> pickFiles() async => files;
  @override
  Future<bool> hasAccess() async => access;
  @override
  Future<bool> requestAccess() async => access;
  @override
  Future<String?> pickFolder() async => picked;
  @override
  Future<void> saveFolder(String path) async => saved = path;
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
      endsWith('2026/12/a/ok é.png'),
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
    await settle(tester);
    expect(draftFile().readAsStringSync(), contains('"un"'));

    await tester.enterText(bodyField, 'deux');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    // Sans avancer l'horloge d'une seconde.
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump();
    }
    expect(draftFile().readAsStringSync(), contains('"deux"'));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await stop(tester);
  });

  testWidgets('Ctrl+S enregistre, une seule fois', (tester) async {
    await start(tester, folder: root.path);
    await tap(tester, find.byTooltip('Nouvelle entrée'));
    await tester.enterText(bodyField, 'Au clavier');
    await ctrlS(tester);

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
    await tap(tester, find.byTooltip('Enregistrer'));
    expect(find.textContaining('Pièce jointe introuvable'), findsOneWidget);
    expect(draftFile().readAsStringSync(), contains('Précieux'));
    // Le message masque le bas de l'écran pendant quelques secondes.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tap(tester, find.byTooltip('Retirer disparu.jpg'));

    root.renameSync(p.join(tmp.path, 'ailleurs'));
    await tap(tester, find.byTooltip('Enregistrer'));
    expect(find.textContaining('Enregistrement impossible'), findsOneWidget);
    expect(find.byType(EditScreen), findsOneWidget);
    expect(draftFile().readAsStringSync(), contains('Précieux'));

    Directory(p.join(tmp.path, 'ailleurs')).renameSync(root.path);
    await tap(tester, find.byTooltip('Enregistrer'));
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
}
