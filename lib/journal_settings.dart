import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import 'backup.dart';
import 'journal_store.dart';

enum TrackerType { number, text }

class Tracker {
  Tracker({required this.name, required this.type, this.unit});

  String name;
  TrackerType type;
  String? unit;
}

class JournalConfig {
  JournalConfig({List<Tracker>? trackers, this.defaultTemplate})
    : trackers = trackers ?? [];

  List<Tracker> trackers;

  /// `null` : aucun.
  String? defaultTemplate;
}

const builtInTemplates = {
  'Le soir': '''
## Aujourd'hui
Qu'est-ce qui s'est passé ?

## Ce qui m'a fait du bien

## Ce qui m'a pesé

## Demain
''',
  'Trois bonnes choses': '''
Trois choses, même petites, qui se sont bien passées :
1.
2.
3.

Pourquoi la première ?
''',
  'Idées': '''
- Un moment que je veux garder
- Quelqu'un à qui j'ai pensé
- Une chose que j'ai apprise
- Ce que je n'ai dit à personne
''',
  'La semaine': '''
## Le meilleur moment

## Ce qui a avancé

## Ce que je veux changer
''',
};

/// Message pour l'auteur, ou `null` si [name] est valide sur les trois systèmes.
String? templateNameError(String name) {
  if (name.trim().isEmpty) return 'Donnez un nom au modèle.';
  if (name.startsWith('.')) return 'Le nom ne peut pas commencer par un point.';
  if (name.contains('/') || name.contains(r'\') || windowsBad.hasMatch(name)) {
    return 'Ce nom n\'est pas utilisable comme nom de fichier.';
  }
  return null;
}

const _dir = '.mydiary';
const _config = '$_dir/journal.yaml';
const _models = '$_dir/modeles';
final _configCopy = RegExp(
  r'^journal(\.sync-conflict-\d{8}-\d{6}-[A-Z0-9]+)+\.yaml$',
);
const _types = {'nombre': TrackerType.number, 'texte': TrackerType.text};

/// Réglages du journal, dans `.mydiary/`. Les liens ne sont jamais suivis.
class JournalSettings {
  JournalSettings(this.root) : _store = JournalStore(root);

  final Directory root;
  final JournalStore _store;

  String _full(String path) => p.join(root.path, path);

  FileSystemEntityType _type(String path) =>
      FileSystemEntity.typeSync(_full(path), followLinks: false);

  /// Avant d'écrire : un dossier lié enverrait les fichiers hors du journal.
  void _checkWrite() {
    if (!root.existsSync()) {
      throw FileSystemException('Dossier du journal introuvable', root.path);
    }
    for (final path in [_dir, _models]) {
      if (![
        FileSystemEntityType.directory,
        FileSystemEntityType.notFound,
      ].contains(_type(path))) {
        throw FileSystemException('Ce n\'est pas un dossier', _full(path));
      }
    }
  }

  /// `FormatException` si le fichier principal est illisible.
  JournalConfig read() => _load().config;

  /// [merged] : les copies en conflit lues, à écarter après écriture.
  ({JournalConfig config, List<String> merged}) _load() {
    var config = JournalConfig(defaultTemplate: 'Le soir');
    final merged = <String>[];
    if (_type(_dir) == FileSystemEntityType.notFound) {
      return (config: config, merged: merged);
    }
    if (_type(_dir) != FileSystemEntityType.directory) {
      throw const FormatException('$_dir n\'est pas un dossier');
    }
    if (_type(_config) != FileSystemEntityType.notFound) {
      config = _parse(_config);
    }
    final copies = [
      for (final item in Directory(_full(_dir)).listSync(followLinks: false))
        if (item is File && _configCopy.hasMatch(p.basename(item.path)))
          '$_dir/${p.basename(item.path)}',
    ]..sort();
    final names = {for (final t in config.trackers) t.name};
    for (final copy in copies) {
      try {
        for (final tracker in _parse(copy).trackers) {
          if (names.add(tracker.name)) config.trackers.add(tracker);
        }
        merged.add(copy);
      } on FormatException {
        // Illisible : laissée en place.
      }
    }
    return (config: config, merged: merged);
  }

  /// Une clé ou un type inconnu rend le fichier illisible : le réécrire le
  /// perdrait.
  JournalConfig _parse(String path) {
    if (_type(path) != FileSystemEntityType.file) {
      throw FormatException('Fichier illisible : $path');
    }
    try {
      final map = loadYaml(File(_full(path)).readAsStringSync()) as Map? ?? {};
      _only(map, const ['suivis', 'modele']);
      final model = map.containsKey('modele')
          ? map['modele'] as String? ?? ''
          : 'Le soir';
      return JournalConfig(
        defaultTemplate: model.isEmpty ? null : model,
        trackers: [
          for (final item in map['suivis'] as List? ?? const [])
            _tracker(item as Map),
        ],
      );
    } on FormatException {
      rethrow;
    } catch (e) {
      throw FormatException('Fichier illisible : $path ($e)');
    }
  }

  static void _only(Map map, List<String> keys) {
    if (!map.keys.every(keys.contains)) {
      throw const FormatException('Clé inconnue dans journal.yaml');
    }
  }

  static Tracker _tracker(Map map) {
    _only(map, const ['nom', 'type', 'unite']);
    return Tracker(
      name: map['nom'] as String,
      type: _types[map['type']]!,
      unit: map['unite'] as String?,
    );
  }

  void update(JournalConfig Function(JournalConfig) change) {
    _checkWrite();
    final loaded = _load();
    final config = change(loaded.config);
    final out = StringBuffer(
      config.trackers.isEmpty ? 'suivis: []\n' : 'suivis:\n',
    );
    for (final t in config.trackers) {
      final type = t.type == TrackerType.number ? 'nombre' : 'texte';
      final unit = t.unit == null ? '' : ', unite: ${jsonEncode(t.unit)}';
      out.writeln('  - {nom: ${jsonEncode(t.name)}, type: $type$unit}');
    }
    out.writeln('modele: ${jsonEncode(config.defaultTemplate ?? '')}');
    _store.writeText(_config, '$out');
    loaded.merged.forEach(_store.trash);
  }

  /// Nom → texte. Les fichiers cachés, liés ou illisibles sont ignorés.
  Map<String, String> templates() {
    if (_type(_dir) == FileSystemEntityType.notFound ||
        _type(_models) == FileSystemEntityType.notFound) {
      return {...builtInTemplates};
    }
    if (_type(_dir) != FileSystemEntityType.directory ||
        _type(_models) != FileSystemEntityType.directory) {
      return {};
    }
    final files =
        Directory(_full(_models))
            .listSync(followLinks: false)
            .whereType<File>()
            .toList()
          ..sort((a, b) => a.path.compareTo(b.path));
    final found = <String, String>{};
    for (final file in files) {
      final name = p.basename(file.path);
      if (name.startsWith('.') || !name.endsWith('.md')) continue;
      try {
        found[p.basenameWithoutExtension(name)] = file.readAsStringSync();
      } on FileSystemException {
        // Illisible : laissé en place.
      }
    }
    return found;
  }

  static String _model(String name) => '$_models/$name.md';

  /// À la première modification, les modèles fournis deviennent des fichiers :
  /// en modifier un ne fait pas disparaître les autres.
  void _writeBuiltIns() {
    if (_type(_models) != FileSystemEntityType.notFound) return;
    for (final MapEntry(:key, :value) in builtInTemplates.entries) {
      _store.writeText(_model(key), value, create: true);
    }
  }

  /// Un nom inconnu doit être valide : il ne sort jamais de `modeles/`.
  void _checkName(String name) {
    if (templates().containsKey(name)) return;
    final error = templateNameError(name);
    if (error != null) throw FileSystemException(error, name);
  }

  /// Avec [create], refuse un nom déjà pris, à la casse près.
  void saveTemplate(String name, String text, {required bool create}) {
    _checkWrite();
    _checkName(name);
    final lower = name.toLowerCase();
    if (create && templates().keys.any((n) => n.toLowerCase() == lower)) {
      throw FileSystemException('Ce modèle existe déjà', name);
    }
    _writeBuiltIns();
    _store.writeText(_model(name), text, create: create);
  }

  /// Le modèle va dans `.corbeille/`.
  void deleteTemplate(String name) {
    _checkWrite();
    _checkName(name);
    _writeBuiltIns();
    _store.trash(_model(name));
  }
}
