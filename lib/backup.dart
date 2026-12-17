import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:archive/archive_io.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path/path.dart' as p;

import 'journal_store.dart';

/// Erreur à montrer telle quelle à l'auteur.
class BackupException implements Exception {
  BackupException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// [path] est-il [root] ou dedans ? Compare les fichiers eux-mêmes : liens,
/// casse et montages compris.
bool isWithin(String path, String root) {
  if (!Directory(root).existsSync()) return false;
  final realRoot = Directory(root).resolveSymbolicLinksSync();
  var dir = Directory(path).resolveSymbolicLinksSync();
  while (true) {
    if (FileSystemEntity.identicalSync(dir, realRoot)) return true;
    if (p.dirname(dir) == dir) return false;
    dir = p.dirname(dir);
  }
}

String _zipName(String prefix, DateTime now) {
  String two(int n) => '$n'.padLeft(2, '0');
  return '$prefix-${'${now.year}'.padLeft(4, '0')}-${two(now.month)}-'
      '${two(now.day)}-${two(now.hour)}${two(now.minute)}${two(now.second)}.zip';
}

String backupName(DateTime now) => _zipName('journal', now);

/// Les fichiers propres à Syncthing, à chaque appareil les siens.
const _syncFiles = {'.stfolder', '.stignore', '.stversions'};

/// Tout le journal, sans les fichiers temporaires ou de Syncthing ni les liens.
Future<File> createBackup(
  Directory journal,
  Directory destination,
  DateTime now,
) {
  final root = journal.path, dest = destination.path;
  final name = backupName(now);
  return Isolate.run(
    () => guard(
      'La sauvegarde a échoué',
      () => _write(root, dest, name, () => _walk(root, '')),
    ),
  );
}

/// Les entrées [paths] et leurs pièces jointes, rangées comme dans le journal.
Future<File> exportEntries(
  Directory journal,
  List<String> paths,
  Directory destination,
  DateTime now,
) {
  final root = journal.path, dest = destination.path;
  final name = _zipName('export', now);
  final entries = [...paths];
  return Isolate.run(
    () => guard(
      'L\'export a échoué',
      () => _write(root, dest, name, () => _selection(root, entries)),
    ),
  );
}

/// Restaure dans [target], qui doit exister et être vide, `.stignore` mis à
/// part : l'appli le crée dans tout dossier ouvert comme journal. Rien n'y est écrit
/// tant que toute l'archive n'a pas été vérifiée.
Future<void> restoreBackup(File archive, Directory target) {
  final source = archive.path, dest = target.path;
  return Isolate.run(
    () => guard(
      'La restauration a échoué',
      () => _restore(source, dest),
      restoring: true,
    ),
  );
}

/// [restoring] : seule la lecture d'une archive permet de l'accuser.
@visibleForTesting
T guard<T>(String failure, T Function() body, {bool restoring = false}) {
  try {
    return body();
  } on BackupException {
    rethrow;
  } on FileSystemException catch (e) {
    throw BackupException(
      '$failure : ${e.osError?.message ?? e.message} (${e.path})',
    );
  } catch (e) {
    throw BackupException(
      '$failure : ${restoring ? 'archive illisible ou endommagée.' : e}',
    );
  }
}

/// Fichiers de [root] à sauvegarder ; les dossiers vides finissent par `/`.
/// Un dossier illisible fait échouer : rien n'est omis en silence.
List<String> _walk(String root, String prefix) {
  final found = <String>[];
  for (final item in Directory(
    p.join(root, prefix),
  ).listSync(followLinks: false)) {
    final name = p.basename(item.path);
    if (_syncFiles.contains(name) || name.endsWith('.tmp')) continue;
    if (item is File) found.add('$prefix$name');
    if (item is Directory) {
      final inside = _walk(root, '$prefix$name/');
      found.addAll(inside.isEmpty ? ['$prefix$name/'] : inside);
    }
  }
  return found..sort();
}

List<String> _selection(String root, List<String> entries) {
  final real = Directory(root).resolveSymbolicLinksSync();
  // Faux pour un lien, ou un fichier atteint à travers un lien.
  bool plain(String path) => p.equals(
    File(p.join(root, path)).resolveSymbolicLinksSync(),
    p.join(real, path),
  );
  final store = JournalStore(Directory(root));
  final found = <String>{};
  for (final entry in entries) {
    if (!plain(entry)) {
      throw BackupException('Entrée impossible à exporter : $entry');
    }
    found.add(entry);
    for (final file in store.attachmentsOf(entry)) {
      // Noms d'archive en `/`, comme ceux de _walk.
      final path = p.posix.joinAll(p.split(p.relative(file.path, from: root)));
      if (!path.endsWith('.tmp') && plain(path)) found.add(path);
    }
  }
  return found.toList();
}

/// Écrit sous un nom temporaire, relit, puis renomme sans rien remplacer.
File _write(
  String root,
  String destination,
  String name,
  List<String> Function() list,
) {
  if (!Directory(root).existsSync()) {
    throw BackupException('Dossier du journal introuvable : $root');
  }
  if (!Directory(destination).existsSync()) {
    throw BackupException('Dossier de destination introuvable : $destination');
  }
  if (isWithin(destination, root)) {
    throw BackupException('La destination ne peut pas être dans le journal.');
  }
  final names = list();

  final random = Random.secure().nextInt(1 << 32);
  final temp = File(p.join(destination, '.$name.$random.tmp'))
    ..createSync(exclusive: true);
  File? reserved;
  try {
    final sizes = _zip(root, names, temp.path);
    _flush(temp);
    _verify(temp.path, sizes);

    final stem = p.basenameWithoutExtension(name);
    for (var i = 1; reserved == null; i++) {
      final file = File(
        p.join(destination, i == 1 ? name : '$stem-$i${p.extension(name)}'),
      );
      try {
        reserved = file..createSync(exclusive: true);
      } on PathExistsException {
        continue;
      }
    }
    // Ne remplace que le fichier vide créé à l'instant : pas de lien physique
    // sur le stockage partagé d'Android.
    return temp.renameSync(reserved.path);
  } catch (_) {
    // Ne retirer que ce qu'on vient de créer.
    try {
      if (temp.existsSync()) temp.deleteSync();
      if (reserved != null && reserved.lengthSync() == 0) reserved.deleteSync();
    } on FileSystemException {
      // Déjà disparu : c'est l'erreur d'origine qui compte.
    }
    rethrow;
  }
}

/// Compresse en flux et renvoie la taille lue de chaque élément.
Map<String, int> _zip(String root, List<String> names, String path) {
  final sizes = <String, int>{};
  final out = OutputFileStream(path);
  try {
    final zip = ZipEncoder(streamed: true)..startEncode(out);
    for (final name in names) {
      // L'encodeur en ferait un `/`, donc un autre chemin.
      if (name.contains(r'\')) {
        throw BackupException('Nom de fichier non pris en charge : $name');
      }
      if (name.endsWith('/')) {
        zip.add(ArchiveFile.directory(name));
        sizes[name] = 0;
        continue;
      }
      final input = InputFileStream(p.join(root, name));
      try {
        sizes[name] = input.length;
        zip.add(ArchiveFile.stream(name, input));
      } finally {
        input.closeSync();
      }
    }
    zip.endEncode();
  } finally {
    out.closeSync();
  }
  return sizes;
}

/// Force l'écriture sur le disque.
void _flush(File file) {
  final handle = file.openSync(mode: FileMode.append);
  try {
    handle.flushSync();
  } finally {
    handle.closeSync();
  }
}

class _Discard implements Sink<List<int>> {
  @override
  void add(List<int> data) {}

  @override
  void close() {}
}

/// Lecteur (`C:`), flux NTFS, nom de périphérique, point ou espace final :
/// Windows écrirait ailleurs ou nulle part.
final _windowsBad = RegExp(
  r'[<>:"|?*\x00-\x1f]|[. ]$'
  r'|^(con|prn|aux|nul|conin\$|conout\$|(com|lpt)[0-9¹²³]) *(\..*)?$',
  caseSensitive: false,
);

bool _badPart(String part) =>
    ['', '.', '..'].contains(part) ||
    Platform.isWindows && _windowsBad.hasMatch(part);

/// Décode [input] et contrôle tous les noms et tous les CRC, sans rien écrire.
List<ArchiveFile> _check(InputStream input) {
  final decoder = ZipDecoder();
  final archive = decoder.decodeStream(input, verify: true);
  Never refuse(String name) =>
      throw BackupException('Archive refusée, élément suspect : $name');

  // Un nom en double écraserait le premier.
  if (decoder.directory.fileHeaders.length != archive.length) {
    refuse('nom en double');
  }
  final names = <String>{};
  final files = <String>{};
  for (final entry in archive) {
    var name = entry.name;
    if (entry.isDirectory && name.endsWith('/')) {
      name = name.substring(0, name.length - 1);
    }
    if (entry.isSymbolicLink ||
        name.contains(r'\') ||
        name.contains('\x00') ||
        name.split('/').any(_badPart) ||
        !names.add(name)) {
      refuse(entry.name);
    }
    if (entry.isFile) files.add(name);
  }
  for (final name in names) {
    for (var up = p.url.dirname(name); up != '.'; up = p.url.dirname(up)) {
      if (files.contains(up)) refuse(name);
    }
  }
  for (final entry in archive) {
    if (entry.isFile) entry.writeContent(SinkOutputStream(_Discard()));
  }
  return archive.files;
}

/// Une archive annoncée réussie doit être restaurable et complète.
void _verify(String path, Map<String, int> sizes) {
  final input = InputFileStream(path);
  try {
    final found = _check(input);
    if (found.length != sizes.length ||
        found.any((e) => sizes[e.name] != (e.isFile ? e.size : 0))) {
      throw BackupException('La relecture de l\'archive a échoué.');
    }
  } finally {
    input.closeSync();
  }
}

void _restore(String archive, String target) {
  final root = Directory(target);
  if (!root.existsSync() ||
      root.listSync().any((f) => p.basename(f.path) != '.stignore')) {
    throw BackupException(
      'Le dossier de restauration doit exister et être vide.',
    );
  }
  final input = InputFileStream(archive);
  // Ce qu'on crée, pour ne retirer que cela en cas d'échec.
  final created = <FileSystemEntity>[];
  try {
    for (final entry in _check(input)) {
      final parts = p.url.split(entry.name);
      var dir = target;
      for (final part in parts.take(parts.length - (entry.isFile ? 1 : 0))) {
        dir = p.join(dir, part);
        final folder = Directory(dir);
        if (!folder.existsSync()) {
          folder.createSync();
          created.add(folder);
        }
      }
      if (!entry.isFile) continue;
      final file = File(p.join(dir, parts.last))..createSync(exclusive: true);
      created.add(file);
      final out = OutputFileStream(file.path);
      try {
        entry.writeContent(out);
      } finally {
        out.closeSync();
      }
      _flush(file);
    }
  } catch (_) {
    for (final item in created.reversed) {
      try {
        item.deleteSync();
      } on FileSystemException {
        // Continuer : c'est l'erreur d'origine qui compte.
      }
    }
    rethrow;
  } finally {
    input.closeSync();
  }
}
