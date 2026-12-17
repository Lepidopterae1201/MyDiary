import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart' hide matches;
import 'package:my_diary/journal_index.dart';
import 'package:my_diary/journal_store.dart';
import 'package:my_diary/search.dart';

void main() {
  late Directory root;
  late JournalIndex index;

  setUp(() => root = Directory.systemTemp.createTempSync('search'));
  tearDown(() async {
    await index.close();
    root.deleteSync(recursive: true);
  });

  File write(String path, String content) =>
      File('${root.path}/$path')..writeAsStringSync(content);

  Future<List<String>> found(Query q) async {
    await index.sync(JournalStore(root));
    return [
      for (final row in await index.watchEntries().first)
        if (matches(row, q)) row.path,
    ]..sort();
  }

  void memory() => index = JournalIndex(NativeDatabase.memory());

  test('normalize : minuscules, sans accents', () {
    memory();
    expect(normalize('Été, Œuvre'), 'ete, oeuvre');
    expect(normalize('ÀÇÎÏÔÙÛÜŸÑ Æ Łódź'), 'aciiouuuyn ae lodz');
    // Accents décomposés (NFD).
    expect(normalize('été'), 'ete');
  });

  test('apostrophes typographiques et droite confondues', () async {
    memory();
    write('a.md', 'l’été');
    write('b.md', "l'hiver");
    expect(normalize('’‘ʼ'), "'''");
    expect(await found(Query(text: "l'ete")), ['a.md']);
    expect(await found(Query(text: 'l’hiver')), ['b.md']);
  });

  test('filtres personne et étiquette sans casse ni accents', () async {
    memory();
    write('a.md', '---\netiquettes: ["Évasion"]\npersonnes: ["Zoé"]\n---\nx');
    expect(await found(Query(person: 'zoe', tag: 'evasion')), ['a.md']);
  });

  test('« colat » trouve « chocolat », sans casse ni accents', () async {
    memory();
    write('a.md', 'Un CHOCOLÂT chaud');
    write('b.md', 'un thé');
    expect(await found(Query(text: 'colat')), ['a.md']);
    expect(await found(Query(text: 'THE')), ['b.md']);
  });

  test('deux mots, tous exigés', () async {
    memory();
    write('a.md', 'pluie à Lyon');
    write('b.md', 'pluie à Paris');
    expect(await found(Query(text: '  lyon   pluie ')), ['a.md']);
    expect(await found(Query(text: 'lyon neige')), isEmpty);
    expect(await found(Query(text: '   ')), ['a.md', 'b.md']);
  });

  test('% et _ et \\ littéraux', () async {
    memory();
    write('a.md', r'100% de_a c\d');
    write('b.md', '1000 dexa cd');
    for (final text in ['0%', 'e_a', r'c\d']) {
      expect(await found(Query(text: text)), ['a.md'], reason: text);
    }
  });

  test('étiquettes et personnes cherchées comme le texte', () async {
    memory();
    write('a.md', '---\netiquettes: ["Évasion"]\npersonnes: ["Zoé"]\n---\nx');
    expect(await found(Query(text: 'evasion zoe')), ['a.md']);
  });

  test('chaque filtre et leur combinaison', () async {
    memory();
    write(
      'a.md',
      '---\nhumeur: 4\netiquettes: ["travail"]\npersonnes: ["Zoé"]\n'
          'favori: true\n---\nun',
    );
    write('b.md', '---\nhumeur: 2\netiquettes: ["travaux"]\n---\ndeux');
    expect(await found(Query()), ['a.md', 'b.md']);
    expect(await found(Query(person: 'Zoé')), ['a.md']);
    expect(await found(Query(tag: 'travail')), ['a.md']);
    expect(await found(Query(mood: 2)), ['b.md']);
    expect(await found(Query(favorites: true)), ['a.md']);
    final all = Query(
      text: 'un',
      person: 'Zoé',
      tag: 'travail',
      mood: 4,
      favorites: true,
    );
    expect(await found(all), ['a.md']);
    expect(await found(Query(tag: 'travail', mood: 2)), isEmpty);
  });

  test('isEmpty', () {
    memory();
    expect(Query().isEmpty, isTrue);
    expect(Query(text: '  ').isEmpty, isTrue);
    for (final q in [
      Query(text: 'a'),
      Query(person: 'a'),
      Query(tag: 'a'),
      Query(mood: 1),
      Query(favorites: true),
    ]) {
      expect(q.isEmpty, isFalse);
    }
  });

  test('mot au-delà du 200e caractère', () async {
    memory();
    write('a.md', '${'mot ' * 100}aiguille');
    expect(await found(Query(text: 'aiguille')), ['a.md']);
  });

  test('migration depuis la version 1 puis sync remplit la base', () async {
    final file = write('a.md', '---\nfavori: true\n---\nbonjour');
    final stat = file.statSync();
    index = JournalIndex(
      NativeDatabase.memory(
        setup: (db) => db
          ..execute(
            'CREATE TABLE indexed_entries (path TEXT NOT NULL, '
            'mtime INTEGER NOT NULL, size INTEGER NOT NULL, '
            'date TEXT NOT NULL, mood INTEGER NULL, tags TEXT NOT NULL, '
            'people TEXT NOT NULL, excerpt TEXT NOT NULL, PRIMARY KEY (path))',
          )
          // Même mtime et taille : seule la reconstruction fait relire.
          ..execute(
            "INSERT INTO indexed_entries VALUES ('a.md', "
            '${stat.modified.millisecondsSinceEpoch}, ${stat.size}, '
            "'2026-12-16', NULL, '[]', '[]', 'bonjour')",
          )
          ..execute('PRAGMA user_version = 1'),
      ),
    );
    expect(await found(Query(text: 'bonjour', favorites: true)), ['a.md']);
  });

  test('migration depuis la version 2 : les suivis sont remplis', () async {
    final file = write('a.md', '---\nsuivis: {"Sport": 30}\n---\nbonjour');
    final stat = file.statSync();
    index = JournalIndex(
      NativeDatabase.memory(
        setup: (db) => db
          ..execute(
            'CREATE TABLE indexed_entries (path TEXT NOT NULL, '
            'mtime INTEGER NOT NULL, size INTEGER NOT NULL, '
            'date TEXT NOT NULL, mood INTEGER NULL, tags TEXT NOT NULL, '
            'people TEXT NOT NULL, excerpt TEXT NOT NULL, '
            "search TEXT NOT NULL DEFAULT '', "
            'favorite INTEGER NOT NULL DEFAULT 0, PRIMARY KEY (path))',
          )
          ..execute(
            "INSERT INTO indexed_entries VALUES ('a.md', "
            '${stat.modified.millisecondsSinceEpoch}, ${stat.size}, '
            "'2026-12-16', NULL, '[]', '[]', 'bonjour', 'bonjour', 0)",
          )
          ..execute('PRAGMA user_version = 2'),
      ),
    );
    await index.sync(JournalStore(root));
    final rows = await index.watchEntries().first;
    expect(rows.single.trackers, {'Sport': 30});
  });
}
