import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_diary/journal_index.dart';
import 'package:my_diary/journal_store.dart';

/// Retient la première lecture jusqu'à [gate].
class SlowStore extends JournalStore {
  SlowStore(super.root);

  final reading = Completer<void>();
  final gate = Completer<void>();

  @override
  Future<String> read(String path) async {
    reading.complete();
    await gate.future;
    return 'ancien';
  }
}

void main() {
  // Le test de reconstruction ouvre volontairement deux bases en mémoire.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late Directory tmp;
  late Directory root;
  late JournalStore store;
  late JournalIndex index;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('journal');
    root = Directory('${tmp.path}/journal')..createSync();
    store = JournalStore(root);
    index = JournalIndex(NativeDatabase.memory());
  });
  tearDown(() async {
    await index.close();
    tmp.deleteSync(recursive: true);
  });

  File write(String path, String content) => File('${root.path}/$path')
    ..createSync(recursive: true)
    ..writeAsStringSync(content);
  String dated(String date, String body) => '---\ndate: $date\n---\n$body';
  Future<List<IndexedEntry>> rows() => index.watchEntries().first;
  Future<List<String>> paths() async => [for (final r in await rows()) r.path];

  test('ajout, modification, suppression hors appli', () async {
    await index.sync(store);
    expect(await rows(), isEmpty);

    final a = write(
      'a.md',
      '---\ndate: 2026-12-16T21:30:45+01:00\nhumeur: 4\n'
          'etiquettes: ["travail"]\npersonnes: ["Zoé"]\n---\nbonjour',
    );
    await index.sync(store);
    final row = (await rows()).single;
    expect(
      (row.path, row.date, row.mood, row.excerpt),
      ('a.md', '2026-12-16T21:30:45+01:00', 4, 'bonjour'),
    );
    expect(row.tags, ['travail']);
    expect(row.people, ['Zoé']);

    a.writeAsStringSync(dated('2026-12-16T21:30:45+01:00', 'bonsoir à tous'));
    await index.sync(store);
    expect((await rows()).single.excerpt, 'bonsoir à tous');

    a.deleteSync();
    await index.sync(store);
    expect(await rows(), isEmpty);
  });

  test('fichier inchangé (mtime et taille) : pas relu', () async {
    final a = write('a.md', 'un');
    final mtime = a.lastModifiedSync();
    await index.sync(store);
    a
      ..writeAsStringSync('nu')
      ..setLastModifiedSync(mtime);
    await index.sync(store);
    expect((await rows()).single.excerpt, 'un');
  });

  test('base neuve reconstruite à l\'identique', () async {
    write('2026/12/a.md', dated('2026-12-16T10:00:00+01:00', 'un'));
    write('b.md', 'deux');
    await index.sync(store);
    final other = JournalIndex(NativeDatabase.memory());
    addTearDown(other.close);
    await other.sync(store);
    expect('${await other.watchEntries().first}', '${await rows()}');
    expect(await rows(), hasLength(2));
  });

  test('dossier absent : lignes conservées', () async {
    write('a.md', 'un');
    await index.sync(store);
    root.deleteSync(recursive: true);
    await expectLater(index.sync(store), throwsA(isA<FileSystemException>()));
    expect(await paths(), ['a.md']);
  });

  test('listage interrompu : lignes conservées', () async {
    write('a.md', 'un');
    write('sous/b.md', 'deux');
    await index.sync(store);
    File('${root.path}/a.md').deleteSync();
    Process.runSync('chmod', ['000', '${root.path}/sous']);
    addTearDown(() => Process.runSync('chmod', ['755', '${root.path}/sous']));
    await expectLater(index.sync(store), throwsA(isA<FileSystemException>()));
    expect(await paths(), unorderedEquals(['a.md', 'sous/b.md']));
  }, skip: Platform.isWindows); // Pas de chmod sous Windows.

  test('.md sans date : date tirée du nom, sinon de mtime', () async {
    write('2026-03-04-050607.md', 'nom complet');
    write('2025-01-02.md', 'jour seul');
    final other = write('2026-13-45.md', 'nom impossible')
      ..setLastModifiedSync(DateTime(2024, 5, 6, 7, 8, 9));
    await index.sync(store);
    expect(
      {for (final r in await rows()) r.path: r.date},
      {
        '2026-03-04-050607.md': '2026-03-04T05:06:07.000',
        '2025-01-02.md': '2025-01-02T00:00:00.000',
        '2026-13-45.md': other.lastModifiedSync().toIso8601String(),
      },
    );
  });

  test('date décroissante malgré des décalages différents', () async {
    write('a.md', dated('2026-12-16T12:00:00+09:00', '03h UTC'));
    write('b.md', dated('2026-12-16T08:00:00Z', '08h UTC'));
    write('c.md', dated('2026-12-15T23:00:00-05:00', '04h UTC'));
    await index.sync(store);
    expect(await paths(), ['b.md', 'c.md', 'a.md']);
  });

  test('extrait : 200 caractères du texte, entrée brute comprise', () async {
    write('a.md', dated('2026-12-16T10:00:00Z', '\n${'🙂' * 300}'));
    write('b.md', '---\n: [\n---\ntexte brut');
    await index.sync(store);
    final excerpts = {for (final r in await rows()) r.path: r.excerpt};
    expect(excerpts['a.md'], '🙂' * 200);
    expect(excerpts['b.md'], '---\n: [\n---\ntexte brut');
  });

  test('un fichier non UTF-8 n\'arrête pas la synchro', () async {
    final bad = write('a.md', '')..writeAsBytesSync([0xff, 0xfe, 0x00]);
    write('b.md', 'lisible');
    await index.sync(store);
    final excerpts = {for (final r in await rows()) r.path: r.excerpt};
    expect(excerpts, {'a.md': unreadableExcerpt, 'b.md': 'lisible'});

    // Relu à la synchro suivante, même à mtime et taille égaux.
    final mtime = bad.lastModifiedSync();
    bad
      ..writeAsStringSync('ok!')
      ..setLastModifiedSync(mtime);
    await index.sync(store);
    expect((await rows()).map((r) => r.excerpt), contains('ok!'));
  });

  test(
    'humeur retirée ou fichier illisible : plus d\'humeur en base',
    () async {
      final a = write('a.md', '---\nhumeur: 4\n---\nun');
      final b = write('b.md', '---\nhumeur: 2\n---\ndeux');
      await index.sync(store);
      a.writeAsStringSync('---\n---\nun');
      b.writeAsBytesSync([0xff, 0xfe, 0x00]);
      await index.sync(store);
      expect((await rows()).map((r) => r.mood), [null, null]);
    },
  );

  test('les suivis : lus, absents, illisibles, retirés', () async {
    final a = write(
      'a.md',
      '---\nsuivis:\n  Sport: 45\n  Repas: riz\n---\nun',
    );
    write('b.md', 'deux');
    write('c.md', '').writeAsBytesSync([0xff, 0xfe, 0x00]);
    await index.sync(store);
    Future<Map<String, Map<String, Object>>> byPath() async => {
      for (final r in await rows()) r.path: r.trackers,
    };
    expect(await byPath(), {
      'a.md': {'Sport': 45, 'Repas': 'riz'},
      'b.md': <String, Object>{},
      'c.md': <String, Object>{},
    });

    a.writeAsStringSync('---\n---\nun');
    await index.sync(store);
    expect((await byPath())['a.md'], isEmpty);
  });

  test('deux synchros à la fois : pas de ligne ressuscitée', () async {
    final a = write('a.md', 'un');
    final slow = SlowStore(root);
    final first = index.sync(slow);
    await slow.reading.future;
    a.deleteSync();
    final second = index.sync(store);
    // Laisse à la seconde le temps de finir si rien ne la retient.
    await Future<void>.delayed(const Duration(milliseconds: 100));
    slow.gate.complete();
    await Future.wait([first, second]);
    expect(await rows(), isEmpty);
  });

  test('une synchro en échec ne bloque pas la suivante', () async {
    write('a.md', 'un');
    final missing = JournalStore(Directory('${tmp.path}/absent'));
    final failed = expectLater(
      index.sync(missing),
      throwsA(isA<FileSystemException>()),
    );
    final next = index.sync(store);
    await failed;
    await next;
    expect(await paths(), ['a.md']);
  });
}
