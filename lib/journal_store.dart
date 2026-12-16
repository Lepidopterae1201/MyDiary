import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;

import 'entry.dart';

typedef SaveResult = ({String path, bool conflict});

const _images = {
  '.jpg',
  '.jpeg',
  '.png',
  '.gif',
  '.webp',
  '.bmp',
  '.heic',
  '.heif',
};

final _dateFolder = RegExp(r'^\d{4}(/\d{2})?$');

/// Seul code qui écrit dans le journal. Les chemins sont relatifs à [root].
class JournalStore {
  JournalStore(this.root);

  final Directory root;

  File _file(String path) => File(p.join(root.path, path));

  /// `2026.md` et `2026/12.md` ne possèdent pas le dossier de même nom : il
  /// contient les entrées de l'année ou du mois.
  static String _suffix(String path) =>
      _dateFolder.hasMatch(p.withoutExtension(path)) ? '-pj' : '';

  /// Dossier des pièces jointes : le chemin de l'entrée sans `.md`.
  Directory _folder(String path) => Directory(
    p.join(root.path, '${p.withoutExtension(path)}${_suffix(path)}'),
  );

  void _checkRoot() {
    if (!root.existsSync()) {
      throw FileSystemException('Dossier du journal introuvable', root.path);
    }
  }

  /// Vrai si une entrée voisine a [folder] pour dossier de pièces jointes.
  bool _isAttachments(String folder) {
    final stem = folder.endsWith('-pj')
        ? folder.substring(0, folder.length - 3)
        : folder;
    return [folder, stem].any(
      (s) =>
          _file('$s.md').existsSync() &&
          _folder('$s.md').path == p.join(root.path, folder),
    );
  }

  Iterable<String> listEntries() {
    _checkRoot();
    final found = <String>[];
    void walk(Directory dir, String prefix) {
      for (final item in dir.listSync(followLinks: false)) {
        final name = p.basename(item.path);
        if (name.startsWith('.')) continue;
        if (item is Directory && !_isAttachments('$prefix$name')) {
          walk(item, '$prefix$name/');
        }
        if (item is File && name.endsWith('.md')) found.add('$prefix$name');
      }
    }

    walk(root, '');
    return found..sort();
  }

  Future<String> read(String path) => _file(path).readAsString();

  List<File> attachmentsOf(String path) {
    final dir = _folder(path);
    if (!dir.existsSync()) return [];
    return dir
        .listSync()
        .whereType<File>()
        .where((f) => !p.basename(f.path).startsWith('.'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));
  }

  /// Un niveau à la fois : un [root] disparu n'est jamais recréé.
  Directory _makeDirs(String relative) {
    var dir = root;
    for (final part in p.split(relative)) {
      dir = Directory(p.join(dir.path, part))..createSync();
    }
    return dir;
  }

  // encodeComponent laisse les parenthèses, qui fermeraient le lien.
  static String _encode(String name) =>
      Uri.encodeComponent(name).replaceAll('(', '%28').replaceAll(')', '%29');

  /// Vrai si le fichier n'est plus celui qui a été lu.
  bool _changed(String path, String original) {
    try {
      return _file(path).readAsStringSync() != original;
    } on FileSystemException {
      // Disparu ou illisible : ne pas y toucher.
      return true;
    }
  }

  /// Crée vide le premier fichier libre parmi `stem.ext`, `stem-2.ext`...
  /// La création exclusive garantit qu'on ne remplace le fichier de personne.
  File _reserve(String dir, String stem, String ext, {bool folder = false}) {
    for (var i = 1; ; i++) {
      final name = i == 1 ? stem : '$stem-$i';
      final file = File(p.join(dir, '$name$ext'));
      if (folder &&
          FileSystemEntity.typeSync(p.join(dir, name)) !=
              FileSystemEntityType.notFound) {
        continue;
      }
      try {
        return file..createSync(exclusive: true);
      } on PathExistsException {
        continue;
      }
    }
  }

