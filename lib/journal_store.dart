import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;

import 'entry.dart';

typedef SaveResult = ({String path, bool conflict});

/// [original] peut ne plus exister.
typedef Conflict = ({String original, String copy});

enum Keep { original, copy, both }

/// Un des fichiers n'est plus celui que l'auteur a vu.
class ConflictChanged implements Exception {}

final _conflictName = RegExp(
  r'^(.*?[^/])(?:\.sync-conflict-\d{8}-\d{6}-[A-Z0-9]+)+\.md$',
);

/// L'entrée dont [path] est une version Syncthing en conflit, sinon `null`.
String? conflictOriginal(String path) {
  final match = _conflictName.firstMatch(path);
  return match == null ? null : '${match[1]}.md';
}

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

/// Seul code qui écrit dans le journal, réglages compris (JournalSettings passe
/// par [writeText] et [trash]). Les chemins sont relatifs à [root].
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

  Iterable<String> listEntries() =>
      _markdown().where((path) => conflictOriginal(path) == null);

  List<Conflict> listConflicts() => [
    for (final copy in _markdown())
      if (conflictOriginal(copy) case final original?)
        (original: original, copy: copy),
  ];

  List<String> _markdown() {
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
      // En `/` partout : listEntries et l'index les écrivent ainsi.
      path = p.posix.normalize('$folder/${p.basename(reserved.path)}');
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
          trackers: entry.trackers,
          extra: entry.extra,
          raw: entry.raw,
          body: body,
        ),
      );
      final created = temp = _temp(target);
      await created.writeAsString(text, flush: true);
      // Aucun `await` entre cette vérification et le renommage.
      if (reserved == null && _changed(path, original!)) {
        throw FileSystemException('Fichier modifié pendant l\'écriture', path);
      }
      created.renameSync(target.path);
    } catch (_) {
      _discard(temp, reserved);
      rethrow;
    }
    return (path: path, conflict: conflict);
  }

  /// Nom imprévisible et création exclusive : ne jamais suivre un lien.
  File _temp(File target) {
    final random = Random.secure().nextInt(1 << 32);
    return File(
      p.join(target.parent.path, '.${p.basename(target.path)}.$random.tmp'),
    )..createSync(exclusive: true);
  }

  /// Après un échec : ne retirer que ce qu'on vient de créer.
  void _discard(File? temp, File? reserved) {
    try {
      if (temp != null && temp.existsSync()) temp.deleteSync();
      if (reserved != null && reserved.lengthSync() == 0) {
        reserved.deleteSync();
      }
    } on FileSystemException {
      // Déjà disparu : c'est l'erreur d'origine qui compte.
    }
  }

  /// Écrit [text] d'un bloc dans [path]. Avec [create], ne remplace jamais un
  /// fichier existant. Réservé à `.mydiary/` : une entrée passe par [save].
  void writeText(String path, String text, {bool create = false}) {
    _checkRoot();
    _makeDirs(p.dirname(path));
    final target = _file(path);
    if (create) target.createSync(exclusive: true);
    File? temp;
    try {
      temp = _temp(target)..writeAsStringSync(text, flush: true);
      temp.renameSync(target.path);
    } catch (_) {
      _discard(temp, create ? target : null);
      rethrow;
    }
  }

  /// Déplace le seul fichier [path] dans `.corbeille/`, sans écraser.
  void trash(String path) {
    _checkRoot();
    _trash(path);
  }

  /// Empêche Syncthing de transporter les fichiers temporaires. Un
  /// `.stignore` existant n'est jamais modifié.
  void createStignore() {
    final file = File(p.join(root.path, '.stignore'));
    try {
      file.createSync(exclusive: true);
    } on FileSystemException {
      return; // Déjà là, ou impossible : le journal s'ouvre quand même.
    }
    try {
      file.writeAsStringSync('(?d)*.tmp\n', flush: true);
    } on FileSystemException {
      // Resté vide, il ne serait plus jamais complété.
      _discard(null, file);
    }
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
  /// S'il reste une version en conflit ou une entrée voisine qui les désigne,
  /// les pièces jointes sont copiées.
  Future<void> delete(String path) async {
    final shared = _sharesFolder(path);
    final target = _trash(path);
    final folder = _folder(path);
    if (folder.existsSync()) {
      final trashed = '${p.withoutExtension(target.path)}${_suffix(path)}';
      if (!shared) {
        folder.renameSync(trashed);
      } else if (_isRealDir(folder)) {
        _copyFolder(folder, Directory(trashed));
      }
    }
  }

  bool _sharesFolder(String path) {
    final parent = _file(path).parent;
    if (!parent.existsSync()) return false;
    final name = p.basename(path);
    final links = _linksTo(p.basename(_folder(path).path));
    return parent.listSync().whereType<File>().any((f) {
      final other = p.basename(f.path);
      if (conflictOriginal(other) == name) return true;
      if (other == name || other.startsWith('.') || !other.endsWith('.md')) {
        return false;
      }
      try {
        return links.hasMatch(f.readAsStringSync());
      } on FileSystemException {
        return true; // Illisible : dans le doute, les photos restent.
      }
    });
  }

  /// Déplace le seul fichier [path] dans `.corbeille/` et le renvoie.
  File _trash(String path) {
    final source = _file(path);
    if (!source.existsSync()) {
      throw FileSystemException('Entrée introuvable', source.path);
    }
    final target = _reserveTrash(path);
    try {
      source.renameSync(target.path);
    } catch (_) {
      target.deleteSync();
      rethrow;
    }
    return target;
  }

  File _reserveTrash(String path) => _reserve(
    _makeDirs(p.join('.corbeille', p.dirname(path))).path,
    p.basenameWithoutExtension(path),
    p.extension(path),
    folder: true,
  );

  /// Faux pour un lien : le copier ferait entrer sa cible dans le journal.
  static bool _isRealDir(Directory dir) =>
      FileSystemEntity.typeSync(dir.path, followLinks: false) ==
      FileSystemEntityType.directory;

  /// [to] doit être un nom libre : la copie y remplacerait les homonymes.
  void _copyFolder(Directory from, Directory to) {
    to.createSync();
    for (final item in from.listSync(followLinks: false)) {
      final name = p.basename(item.path);
      // Fichiers cachés : temporaires de Syncthing ou de l'appli.
      if (name.startsWith('.')) continue;
      final path = p.join(to.path, name);
      if (item is File) item.copySync(path);
      if (item is Directory) _copyFolder(item, Directory(path));
    }
  }

  /// Rien n'est effacé : la version écartée va dans `.corbeille/`, et les
  /// pièces jointes restent en place. Si l'original n'existe plus
  /// ([seenOriginal] nul), [Keep.original] écarte la copie, les autres choix
  /// lui donnent le nom de l'original.
  // Tout est synchrone : rien ne s'intercale entre la vérification et l'action.
  Future<void> resolve(
    Conflict c,
    Keep keep, {
    String? seenOriginal,
    required String seenCopy,
  }) async {
    _checkRoot();
    // Un lien pendant prend le nom : Windows créerait sa cible au lieu de
    // refuser la réservation.
    final originalChanged = seenOriginal == null
        ? FileSystemEntity.typeSync(
                _file(c.original).path,
                followLinks: false,
              ) !=
              FileSystemEntityType.notFound
        : _changed(c.original, seenOriginal);
    if (originalChanged || _changed(c.copy, seenCopy)) throw ConflictChanged();

    if (keep == Keep.original) {
      _trash(c.copy);
    } else if (seenOriginal == null) {
      _takeName(c);
    } else if (keep == Keep.copy) {
      _replaceOriginal(c);
    } else {
      _keepBoth(c, seenCopy);
    }
  }

  /// L'original est copié en corbeille puis remplacé d'un seul renommage :
  /// interrompu, les deux textes restent en place.
  void _replaceOriginal(Conflict c) {
    // Lire un lien copierait sa cible dans la corbeille, donc dans le journal.
    if (FileSystemEntity.isLinkSync(_file(c.original).path)) {
      throw FileSystemException('L\'entrée est un lien', c.original);
    }
    final trashed = _reserveTrash(c.original);
    try {
      // Sur disque avant que le renommage ne remplace l'original.
      trashed.writeAsBytesSync(
        _file(c.original).readAsBytesSync(),
        flush: true,
      );
      _file(c.copy).renameSync(_file(c.original).path);
    } catch (_) {
      trashed.deleteSync();
      rethrow;
    }
  }

  /// La copie prend le nom libre de l'original, réservé pour ne pas remplacer
  /// un fichier que Syncthing viendrait d'apporter.
  void _takeName(Conflict c) {
    final target = _file(c.original);
    try {
      target.createSync(exclusive: true);
    } on PathExistsException {
      throw ConflictChanged();
    }
    try {
      _file(c.copy).renameSync(target.path);
    } catch (_) {
      _discard(null, target);
      rethrow;
    }
  }

  /// La copie devient une entrée avec ses propres pièces jointes. Elle n'est
  /// écartée qu'une fois la nouvelle entrée écrite.
  void _keepBoth(Conflict c, String seen) {
    var text = seen;
    final parent = p.dirname(c.original);
    final reserved = _reserve(
      p.join(root.path, parent),
      p.basenameWithoutExtension(c.original),
      '.md',
      folder: true,
    );
    File? temp;
    try {
      final path = p.posix.normalize(
        p.posix.join(parent, p.basename(reserved.path)),
      );
      final from = _folder(c.original);
      if (_isRealDir(from)) {
        final to = _folder(path);
        _hideFromGallery();
        _copyFolder(from, to);
        text = _relink(text, p.basename(from.path), p.basename(to.path));
      }
      temp = _temp(reserved)..writeAsStringSync(text, flush: true);
      temp.renameSync(reserved.path);
    } catch (_) {
      _discard(temp, reserved);
      rethrow;
    }
    // Changée pendant la copie des photos : elle reste dans les conflits.
    if (!_changed(c.copy, seen)) _trash(c.copy);
  }

  /// Change le dossier des liens Markdown, encodés ou écrits à la main.
  String _relink(String text, String from, String to) {
    return text.replaceAllMapped(
      _linksTo(from),
      (m) => '${m[1]}${m[2]}${_encode(to)}/',
    );
  }

  /// Les liens Markdown vers le dossier [folder].
  RegExp _linksTo(String folder) {
    final names = {_encode(folder), Uri.encodeFull(folder), folder};
    return RegExp(
      '(\\]\\(|\\]:)(\\s*<?(?:\\./)?)'
      '(?:${names.map(RegExp.escape).join('|')})/',
    );
  }
}
