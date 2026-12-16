import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:my_diary/journal_index.dart';
import 'package:my_diary/journal_store.dart';
import 'package:my_diary/main.dart';
import 'package:my_diary/screens/list_screen.dart';
import 'package:my_diary/screens/read_screen.dart';
import 'package:my_diary/screens/setup_screen.dart';
import 'package:path/path.dart' as p;

class FakeDevice extends Device {
  bool access = true;
  String? picked;
  String? saved;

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

  Future<void> start(WidgetTester tester, {String? folder}) async {
    // Créé ici : hors de la zone du test, sa file d'attente n'avance pas.
    index = JournalIndex(NativeDatabase.memory());
    await tester.pumpWidget(
      MyDiaryApp(
        device: device,
        index: index,
        folder: folder,
        openStore: SyncStore.new,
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
    expect(find.byTooltip('Retour'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(ReadScreen), findsNothing);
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
    expect(
      (providers.single as FileImage).file.path,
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
}
