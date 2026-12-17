import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_diary/entry.dart';
import 'package:my_diary/journal_store.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tmp;
  late Directory root;
  late JournalStore store;
  final now = DateTime(2026, 12, 16, 21, 30, 45);
  const first = '2026/12/2026-12-16-213045.md';

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('journal');
    root = Directory('${tmp.path}/journal')..createSync();
    store = JournalStore(root);
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  Entry entry(String body) => Entry(date: '', body: body);
  File file(String path) => File('${root.path}/$path');
  File source(String path, String content) => File('${tmp.path}/$path')
    ..createSync(recursive: true)
    ..writeAsStringSync(content);
  List<String> everything() =>
      root.listSync(recursive: true).map((f) => f.path).toList()..sort();

  test('deux entrées à la même seconde', () async {
    final a = await store.save(entry: entry('un'), now: now);
    final b = await store.save(entry: entry('deux'), now: now);
    expect(a, (path: first, conflict: false));
    expect(b.path, '2026/12/2026-12-16-213045-2.md');
    expect(await store.read(a.path), '---\n---\nun');
    expect(await store.read(b.path), '---\n---\ndeux');
    expect(everything().where((f) => f.endsWith('.tmp')), isEmpty);
  });

  test('chemin renvoyé en /, comme listEntries', () async {
    final r = await store.save(entry: entry('un'), now: now);
    expect(r.path, isNot(contains(r'\')));
    expect(store.listEntries(), [r.path]);
  });

  test('entrée ouverte ailleurs sans partage de suppression : erreur, texte intact', () async {
    final a = await store.save(entry: entry('un'), now: now);
    final original = await store.read(a.path);
    // Ouvert par Dart, le fichier refuse d'être remplacé sous Windows.
    final handle = file(a.path).openSync();
    try {
      await expectLater(
        store.save(
          entry: entry('deux'),
          now: now,
          path: a.path,
          original: original,
        ),
        throwsA(isA<FileSystemException>()),
      );
    } finally {
      handle.closeSync();
    }
    expect(await store.read(a.path), original);
    expect(everything().where((f) => f.endsWith('.tmp')), isEmpty);
  }, skip: !Platform.isWindows);

  test('modification sans conflit : même fichier réécrit', () async {
    final a = await store.save(entry: entry('un'), now: now);
    final original = await store.read(a.path);
    final b = await store.save(
      entry: entry('deux'),
      now: now,
      path: a.path,
      original: original,
    );
    expect(b, (path: first, conflict: false));
    expect(await store.read(a.path), '---\n---\ndeux');
  });

  test('modification concurrente', () async {
    final a = await store.save(entry: entry('un'), now: now);
    final original = await store.read(a.path);
    file(a.path).writeAsStringSync('ailleurs');
    final b = await store.save(
      entry: entry('deux'),
      now: now,
      path: a.path,
      original: original,
    );
    expect(b.conflict, isTrue);
    expect(b.path, isNot(a.path));
    expect(await store.read(a.path), 'ailleurs');
    expect(await store.read(b.path), '---\n---\ndeux');
  });

  test('fichier disparu ou illisible : nouvelle entrée', () async {
    final gone = await store.save(
      entry: entry('x'),
      now: now,
      path: 'ancien.md',
      original: 'o',
    );
    expect(gone.conflict, isTrue);
    expect(file('ancien.md').existsSync(), isFalse);
    file('latin1.md').writeAsBytesSync([0xe9]);
    final bad = await store.save(
      entry: entry('y'),
      now: now,
      path: 'latin1.md',
      original: 'o',
    );
    expect(bad.conflict, isTrue);
    expect(file('latin1.md').readAsBytesSync(), [0xe9]);
  });

  test('entrée raw jamais réécrite', () async {
    const src = '---\ncassé';
    file('r.md').writeAsStringSync(src);
    for (final e in [parseEntry(src), entry('remplacé')]) {
      await expectLater(
        store.save(entry: e, now: now, path: 'r.md', original: src),
        throwsStateError,
      );
    }
    expect(file('r.md').readAsStringSync(), src);
    expect(everything(), hasLength(1));
  });

  test('path sans original', () async {
    await expectLater(
      store.save(entry: entry('x'), now: now, path: first),
      throwsArgumentError,
    );
    expect(everything(), isEmpty);
  });

  test('dossier du journal absent : jamais créé', () async {
    root.deleteSync();
    await expectLater(
      store.save(entry: entry('x'), now: now),
      throwsA(isA<FileSystemException>()),
    );
    expect(store.listEntries, throwsA(isA<FileSystemException>()));
    expect(root.existsSync(), isFalse);
  });

  test('pièce jointe', () async {
    final a = source('a/photo.jpg', 'A');
    final b = source('b/photo.jpg', 'B');
    final doc = source('note [1] (v).pdf', 'C');
    final e = entry('Texte');
    final r = await store.save(entry: e, now: now, attachments: [a, b, doc]);
    expect(a.readAsStringSync(), 'A');
    expect(e.body, 'Texte');
    expect(
      store.attachmentsOf(r.path).map((f) => f.readAsStringSync()),
      unorderedEquals(['A', 'B', 'C']),
    );
    const dir = '2026-12-16-213045';
    expect(
      await store.read(r.path),
      '---\n---\nTexte\n\n'
      '![photo.jpg]($dir/photo.jpg)\n'
      '![photo-2.jpg]($dir/photo-2.jpg)\n'
      '[note \\[1\\] (v).pdf]($dir/note%20%5B1%5D%20%28v%29.pdf)\n',
    );
    // Ajout à une entrée existante : l'homonyme n'est pas écrasé.
    await store.save(
      entry: parseEntry(await store.read(r.path)),
      now: now,
      path: r.path,
      original: await store.read(r.path),
      attachments: [b],
    );
    expect(store.attachmentsOf(r.path), hasLength(4));
    expect(file('2026/12/$dir/photo.jpg').readAsStringSync(), 'A');
  });

  test('conflit : la copie reste à côté de l\'entrée, liens valides', () async {
    final a = await store.save(
      entry: entry('un'),
      now: DateTime(2026, 10, 1, 8),
      attachments: [source('photo.jpg', 'A')],
    );
    final original = await store.read(a.path);
    file(a.path).writeAsStringSync('ailleurs');
    final b = await store.save(
      entry: parseEntry(original),
      now: now,
      path: a.path,
      original: original,
    );
    expect(b, (path: '2026/10/2026-12-16-213045.md', conflict: true));
    final url = RegExp(r'\]\((.*)\)').firstMatch(await store.read(b.path))![1]!;
    expect(file('2026/10/${Uri.decodeComponent(url)}').existsSync(), isTrue);
  });

  test('dossier du lien encodé', () async {
    file('x (1).md').writeAsStringSync('t');
    await store.save(
      entry: entry('t'),
      now: now,
      path: 'x (1).md',
      original: 't',
      attachments: [source('a.jpg', 'A')],
    );
    expect(await store.read('x (1).md'), contains('(x%20%281%29/a.jpg)'));
  });

  test('lien symbolique à la place du fichier temporaire', () async {
    final outside = source('dehors.txt', 'intact');
    Directory('${root.path}/2026/12').createSync(recursive: true);
    final planted = Link('${root.path}/2026/12/.2026-12-16-213045.md.tmp')
      ..createSync(outside.path);
    final r = await store.save(entry: entry('un'), now: now);
    expect(outside.readAsStringSync(), 'intact');
    expect(FileSystemEntity.isLinkSync(file(r.path).path), isFalse);
    expect(p.normalize(planted.targetSync()), p.normalize(outside.path));
  });

  test('heic et heif sont des images', () async {
    final r = await store.save(
      entry: entry(''),
      now: now,
      attachments: [source('a.HEIC', 'A'), source('b.heif', 'B')],
    );
    final text = await store.read(r.path);
    expect(text, contains('![a.HEIC]'));
    expect(text, contains('![b.heif]'));
  });

  // Windows ne supprime pas un dossier dont un fichier est ouvert : selon
  // l'avancement de la copie, la suppression faite par le test échoue.
  test('dossier disparu pendant l\'écriture : erreur d\'origine', () async {
    final saving = store.save(
      entry: entry('x'),
      now: now,
      attachments: [source('a.jpg', 'A')],
    );
    root.deleteSync(recursive: true);
    await expectLater(
      saving,
      throwsA(
        isA<FileSystemException>().having(
          (e) => e.path,
          'path',
          isNot(endsWith('213045.md')),
        ),
      ),
    );
    expect(root.existsSync(), isFalse);
  }, skip: Platform.isWindows);

  test('pièce jointe disparue', () async {
    final a = await store.save(entry: entry('un'), now: now);
    final original = await store.read(a.path);
    final before = everything();
    final files = [source('ok.txt', 'ok'), File('${tmp.path}/parti.jpg')];
    for (final path in [null, a.path]) {
      await expectLater(
        store.save(
          entry: entry('deux'),
          now: now,
          path: path,
          original: path == null ? null : original,
          attachments: files,
        ),
        throwsA(isA<FileSystemException>()),
      );
    }
    expect(everything(), before);
    expect(await store.read(a.path), original);
  });

  test('suppression', () async {
    const trash = '.corbeille/2026/12';
    final att = source('photo.jpg', 'A');
    await store.save(entry: entry('un'), now: now, attachments: [att]);
    await store.delete(first);
    await store.save(entry: entry('deux'), now: now, attachments: [att]);
    await store.delete(first);
    expect(store.listEntries(), isEmpty);
    expect(file(first).existsSync(), isFalse);
    expect(store.attachmentsOf(first), isEmpty);
    for (final (stem, body) in [
      ('2026-12-16-213045', 'un'),
      ('2026-12-16-213045-2', 'deux'),
    ]) {
      expect(file('$trash/$stem.md').readAsStringSync(), contains(body));
      expect(file('$trash/$stem/photo.jpg').readAsStringSync(), 'A');
    }
    await expectLater(store.delete(first), throwsA(isA<FileSystemException>()));
  });

  test('suppression : une copie ordinaire garde ses photos', () async {
    final att = [source('photo (1).jpg', 'A')];
    final a = await store.save(entry: entry('un'), now: now, attachments: att);
    final original = await store.read(a.path);
    file(a.path).writeAsStringSync('ailleurs');
    final b = await store.save(
      entry: parseEntry(original),
      now: now,
      path: a.path,
      original: original,
    );
    expect(b.conflict, isTrue);
    await store.delete(a.path);
    const folder = '2026/12/2026-12-16-213045';
    expect(file('$folder/photo (1).jpg').readAsStringSync(), 'A');
    expect(file('.corbeille/$folder/photo (1).jpg').readAsStringSync(), 'A');
  });

  test('liste : pas les dossiers de pièces jointes', () async {
    final a = await store.save(
      entry: entry('un'),
      now: now,
      attachments: [source('notes.md', 'jointe')],
    );
    // Un résumé nommé comme l'année ou le mois ne cache pas leurs entrées.
    file('2026.md').writeAsStringSync('année');
    file('2026/12.md').writeAsStringSync('mois');
    expect(store.listEntries(), ['2026.md', '2026/12.md', a.path]);
  });

  test('.nomedia avec les pièces jointes seulement, jamais écrasé', () async {
    await store.save(entry: entry('un'), now: now);
    expect(file('.nomedia').existsSync(), isFalse);
    final att = [source('a.jpg', 'A')];
    await store.save(entry: entry('deux'), now: now, attachments: att);
    expect(file('.nomedia').readAsStringSync(), '');
    file('.nomedia').writeAsStringSync('à moi');
    await store.save(entry: entry('trois'), now: now, attachments: att);
    expect(file('.nomedia').readAsStringSync(), 'à moi');
  });

  test('.nomedia impossible à créer : enregistrement quand même', () async {
    Directory('${root.path}/.nomedia').createSync();
    final r = await store.save(
      entry: entry('un'),
      now: now,
      attachments: [source('a.jpg', 'A')],
    );
    expect(store.attachmentsOf(r.path), hasLength(1));
  });

  for (final path in ['2026.md', '2026/12.md']) {
    test('$path ne possède pas le dossier de même nom', () async {
      final month = await store.save(entry: entry('mois'), now: now);
      file(path).writeAsStringSync('résumé');
      expect(store.attachmentsOf(path), isEmpty);
      await store.delete(path);
      expect(store.listEntries(), [month.path]);
      expect(file(month.path).existsSync(), isTrue);
    });

    test('$path : pièces jointes dans un dossier à part', () async {
      final month = await store.save(entry: entry('mois'), now: now);
      file(path).writeAsStringSync('résumé');
      await store.save(
        entry: entry('résumé'),
        now: now,
        path: path,
        original: 'résumé',
        attachments: [source('notes.md', 'jointe')],
      );
      final stem = path.substring(0, path.length - 3);
      expect(
        p.normalize(store.attachmentsOf(path).single.path),
        p.normalize(p.join(root.path, '$stem-pj', 'notes.md')),
      );
      expect(await store.read(path), contains('-pj/notes.md)'));
      expect(store.listEntries(), unorderedEquals([path, month.path]));
      await store.delete(path);
      expect(store.listEntries(), [month.path]);
      expect(Directory('${root.path}/$stem-pj').existsSync(), isFalse);
      expect(Directory('${root.path}/.corbeille').listSync(), isNotEmpty);
    });
  }

  test('liste', () {
    for (final path in [
      first,
      '2026/12/x.sync-conflict-1.md',
      '.corbeille/2026/12/a.md',
      '.stfolder/b.md',
      '2026/12/.c.md',
      '2026/12/.d.md.tmp',
      '2026/12/photo.jpg',
    ]) {
      file(path).createSync(recursive: true);
    }
    expect(store.listEntries(), [first, '2026/12/x.sync-conflict-1.md']);
  });

  test('favori conservé à l\'enregistrement', () async {
    final saved = await store.save(
      entry: Entry(date: '', body: 'x', favorite: true),
      now: DateTime(2026, 12, 17),
    );
    expect(parseEntry(await store.read(saved.path)).favorite, isTrue);
  });

  test('suivis conservés à l\'enregistrement', () async {
    final saved = await store.save(
      entry: Entry(date: '', body: 'x', trackers: {'Sport': 45}),
      now: DateTime(2026, 12, 17),
    );
    expect(parseEntry(await store.read(saved.path)).trackers, {'Sport': 45});
  });
}
