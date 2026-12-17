import 'package:flutter_test/flutter_test.dart';
import 'package:my_diary/entry.dart';

void main() {
  test('aller-retour', () {
    const src =
        '---\ndate: 2026-12-16T21:30:45+01:00\nhumeur: 4\netiquettes: ["travail"]\n'
        'personnes: ["Zoé"]\nlieu: "Lyon"\n---\nTexte été\n\n---\nsuite\n';
    final e = parseEntry(src);
    expect(
      [e.mood, e.people, e.extra['lieu'], e.raw],
      [
        4,
        ['Zoé'],
        'Lyon',
        false,
      ],
    );
    expect(e.body, 'Texte été\n\n---\nsuite\n');
    expect(serializeEntry(e), src);
    final again = parseEntry(serializeEntry(e));
    expect((again.date, again.body), (e.date, e.body));
    expect(again.extra, e.extra);
  });
  test('aller-retour favori', () {
    const src = '---\nhumeur: 3\nfavori: true\n---\nx';
    final e = parseEntry(src);
    expect((e.favorite, e.raw), (true, false));
    expect(e.extra, isEmpty);
    expect(serializeEntry(e), src);
    e.favorite = false;
    expect(serializeEntry(e), '---\nhumeur: 3\n---\nx');
    expect(parseEntry('---\nfavori: false\n---\n').favorite, false);
    expect(parseEntry('sans en-tête').favorite, false);
  });
  test('favori: oui → raw', () {
    for (final value in ['oui', '1', '"true"']) {
      final src = '---\nfavori: $value\n---\nx';
      final e = parseEntry(src);
      expect((e.raw, e.favorite), (true, false), reason: value);
      expect(serializeEntry(e), src, reason: value);
    }
  });
  test('en-tête cassé, absent, BOM, CRLF', () {
    final broken = parseEntry('---\netiquettes: [\n---\nx');
    expect((broken.raw, broken.body), (true, '---\netiquettes: [\n---\nx'));
    final plain = parseEntry('juste du texte');
    expect((plain.body, plain.raw, plain.date), ('juste du texte', false, ''));
    expect(parseEntry('\uFEFF---\r\nhumeur: 2\r\n---\r\nx').mood, 2);
  });
  test('valeur fausse ou en-tête illisible : texte brut réécrit intact', () {
    for (final header in [
      'humeur: 0',
      'humeur: 6',
      'humeur: "4"',
      'etiquettes: travail',
      'personnes: [1]',
      'date: hier',
      '- liste',
      'x: .nan',
      'x: {1: 2}',
    ]) {
      final src = '\uFEFF---\r\n$header\r\n---\r\nx';
      final e = parseEntry(src);
      expect(e.raw, true, reason: header);
      expect(serializeEntry(e), src, reason: header);
    }
    expect(parseEntry('---\nsans fin').raw, true);
  });
  test('clés inconnues et corps commençant par --- survivent', () {
    final e = parseEntry('---\n"a: b": {c: [1, null]}\nvide:\n---\n');
    final again = parseEntry(serializeEntry(e));
    expect(again.raw, false);
    expect(again.extra, {
      'a: b': {
        'c': [1, null],
      },
      'vide': null,
    });
    final rule = Entry(date: '', body: '---\nhumeur: 9\n---\n');
    expect(parseEntry(serializeEntry(rule)).body, rule.body);
  });
  test('nombre inconnu dont le texte changerait : brut', () {
    for (final header in [
      'code: 007',
      'version: 1.10',
      'tel: +33612345678',
      'id: 12345678901234567890',
      'c: 0x1A',
      'n: {a: [1, 007]}',
      'etiquettes: [007]',
    ]) {
      final src = '---\n$header\n---\nx';
      final e = parseEntry(src);
      expect(e.raw, true, reason: header);
      expect(serializeEntry(e), src, reason: header);
    }
    final safe = parseEntry('---\nn: 7 # sept\nf: [1.5, -2]\ns: "007"\n---\n');
    expect(safe.raw, false);
    expect(safe.extra, {
      'n': 7,
      'f': [1.5, -2],
      's': '007',
    });
  });
  test('clés ressemblant à un booléen ou à null', () {
    const keys = ['true', 'True', 'false', 'FALSE', 'null', 'Null'];
    final e = Entry(date: '', extra: {for (final k in keys) k: 1});
    final again = parseEntry(serializeEntry(e));
    expect(again.raw, false);
    expect(again.extra, e.extra);
  });
  test('délimiteurs suivis d\'espaces ou de tabulations', () {
    for (final src in [
      '--- \nhumeur: 2\n---\nx',
      '---\nhumeur: 2\n--- \t\nx',
      '---\t\r\nhumeur: 2\r\n--- \r\nx',
    ]) {
      final e = parseEntry(src);
      expect((e.mood, e.body, e.raw), (2, 'x', false), reason: src);
    }
  });
  test('suivis lus hors de extra', () {
    final e = parseEntry(
      '---\nsuivis: {"Dépenses": 12.50, "Repas": "riz"}\n---\nx',
    );
    expect(e.raw, false);
    expect(e.trackers, {'Dépenses': 12.5, 'Repas': 'riz'});
    expect(e.extra, isEmpty);
  });
  test('aller-retour des suivis', () {
    final e = Entry(
      date: '',
      trackers: {'Dépenses': 12.5, 'a: b': 45, 'dit "x"': 'é: "y"\nz'},
    );
    final again = parseEntry(serializeEntry(e));
    expect([again.raw, again.trackers], [false, e.trackers]);
    expect(serializeEntry(Entry(date: '')), isNot(contains('suivis')));
  });
  test('suivis inexploitables : brut', () {
    for (final value in ['3', '{a: [1]}', '{a: true}', '{a: .nan}', '{a: }']) {
      final src = '---\nsuivis: $value\n---\nx';
      final e = parseEntry(src);
      expect(e.raw, true, reason: value);
      expect(serializeEntry(e), src, reason: value);
    }
  });
  test('nombre de suivi dont le texte changerait : brut', () {
    for (final value in [
      '{a: 007}',
      '{a: +33612345678}',
      '{a: 0x1F}',
      '{a: 12345678901234567890}',
      '\n  a: 007',
    ]) {
      final src = '---\nsuivis: $value\n---\nx';
      final e = parseEntry(src);
      expect(e.raw, true, reason: value);
      expect(serializeEntry(e), src, reason: value);
    }
    final e = parseEntry(
      '---\nsuivis: {a: 12.50, b: 100, c: 100.00, d: "007", e: 0}\n---\n',
    );
    expect(e.raw, false);
    expect(e.trackers, {'a': 12.5, 'b': 100, 'c': 100, 'd': '007', 'e': 0});
  });
}
