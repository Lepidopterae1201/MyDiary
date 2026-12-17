import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_diary/journal_store.dart';

void main() {
  late Directory root;
  late JournalStore store;
  const dir = '2026/12';
  const name = '2026-12-16-213045';
  const original = '$dir/$name.md';
  const copy = '$dir/$name.sync-conflict-20261217-101500-ABC2DEF.md';
  const mine = '---\n---\nici\n\n![a.jpg]($name/a.jpg)\n';
  const theirs = '---\n---\nailleurs\n\n![a.jpg]($name/a.jpg)\n';
  const conflict = (original: original, copy: copy);

  File file(String path) => File('${root.path}/$path');
  void put(String path, String text) => file(path)
    ..createSync(recursive: true)
    ..writeAsStringSync(text);
  String text(String path) => file(path).readAsStringSync();
  String trashed(String path) => text('.corbeille/$path');
  Map<String, String> snapshot() => {
    for (final f in root.listSync(recursive: true).whereType<File>())
      f.path: f.readAsStringSync(),
  };

  setUp(() {
    root = Directory.systemTemp.createTempSync('journal');
    store = JournalStore(root);
    put(original, mine);
    put(copy, theirs);
    put('$dir/$name/a.jpg', 'photo');
  });
  tearDown(() => root.deleteSync(recursive: true));

  Future<void> resolve(Keep keep, {String? seen = mine}) =>
      store.resolve(conflict, keep, seenOriginal: seen, seenCopy: theirs);

  test('noms reconnus et ignorés', () {
    expect(conflictOriginal(copy), original);
    expect(
      conflictOriginal('n.sync-conflict-20261217-101500-ABC2DEF.md'),
      'n.md',
    );
    for (final other in [
      original,
      'n.sync-conflict.md',
      'sync-conflict-20261217-101500-ABC2DEF.md',
      'n.sync-conflict-2026-101500-ABC2DEF.md',
      'n.sync-conflict-20261217-101500-ABC2DEF.jpg',
    ]) {
      expect(conflictOriginal(other), isNull, reason: other);
    }
  });

  test('conflit de conflit rattaché à l\'original', () {
    const twice =
        '$dir/$name.sync-conflict-20261217-101500-ABC2DEF'
        '.sync-conflict-20261218-090000-XYZ7XYZ.md';
    expect(conflictOriginal(twice), original);
    put(twice, 'x');
    expect(store.listConflicts(), [
      conflict,
      (original: original, copy: twice),
    ]);
  });

  test('absents de listEntries', () {
    expect(store.listEntries(), [original]);
    expect(store.listConflicts(), [conflict]);
  });

  test(
    'garder l\'original : la copie va en corbeille, photos en place',
    () async {
      await resolve(Keep.original);
      expect(text(original), mine);
      expect(file(copy).existsSync(), isFalse);
      expect(trashed(copy), theirs);
      expect(text('$dir/$name/a.jpg'), 'photo');
    },
  );

  test(
    'garder la copie : l\'original va en corbeille, la copie prend son nom',
    () async {
      await resolve(Keep.copy);
      expect(text(original), theirs);
      expect(file(copy).existsSync(), isFalse);
      expect(trashed(original), mine);
      expect(text('$dir/$name/a.jpg'), 'photo');
    },
  );

  test('garder les deux : nouvelle entrée avec ses propres photos, puis '
      'supprimer l\'une laisse l\'autre intacte', () async {
    await resolve(Keep.both);
    const second = '$dir/$name-2.md';
    expect(store.listEntries(), [second, original]);
    expect(store.listConflicts(), isEmpty);
    expect(text(original), mine);
    expect(text(second), '---\n---\nailleurs\n\n![a.jpg]($name-2/a.jpg)\n');
    expect(trashed(copy), theirs);
    await store.delete(original);
    expect(text('$dir/$name-2/a.jpg'), 'photo');
  });

  test('garder les deux : liens encodés ou écrits à la main', () async {
    const c = (
      original: 'Mes (1).md',
      copy: 'Mes (1).sync-conflict-20261217-101500-ABC2DEF.md',
    );
    const body =
        '![x](Mes%20%281%29/x.jpg) [y](<./Mes (1)/y.pdf>)\n'
        '[z]: Mes%20%281%29/z.pdf\nMes (1)/ intact';
    put(c.original, 'o');
    put(c.copy, body);
    put('Mes (1)/x.jpg', 'x');
    await store.resolve(c, Keep.both, seenOriginal: 'o', seenCopy: body);
    expect(
      text('Mes (1)-2.md'),
      '![x](Mes%20%281%29-2/x.jpg) [y](<./Mes%20%281%29-2/y.pdf>)\n'
      '[z]: Mes%20%281%29-2/z.pdf\nMes (1)/ intact',
    );
  });

  test('garder les deux qui échoue : les deux versions restent', () async {
    final photo = file('$dir/$name/a.jpg').path;
    Process.runSync('chmod', ['000', photo]);
    await expectLater(resolve(Keep.both), throwsA(isA<FileSystemException>()));
    Process.runSync('chmod', ['644', photo]);
    expect(store.listEntries(), [original]);
    expect(store.listConflicts(), [conflict]);
    expect(text(copy), theirs);
  }, skip: Platform.isWindows); // Pas de chmod sous Windows.

  for (final keep in [Keep.original, Keep.copy, Keep.both]) {
    test('original absent : garder renomme ($keep)', () async {
      file(original).deleteSync();
      await resolve(keep, seen: null);
      expect(file(copy).existsSync(), isFalse);
      if (keep == Keep.original) {
        // Seule la copie existe : « l'original » est son absence.
        expect(trashed(copy), theirs);
        expect(file(original).existsSync(), isFalse);
      } else {
        expect(text(original), theirs);
      }
      expect(text('$dir/$name/a.jpg'), 'photo');
    });
  }

  test(
    'supprimer une entrée en conflit laisse les photos à la copie',
    () async {
      await store.delete(original);
      expect(text('$dir/$name/a.jpg'), 'photo');
      expect(trashed(original), mine);
      expect(trashed('$dir/$name/a.jpg'), 'photo');
      expect(store.listConflicts(), [conflict]);
    },
  );

  test('fichier changé entre-temps : ConflictChanged, rien ne bouge', () async {
    final changes = <void Function()>[
      () => put(original, 'autre'),
      () => put(copy, 'autre'),
      () => file(original).deleteSync(),
      () => file(copy).deleteSync(),
    ];
    for (final change in changes) {
      put(original, mine);
      put(copy, theirs);
      change();
      final before = snapshot();
      for (final keep in Keep.values) {
        await expectLater(resolve(keep), throwsA(isA<ConflictChanged>()));
      }
      expect(snapshot(), before);
    }
    // Vu absent, mais revenu depuis.
    put(original, mine);
    put(copy, theirs);
    await expectLater(
      resolve(Keep.copy, seen: null),
      throwsA(isA<ConflictChanged>()),
    );
    expect(text(original), mine);
  });

  test('original absent : un nom déjà pris n\'est pas remplacé', () async {
    // Un lien pendant : « absent » à la vérification, mais le nom est pris.
    file(original).deleteSync();
    Link(file(original).path).createSync('${root.path}/nulle-part');
    for (final keep in [Keep.copy, Keep.both]) {
      await expectLater(
        resolve(keep, seen: null),
        throwsA(isA<ConflictChanged>()),
      );
    }
    expect(Link(file(original).path).existsSync(), isTrue);
    expect(text(copy), theirs);
  });

  test('les fichiers cachés ne sont pas copiés', () async {
    put('$dir/$name/.syncthing.b.jpg.tmp', 'partiel');
    await resolve(Keep.both);
    expect(text('$dir/$name-2/a.jpg'), 'photo');
    expect(file('$dir/$name-2/.syncthing.b.jpg.tmp').existsSync(), isFalse);
  });

  test('rien n\'est écrasé dans la corbeille', () async {
    put('.corbeille/$original', 'ancien');
    put('.corbeille/$copy', 'ancienne copie');
    await resolve(Keep.copy);
    expect(trashed(original), 'ancien');
    expect(trashed('$dir/$name-2.md'), mine);
    put(copy, theirs);
    await store.resolve(
      conflict,
      Keep.original,
      seenOriginal: theirs,
      seenCopy: theirs,
    );
    expect(trashed(copy), 'ancienne copie');
    expect(trashed(copy.replaceFirst('.md', '-2.md')), theirs);
  });

  group('liens symboliques : rien d\'extérieur n\'entre dans le journal', () {
    late Directory outside;
    setUp(() {
      outside = Directory.systemTemp.createTempSync('secret');
      File('${outside.path}/cle').writeAsStringSync('secret');
    });
    tearDown(() => outside.deleteSync(recursive: true));

    void linkFolder() {
      Directory('${root.path}/$dir/$name').deleteSync(recursive: true);
      Link('${root.path}/$dir/$name').createSync(outside.path);
    }

    test('garder les deux, dossier de pièces jointes lié', () async {
      linkFolder();
      await resolve(Keep.both);
      expect(file('$dir/$name-2/cle').existsSync(), isFalse);
      // Aucune copie, donc les liens du texte restent ceux d'origine.
      expect(text('$dir/$name-2.md'), theirs);
    });

    test('supprimer, dossier de pièces jointes lié et partagé', () async {
      linkFolder();
      await store.delete(original);
      expect(file('.corbeille/$dir/$name/cle').existsSync(), isFalse);
    });

    test('garder la copie, original lié : refusé', () async {
      file(original).deleteSync();
      Link('${root.path}/$original').createSync('${outside.path}/cle');
      await expectLater(
        resolve(Keep.copy, seen: 'secret'),
        throwsA(isA<FileSystemException>()),
      );
      expect(file('.corbeille/$original').existsSync(), isFalse);
      expect(text(copy), theirs);
    });
  });

  test('.stignore créé avec (?d)*.tmp s\'il manque', () {
    store.createStignore();
    expect(text('.stignore'), '(?d)*.tmp\n');
  });

  test('.stignore existant intact', () {
    put('.stignore', 'à moi');
    store.createStignore();
    expect(text('.stignore'), 'à moi');
  });

  test('.stignore impossible à créer : aucune erreur, rien de recréé', () {
    final missing = Directory('${root.path}/absent');
    JournalStore(missing).createStignore();
    expect(missing.existsSync(), isFalse);
  });
}
