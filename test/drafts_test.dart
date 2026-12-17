import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_diary/drafts.dart';
import 'package:my_diary/entry.dart';

void main() {
  late Directory dir;
  late File file;
  late Drafts drafts;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('drafts');
    file = File('${dir.path}/brouillon.json');
    drafts = Drafts(file);
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Draft draft(String body) => Draft(Entry(date: '', body: body));
  List<String> names() =>
      dir.listSync().map((f) => f.uri.pathSegments.last).toList()..sort();

  test('aller-retour puis effacement', () async {
    expect(await drafts.read(), isNull);
    await drafts.write(
      Draft(
        Entry(
          date: '2026-12-16T21:04:05+01:00',
          mood: 4,
          tags: ['a', 'b, c'],
          people: ['Zoé'],
          body: '---\n"é" \u{1F600}\r\n',
          extra: {
            'lieu': {
              'n': [1, 1.5, null, true],
            },
          },
          raw: true,
          favorite: true,
          trackers: {'Dépenses': 12.5, 'Repas': 'riz'},
        ),
        path: '2026/12/x.md',
        original: 'avant\n',
        attachments: ['/tmp/a b.jpg'],
        template: '## Demain\n',
      ),
    );

    final d = (await Drafts(file).read())!;
    expect(d.entry.date, '2026-12-16T21:04:05+01:00');
    expect(d.entry.mood, 4);
    expect(d.entry.tags, ['a', 'b, c']);
    expect(d.entry.people, ['Zoé']);
    expect(d.entry.body, '---\n"é" \u{1F600}\r\n');
    expect(d.entry.extra, {
      'lieu': {
        'n': [1, 1.5, null, true],
      },
    });
    expect(d.entry.raw, isTrue);
    expect(d.entry.favorite, isTrue);
    expect(d.path, '2026/12/x.md');
    expect(d.original, 'avant\n');
    expect(d.attachments, ['/tmp/a b.jpg']);
    expect(d.entry.trackers, {'Dépenses': 12.5, 'Repas': 'riz'});
    expect(d.template, '## Demain\n');

    await drafts.clear();
    expect(await drafts.read(), isNull);
    expect(names(), isEmpty);
    await drafts.clear();
  });

  test('ancien brouillon, sans favori, suivis ni modèle : repris', () async {
    file.writeAsStringSync(
      '{"date":"","mood":null,"tags":[],"people":[],"body":"x",'
      '"extra":{},"raw":false,"path":null,"original":null,"attachments":[]}',
    );
    final d = (await drafts.read())!;
    expect((d.entry.body, d.entry.favorite), ('x', false));
    expect([d.entry.trackers, d.template], [<String, Object>{}, null]);
  });

  test(
    'brouillon illisible → null sans exception, fichier mis de côté',
    () async {
      final bad = <List<int>>[
        '{"body": "tronq'.codeUnits,
        '[]'.codeUnits,
        [0xff, 0xfe],
      ];
      for (final bytes in bad) {
        file.writeAsBytesSync(bytes);
        expect(await drafts.read(), isNull);
        expect(file.existsSync(), isFalse);
      }
      await drafts.write(draft('neuf'));
      await drafts.clear();
      final kept = dir.listSync().cast<File>().map((f) => f.readAsBytesSync());
      expect(kept, unorderedEquals(bad));
    },
  );

  test('écritures concurrentes : la dernière gagne', () async {
    final d = draft('');
    final writes = <Future<void>>[];
    for (var i = 0; i < 20; i++) {
      // Le même objet est modifié entre deux appels, comme dans l'éditeur.
      d.entry.body = '$i' * (i.isEven ? 100000 : 1);
      writes.add(drafts.write(d));
    }
    await Future.wait(writes);
    expect((await drafts.read())!.entry.body, '19');
    expect(names(), ['brouillon.json']);
  });

  test('effacer pendant une écriture ne laisse rien', () async {
    final write = drafts.write(draft('x' * 1000000));
    await Future.wait([write, drafts.clear()]);
    expect(names(), isEmpty);
  });

  test('une écriture en échec ne bloque pas les suivantes', () async {
    Directory(file.path).createSync();
    await expectLater(drafts.write(draft('a')), throwsA(isA<IOException>()));
    Directory(file.path).deleteSync();
    await drafts.write(draft('b'));
    expect((await drafts.read())!.entry.body, 'b');
    expect(names(), ['brouillon.json']);
  });

  test('ancien brouillon : suivis repris depuis extra', () async {
    file.writeAsStringSync(
      '{"date":"","mood":null,"tags":[],"people":[],"body":"x",'
      '"extra":{"suivis":{"Sport":45,"Repas":"riz"},"lieu":"Lyon"},'
      '"raw":false,"path":null,"original":null,"attachments":[]}',
    );
    final d = (await drafts.read())!;
    expect(d.entry.trackers, {'Sport': 45, 'Repas': 'riz'});
    expect(d.entry.extra, {'lieu': 'Lyon'});
  });
}
