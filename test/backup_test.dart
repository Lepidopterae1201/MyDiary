import 'dart:io';
import 'dart:math';

import 'package:archive/archive_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_diary/backup.dart';
import 'package:my_diary/journal_settings.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tmp;
  late Directory journal;
  late Directory destination;
  late Directory target;
  final now = DateTime(2026, 12, 17, 9, 5, 3);
  const entry = '2026/12/2026-12-17-090000.md';

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('sauvegarde');
    journal = Directory('${tmp.path}/journal')..createSync();
    destination = Directory('${tmp.path}/copies')..createSync();
    target = Directory('${tmp.path}/restauré')..createSync();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  File write(String path, List<int> bytes) => File('${journal.path}/$path')
    ..createSync(recursive: true)
    ..writeAsBytesSync(bytes);

  /// Chemin relatif -> octets (null pour un dossier).
  Map<String, List<int>?> tree(Directory dir) => {
    for (final e in dir.listSync(recursive: true, followLinks: false))
      p.posix.joinAll(p.split(p.relative(e.path, from: dir.path))): e is File
          ? e.readAsBytesSync()
          : null,
  };

  Matcher refused = throwsA(isA<BackupException>());

  void fill() {
    final random = Random(1);
    write(entry, '---\n---\nÉté à Besançon'.codeUnits);
    write(
      '2026/12/2026-12-17-090000/pièce jointe (été).jpg',
      List.generate(300000, (_) => random.nextInt(256)),
    );
    write('.corbeille/2026/11/vieux.md', 'jeté'.codeUnits);
    write('.nomedia', []);
    write('vide.md', []);
    Directory('${journal.path}/.corbeille/2025').createSync();
  }

  test('nom de sauvegarde', () {
    expect(backupName(now), 'journal-2026-12-17-090503.zip');
  });

  test('la sauvegarde contient les réglages et les modèles', () async {
    JournalSettings(journal)
      ..update((c) => c)
      ..saveTemplate('Mien', 'texte', create: true);
    final zip = await createBackup(journal, destination, now);
    final names = ZipDecoder().decodeBytes(zip.readAsBytesSync()).files;
    expect(
      names.map((f) => f.name),
      containsAll(['.mydiary/journal.yaml', '.mydiary/modeles/Mien.md']),
    );
  });

  test('sauvegarde puis restauration : mêmes fichiers, mêmes octets, '
      'accents dans les noms', () async {
    fill();
    final expected = tree(journal);
    write('2026/12/.x.md.123.tmp', [1]);
    write('.stfolder/marqueur', [1]);
    Link('${journal.path}/lien.md').createSync('${journal.path}/$entry');
    Link('${journal.path}/dossier-lié').createSync(tmp.path);

    final archive = await createBackup(journal, destination, now);
    expect(archive.path, p.join(destination.path, backupName(now)));
    await restoreBackup(archive, target);

    expect(tree(target), expected);
    expect(tree(destination).keys, [backupName(now)]);
  });

  test('sauvegarde sans .stversions, .stignore ni .stfolder', () async {
    write(entry, [1]);
    write('.stignore', [2]);
    write('.stfolder/marqueur', [3]);
    write('.stversions/$entry', [4]);
    write('2026/.stversions/x.md', [5]);

    await restoreBackup(await createBackup(journal, destination, now), target);

    expect(tree(target).keys, unorderedEquals(['2026', '2026/12', entry]));
  });

  test('restauration dans un dossier où seul .stignore existe', () async {
    fill();
    final archive = await createBackup(journal, destination, now);
    final ignore = File('${target.path}/.stignore')..writeAsStringSync('à moi');

    await restoreBackup(archive, target);

    expect(File('${target.path}/$entry').existsSync(), isTrue);
    expect(ignore.readAsStringSync(), 'à moi');
  });

  test('destination dans le journal refusée, même par un lien', () async {
    fill();
    final inside = Directory('${journal.path}/copies')..createSync();
    final link = Link('${tmp.path}/raccourci')..createSync(inside.path);
    for (final dir in [journal, inside, Directory(link.path)]) {
      await expectLater(createBackup(journal, dir, now), refused);
    }
    expect(inside.listSync(), isEmpty);
    expect(journal.listSync().where((e) => e.path.endsWith('.zip')), isEmpty);
  });

  test('journal ou destination introuvable', () async {
    final missing = Directory('${tmp.path}/absent');
    await expectLater(createBackup(missing, destination, now), refused);
    await expectLater(createBackup(journal, missing, now), refused);
    expect(destination.listSync(), isEmpty);
    expect(missing.existsSync(), isFalse);
  });

  test('nom déjà pris : suffixe -2', () async {
    fill();
    final old = File('${destination.path}/${backupName(now)}')
      ..writeAsStringSync('ancienne');
    final second = await createBackup(journal, destination, now);
    final third = await createBackup(journal, destination, now);
    expect(second.path, endsWith('journal-2026-12-17-090503-2.zip'));
    expect(third.path, endsWith('journal-2026-12-17-090503-3.zip'));
    expect(old.readAsStringSync(), 'ancienne');
  });

  test('échec en cours : ni .zip ni .tmp', () async {
    fill();
    final locked = write('zzz.md', [1]);
    Process.runSync('chmod', ['000', locked.path]);
    await expectLater(createBackup(journal, destination, now), refused);
    expect(destination.listSync(), isEmpty);
  }, skip: Platform.isWindows); // Pas de chmod sous Windows.

  test('nom avec barre oblique inverse : refusé, pas renommé', () async {
    write(r'a\b.md', [1]);
    await expectLater(createBackup(journal, destination, now), refused);
    expect(destination.listSync(), isEmpty);
  }, skip: Platform.isWindows); // Séparateur sous Windows, jamais dans un nom.

  test('cible non vide ou absente refusée', () async {
    fill();
    final archive = await createBackup(journal, destination, now);
    final other = File('${target.path}/.caché')..writeAsStringSync('à moi');
    await expectLater(restoreBackup(archive, target), refused);
    expect(tree(target).keys, ['.caché']);
    expect(other.readAsStringSync(), 'à moi');
    await expectLater(
      restoreBackup(archive, Directory('${tmp.path}/absent')),
      refused,
    );
    expect(Directory('${tmp.path}/absent').existsSync(), isFalse);
  });

  /// Archive fabriquée : un fichier sain, puis [bad].
  File forged(List<ArchiveFile> bad) {
    final file = File('${tmp.path}/forgée.zip');
    final out = OutputFileStream(file.path);
    final zip = ZipEncoder()..startEncode(out);
    zip.add(ArchiveFile.string('a.md', 'sain'));
    bad.forEach(zip.add);
    zip.endEncode();
    out.closeSync();
    return file;
  }

  Future<void> expectRefused(File archive) async {
    await expectLater(restoreBackup(archive, target), refused);
    expect(target.listSync(), isEmpty);
    expect(File('${tmp.path}/evil').existsSync(), isFalse);
  }

  test('../, chemin absolu, lien, doublon : refusés, cible vide', () async {
    ArchiveFile text(String name) => ArchiveFile.string(name, 'x');
    for (final bad in [
      [text('../evil')],
      [text('b/../../evil')],
      [text('${tmp.path}/evil')],
      [text('./b')],
      [ArchiveFile.symlink('lien', '../evil')],
      [ArchiveFile.directory('../evil/')],
      [text('a.md')],
      [text('a.md/b')],
      // Lecteur, flux NTFS, nom réservé ou point final : autre chemin écrit.
      if (Platform.isWindows)
        for (final name in [
          'a:b',
          'NUL',
          'b/con.md',
          'nul .md',
          'COM¹',
          'conin\$.txt',
          'x.',
          'b/x ',
        ])
          [text(name)],
    ]) {
      await expectRefused(forged(bad));
    }
  });

  test('zip tronqué, abîmé ou pas un zip : refusé, cible vide', () async {
    fill();
    final bytes = (await createBackup(
      journal,
      destination,
      now,
    )).readAsBytesSync();
    final broken = File('${tmp.path}/abîmé.zip');
    for (final content in [
      bytes.sublist(0, bytes.length ~/ 2),
      bytes.sublist(0, bytes.length - 1),
      // Un octet retourné au milieu de la photo : seul le CRC le voit.
      [...bytes]..[bytes.length ~/ 2] ^= 0xff,
      'pas un zip'.codeUnits,
      <int>[],
    ]) {
      broken.writeAsBytesSync(content);
      await expectRefused(broken);
    }
    await expectRefused(File('${tmp.path}/absent.zip'));
  });

  test('écriture impossible en cours de restauration : cible vide', () async {
    final archive = forged([
      ArchiveFile.string('b/c.md', 'x'),
      ArchiveFile.string('n' * 300, 'x'),
    ]);
    await expectRefused(archive);
  });

  test('erreur imprévue : seule la restauration accuse l\'archive', () {
    String message({bool restoring = false}) {
      try {
        guard('Échec', () => throw StateError('boum'), restoring: restoring);
      } on BackupException catch (e) {
        return e.message;
      }
    }

    expect(message(), 'Échec : Bad state: boum');
    expect(
      message(restoring: true),
      'Échec : archive illisible ou endommagée.',
    );
  });

  test('export : seulement les entrées données', () async {
    fill();
    write('2026/12/autre.md', [2]);
    write('2026/12/autre/photo.jpg', [3]);
    write('2026.md', [4]);
    write('2026-pj/a.jpg', [5]);
    Link('${journal.path}/2026-pj/lien.jpg')
        .createSync('${journal.path}/$entry');

    final archive = await exportEntries(
      journal,
      [entry, '2026.md'],
      destination,
      now,
    );
    expect(archive.path, endsWith('export-2026-12-17-090503.zip'));
    final zip = ZipDecoder().decodeBytes(archive.readAsBytesSync());
    expect(
      zip.map((f) => f.name),
      unorderedEquals([
        entry,
        '2026/12/2026-12-17-090000/pièce jointe (été).jpg',
        '2026.md',
        '2026-pj/a.jpg',
      ]),
    );
    await expectLater(
      exportEntries(journal, ['absente.md'], destination, now),
      refused,
    );
    await expectLater(exportEntries(journal, [entry], journal, now), refused);
    expect(destination.listSync(), hasLength(1));
  });
}
