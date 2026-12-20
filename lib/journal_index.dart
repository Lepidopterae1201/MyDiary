import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'entry.dart';
import 'journal_store.dart';
import 'search.dart';

part 'journal_index.g.dart';

const unreadableExcerpt = '(fichier illisible)';

class StringsConverter extends TypeConverter<List<String>, String> {
  const StringsConverter();

  @override
  List<String> fromSql(String fromDb) =>
      List<String>.from(jsonDecode(fromDb) as List);

  @override
  String toSql(List<String> value) => jsonEncode(value);
}

class TrackersConverter extends TypeConverter<Map<String, Object>, String> {
  const TrackersConverter();

  @override
  Map<String, Object> fromSql(String fromDb) =>
      Map<String, Object>.from(jsonDecode(fromDb) as Map);

  @override
  String toSql(Map<String, Object> value) => jsonEncode(value);
}

@DataClassName('IndexedEntry')
class IndexedEntries extends Table {
  TextColumn get path => text()();
  IntColumn get mtime => integer()();

  /// -1 si la lecture a échoué : le fichier sera relu.
  IntColumn get size => integer()();

  /// ISO 8601, avec le décalage d'origine s'il y en a un.
  TextColumn get date => text()();
  IntColumn get mood => integer().nullable()();
  TextColumn get tags => text().map(const StringsConverter())();
  TextColumn get people => text().map(const StringsConverter())();
  TextColumn get excerpt => text()();

  /// Texte, étiquettes et personnes, passés par [normalize].
  TextColumn get search => text()();
  BoolColumn get favorite => boolean()();

  /// Valeurs des suivis : nombres ou textes.
  TextColumn get trackers =>
      text().map(const TrackersConverter()).withDefault(const Constant('{}'))();

  @override
  Set<Column> get primaryKey => {path};
}

/// Copie reconstructible des fichiers du journal, qui restent la référence.
@DriftDatabase(tables: [IndexedEntries])
class JournalIndex extends _$JournalIndex {
  JournalIndex([QueryExecutor? e])
    : super(
        e ??
            driftDatabase(
              name: 'journal_index',
              native: const DriftNativeOptions(
                databaseDirectory: getApplicationSupportDirectory,
              ),
            ),
      );

  @override
  int get schemaVersion => 3;

  /// L'index se reconstruit : au changement de schéma, la table repart vide.
  @override
  MigrationStrategy get migration => MigrationStrategy(
    onUpgrade: (m, from, to) async {
      await m.deleteTable(indexedEntries.actualTableName);
      await m.createTable(indexedEntries);
    },
  );

  Future<void> _last = Future.value();

  /// Ne relit que les fichiers dont `mtime` ou la taille a changé.
  /// Une synchro à la fois : une ancienne écraserait le travail d'une récente.
  Future<void> sync(JournalStore store) {
    final next = _last.then((_) => _sync(store));
    // La suivante s'exécute même si celle-ci échoue.
    _last = next.then((_) {}, onError: (_) {});
    return next;
  }

  Future<void> _sync(JournalStore store) async {
    // Lève si le dossier est absent ou le listage incomplet, avant tout retrait.
    final listed = store.listEntries().toSet();
    final known = {
      for (final row in await select(indexedEntries).get()) row.path: row,
    };
    final changed = <IndexedEntry>[];
    for (final path in listed) {
      final stat = File(p.join(store.root.path, path)).statSync();
      // Disparu depuis le listage : sa ligne sera retirée la prochaine fois.
      if (stat.type == FileSystemEntityType.notFound) continue;
      final mtime = stat.modified.millisecondsSinceEpoch;
      final old = known[path];
      if (old != null && old.mtime == mtime && old.size == stat.size) continue;
      var size = stat.size;
      Entry? entry;
      try {
        entry = parseEntry(await store.read(path));
      } on FileSystemException {
        size = -1;
      }
      final date = entry?.date ?? '';
      changed.add(
        IndexedEntry(
          path: path,
          mtime: mtime,
          size: size,
          date: date.isNotEmpty ? date : _fallbackDate(path, stat.modified),
          mood: entry?.mood,
          tags: entry?.tags ?? [],
          people: entry?.people ?? [],
          excerpt: entry == null
              ? unreadableExcerpt
              // Par runes : ne pas couper un emoji en deux.
              : String.fromCharCodes(entry.body.trim().runes.take(200)),
          search: entry == null
              ? ''
              : normalize(
                  [entry.body, ...entry.tags, ...entry.people].join('\n'),
                ),
          favorite: entry?.favorite ?? false,
          trackers: entry?.trackers ?? {},
        ),
      );
    }
    // Le dossier a pu disparaître pendant les lectures.
    if (!store.root.existsSync()) {
      throw FileSystemException(
        'Dossier du journal introuvable',
        store.root.path,
      );
    }
    await batch((b) {
      // Remplace la ligne entière : un upsert garderait une humeur retirée.
      b.insertAll(indexedEntries, changed, mode: InsertMode.insertOrReplace);
      for (final path in known.keys.toSet().difference(listed)) {
        b.deleteWhere(indexedEntries, (t) => t.path.equals(path));
      }
    });
  }

  /// Lecture unique, sans ordre.
  Future<List<IndexedEntry>> entries() => select(indexedEntries).get();

  /// Date décroissante. Triée ici : les décalages horaires diffèrent, et
  /// SQLite ne lit pas toutes les formes ISO 8601 que Dart accepte.
  Stream<List<IndexedEntry>> watchEntries() =>
      select(indexedEntries).watch().map(
        (rows) => rows
          ..sort((a, b) {
            final byDate = DateTime.parse(b.date)
                .compareTo(DateTime.parse(a.date));
            return byDate != 0 ? byDate : b.path.compareTo(a.path);
          }),
      );
}

/// Date tirée du nom `aaaa-mm-jj[-hhmmss]`, sinon de la modification.
String _fallbackDate(String path, DateTime modified) {
  final m = RegExp(r'^(\d{4}-\d{2}-\d{2})(?:-(\d{2})(\d{2})(\d{2}))?')
      .firstMatch(p.basename(path));
  if (m != null) {
    final text = m[2] == null ? m[1]! : '${m[1]}T${m[2]}:${m[3]}:${m[4]}';
    final date = DateTime.tryParse(text)?.toIso8601String();
    // DateTime reporte les débordements (mois 13) au lieu de les refuser.
    if (date != null && date.startsWith(text)) return date;
  }
  return modified.toIso8601String();
}
