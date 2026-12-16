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
  test('en-tête cassé, absent, BOM, CRLF', () {
    final broken = parseEntry('---\netiquettes: [\n---\nx');
    expect((broken.raw, broken.body), (true, '---\netiquettes: [\n---\nx'));
    final plain = parseEntry('juste du texte');
    expect((plain.body, plain.raw, plain.date), ('juste du texte', false, ''));
    expect(parseEntry('﻿---\r\nhumeur: 2\r\n---\r\nx').mood, 2);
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
      final src = '﻿---\r\n$header\r\n---\r\nx';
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
}