  Future<SaveResult> save({
    required Entry entry,
    required DateTime now,
    String? path,
    String? original,
    List<File> attachments = const [],
  }) async {
    if (path != null && original == null) {
      throw ArgumentError.notNull('original');
    }
    if (path != null && (entry.raw || parseEntry(original!).raw)) {
      throw StateError('Une entrée illisible n\'est jamais réécrite');
    }
    _checkRoot();
    // Tout vérifier avant la moindre écriture.
    for (final source in attachments) {
      source.openSync().closeSync();
    }

    final conflict = path != null && _changed(path, original!);
    File? reserved;
    if (path == null || conflict) {
      String two(int n) => '$n'.padLeft(2, '0');
      final year = '${now.year}'.padLeft(4, '0');
      final month = two(now.month);
      // Une copie de conflit reste à côté de l'original : ses liens tiennent.
      final folder = path == null ? '$year/$month' : p.dirname(path);
      reserved = _reserve(
        _makeDirs(folder).path,
        '$year-$month-${two(now.day)}-'
            '${two(now.hour)}${two(now.minute)}${two(now.second)}',
        '.md',
        folder: true,
      );
      path = p.normalize('$folder/${p.basename(reserved.path)}');
    }

    final target = _file(path);
    File? temp;
    try {
      final body = await _attach(entry.body, path, attachments);
      final text = serializeEntry(
        Entry(
          date: entry.date,
          mood: entry.mood,
          favorite: entry.favorite,
          tags: entry.tags,
          people: entry.people,
          extra: entry.extra,
          raw: entry.raw,
          body: body,
        ),
      );
      // Nom imprévisible et création exclusive : ne jamais suivre un lien.
      final random = Random.secure().nextInt(1 << 32);
      final created = File(
        p.join(target.parent.path, '.${p.basename(target.path)}.$random.tmp'),
      )..createSync(exclusive: true);
      temp = created;
      await created.writeAsString(text, flush: true);
      // Aucun `await` entre cette vérification et le renommage.
      if (reserved == null && _changed(path, original!)) {
        throw FileSystemException('Fichier modifié pendant l\'écriture', path);
      }
      created.renameSync(target.path);
    } catch (_) {
      // Ne retirer que ce qu'on vient de créer.
      try {
        if (temp != null && temp.existsSync()) temp.deleteSync();
        if (reserved != null && reserved.lengthSync() == 0) {
          reserved.deleteSync();
        }
      } on FileSystemException {
        // Déjà disparu : c'est l'erreur d'origine qui compte.
      }
      rethrow;
    }
    return (path: path, conflict: conflict);
  }

  /// Cache les photos jointes à la galerie Android.
  void _hideFromGallery() {
    try {
      File(p.join(root.path, '.nomedia')).createSync(exclusive: true);
    } on FileSystemException {
      // Déjà là, ou impossible : l'enregistrement compte plus.
    }
  }

  /// Copie les pièces jointes et renvoie le texte suivi de leurs liens.
  Future<String> _attach(String body, String path, List<File> sources) async {
    if (sources.isEmpty) return body;
    _hideFromGallery();
    final dir = _folder(path)..createSync();
    final links = StringBuffer();
    for (final source in sources) {
      final ext = p.extension(source.path);
      final copy = _reserve(
        dir.path,
        p.basenameWithoutExtension(source.path),
        ext,
      );
      await source.copy(copy.path);
      final name = p.basename(copy.path);
      final label = name.replaceAllMapped(
        RegExp(r'[\\\[\]]'),
        (m) => '\\${m[0]}',
      );
      final bang = _images.contains(ext.toLowerCase()) ? '!' : '';
      links.writeln(
        '$bang[$label](${_encode(p.basename(dir.path))}/${_encode(name)})',
      );
    }
    if (body.isEmpty) return '$links';
    return '$body${body.endsWith('\n') ? '\n' : '\n\n'}$links';
  }

  /// Déplace l'entrée et ses pièces jointes dans `.corbeille/`, sans écraser.
  Future<void> delete(String path) async {
    final source = _file(path);
    if (!source.existsSync()) {
      throw FileSystemException('Entrée introuvable', source.path);
    }
    final trash = _makeDirs(p.join('.corbeille', p.dirname(path)));
    final target = _reserve(
      trash.path,
      p.basenameWithoutExtension(path),
      '.md',
      folder: true,
    );
    try {
      source.renameSync(target.path);
    } catch (_) {
      target.deleteSync();
      rethrow;
    }
    final folder = _folder(path);
    if (folder.existsSync()) {
      folder.renameSync('${p.withoutExtension(target.path)}${_suffix(path)}');
    }
  }
}
