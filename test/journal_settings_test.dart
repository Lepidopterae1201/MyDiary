import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_diary/journal_settings.dart';

void main() {
  late Directory tmp;
  late Directory root;
  late JournalSettings settings;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('reglages');
    root = Directory('${tmp.path}/journal')..createSync();
    settings = JournalSettings(root);
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  File file(String path) => File('${root.path}/$path');
  File write(String path, String text) => file(path)
    ..createSync(recursive: true)
    ..writeAsStringSync(text);
  const main = '.mydiary/journal.yaml';
  const copyName = 'journal.sync-conflict-20261217-101500-ABC2DEF.yaml';
  const copy = '.mydiary/$copyName';
  const models = '.mydiary/modeles';
  List<String> names() => [for (final t in settings.read().trackers) t.name];

  test('dossier neuf : défauts, et rien n\'est écrit', () {
    final config = settings.read();
    expect(config.trackers, isEmpty);
    expect(config.defaultTemplate, 'Le soir');
    expect(settings.templates(), builtInTemplates);
    expect(builtInTemplates.keys, [
      'Le soir',
      'Trois bonnes choses',
      'Idées',
      'La semaine',
    ]);
    expect(Directory('${root.path}/.mydiary').existsSync(), isFalse);
  });

  test('update puis read : mêmes suivis, aucun modèle par défaut', () {
    settings.update(
      (c) => c
        ..trackers = [
          Tracker(name: 'Dépenses', type: TrackerType.number, unit: '€'),
          Tracker(name: 'Repas "du" soir: #1', type: TrackerType.text),
        ]
        ..defaultTemplate = null,
    );
    final config = settings.read();
    expect(
      [for (final t in config.trackers) (t.name, t.type, t.unit)],
      [
        ('Dépenses', TrackerType.number, '€'),
        ('Repas "du" soir: #1', TrackerType.text, null),
      ],
    );
    expect(config.defaultTemplate, isNull);
    expect(file(main).readAsStringSync(), contains('nom: "Dépenses"'));
  });

  test('format écrit à la main, et liste vide réécrite', () {
    write(main, 'suivis:\n  - {nom: Repas, type: texte}\nmodele: "Idées"\n');
    expect(names(), ['Repas']);
    expect(settings.read().defaultTemplate, 'Idées');
    settings.update((c) => c..trackers = []);
    expect(names(), isEmpty);
    expect(settings.read().defaultTemplate, 'Idées');
  });

  test('copie en conflit : suivis réunis, puis copie en corbeille', () {
    write(main, 'suivis:\n  - {nom: A, type: texte}\nmodele: "Idées"\n');
    const other =
        'suivis:\n  - {nom: A, type: nombre}\n  - {nom: B, type: nombre}\n'
        'modele: ""\n';
    write(copy, other);
    expect(names(), ['A', 'B']);
    expect(settings.read().trackers.first.type, TrackerType.text);
    expect(settings.read().defaultTemplate, 'Idées');
    settings.update((c) => c);
    expect(names(), ['A', 'B']);
    expect(file(copy).existsSync(), isFalse);
    expect(file('.corbeille/$copy').readAsStringSync(), other);
  });

  test('principal illisible : FormatException, octets inchangés', () {
    for (final bad in [
      'suivis: [',
      'suivis:\n  - {nom: A, type: couleur}\n',
      'suivis: []\ninconnu: 1\n',
      'suivis:\n  - {nom: A, type: texte, inconnu: 1}\n',
    ]) {
      write(main, bad);
      expect(() => settings.read(), throwsFormatException, reason: bad);
      expect(() => settings.update((c) => c), throwsFormatException);
      expect(file(main).readAsStringSync(), bad);
    }
    file(main).writeAsBytesSync([0xff, 0xfe]);
    expect(() => settings.read(), throwsFormatException);
  });

  test('copie en conflit illisible : ignorée et laissée', () {
    write(copy, 'suivis: [');
    expect(names(), isEmpty);
    settings.update((c) => c);
    expect(file(copy).readAsStringSync(), 'suivis: [');
  });

  test('liens jamais suivis', () {
    final outside = File('${tmp.path}/dehors')
      ..writeAsStringSync('suivis:\n  - {nom: A, type: texte}\n');
    Directory('${root.path}/$models').createSync(recursive: true);
    Link('${root.path}/$main').createSync(outside.path);
    Link('${root.path}/$models/lien.md').createSync(outside.path);
    expect(() => settings.read(), throwsFormatException);
    expect(() => settings.update((c) => c), throwsFormatException);
    expect(settings.templates(), isEmpty);

    Directory('${root.path}/.mydiary').deleteSync(recursive: true);
    final elsewhere = Directory('${tmp.path}/ailleurs')..createSync();
    Link('${root.path}/.mydiary').createSync(elsewhere.path);
    expect(
      () => settings.saveTemplate('x', 't', create: true),
      throwsA(isA<FileSystemException>()),
    );
    expect(
      () => settings.update((c) => c),
      throwsA(isA<FileSystemException>()),
    );
    expect(elsewhere.listSync(), isEmpty);
  }, skip: Platform.isWindows);

  test('première modification : les quatre modèles sont écrits', () {
    settings.saveTemplate('Le soir', 'à moi', create: false);
    expect(Directory('${root.path}/$models').listSync(), hasLength(4));
    expect(settings.templates(), {...builtInTemplates, 'Le soir': 'à moi'});
  });

  test('suppression : en corbeille, et les quatre supprimés restent ainsi', () {
    settings.deleteTemplate('Idées');
    expect(
      file('.corbeille/$models/Idées.md').readAsStringSync(),
      builtInTemplates['Idées'],
    );
    for (final name in settings.templates().keys.toList()) {
      settings.deleteTemplate(name);
    }
    expect(settings.templates(), isEmpty);
  });

  test('créer sur un nom existant : refusé, contenu intact', () {
    Matcher refused = throwsA(isA<FileSystemException>());
    for (final name in ['Le soir', 'le SOIR', 'IDÉES']) {
      expect(
        () => settings.saveTemplate(name, 'x', create: true),
        refused,
        reason: name,
      );
    }
    expect(Directory('${root.path}/.mydiary').existsSync(), isFalse);
    settings.saveTemplate('Été', 'mien', create: true);
    expect(() => settings.saveTemplate('été', 'x', create: true), refused);
    expect(settings.templates()['Été'], 'mien');
    expect(settings.templates(), hasLength(5));
    expect(() => settings.saveTemplate('../x', 'x', create: false), refused);
    expect(() => settings.deleteTemplate('../journal'), refused);
  });

  test('noms de modèles', () {
    for (final name in ['', 'a/b', r'a\b', '10:30', 'nul', '.x', 'x.']) {
      expect(templateNameError(name), isNotNull, reason: name);
    }
    expect(templateNameError('Le soir'), isNull);
  });

  test('racine absente : rien n\'est créé', () {
    root.deleteSync();
    Matcher refused = throwsA(isA<FileSystemException>());
    expect(() => settings.update((c) => c), refused);
    expect(() => settings.saveTemplate('x', 't', create: true), refused);
    expect(() => settings.deleteTemplate('Idées'), refused);
    expect(root.existsSync(), isFalse);
  });
}
