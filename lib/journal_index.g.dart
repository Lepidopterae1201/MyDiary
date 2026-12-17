// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'journal_index.dart';

// ignore_for_file: type=lint
class $IndexedEntriesTable extends IndexedEntries
    with TableInfo<$IndexedEntriesTable, IndexedEntry> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $IndexedEntriesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _pathMeta = const VerificationMeta('path');
  @override
  late final GeneratedColumn<String> path = GeneratedColumn<String>(
    'path',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _mtimeMeta = const VerificationMeta('mtime');
  @override
  late final GeneratedColumn<int> mtime = GeneratedColumn<int>(
    'mtime',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sizeMeta = const VerificationMeta('size');
  @override
  late final GeneratedColumn<int> size = GeneratedColumn<int>(
    'size',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _dateMeta = const VerificationMeta('date');
  @override
  late final GeneratedColumn<String> date = GeneratedColumn<String>(
    'date',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _moodMeta = const VerificationMeta('mood');
  @override
  late final GeneratedColumn<int> mood = GeneratedColumn<int>(
    'mood',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  @override
  late final GeneratedColumnWithTypeConverter<List<String>, String> tags =
      GeneratedColumn<String>(
        'tags',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
      ).withConverter<List<String>>($IndexedEntriesTable.$convertertags);
  @override
  late final GeneratedColumnWithTypeConverter<List<String>, String> people =
      GeneratedColumn<String>(
        'people',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
      ).withConverter<List<String>>($IndexedEntriesTable.$converterpeople);
  static const VerificationMeta _excerptMeta = const VerificationMeta(
    'excerpt',
  );
  @override
  late final GeneratedColumn<String> excerpt = GeneratedColumn<String>(
    'excerpt',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _searchMeta = const VerificationMeta('search');
  @override
  late final GeneratedColumn<String> search = GeneratedColumn<String>(
    'search',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _favoriteMeta = const VerificationMeta(
    'favorite',
  );
  @override
  late final GeneratedColumn<bool> favorite = GeneratedColumn<bool>(
    'favorite',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("favorite" IN (0, 1))',
    ),
  );
  @override
  late final GeneratedColumnWithTypeConverter<Map<String, Object>, String>
  trackers = GeneratedColumn<String>(
    'trackers',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('{}'),
  ).withConverter<Map<String, Object>>($IndexedEntriesTable.$convertertrackers);
  @override
  List<GeneratedColumn> get $columns => [
    path,
    mtime,
    size,
    date,
    mood,
    tags,
    people,
    excerpt,
    search,
    favorite,
    trackers,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'indexed_entries';
  @override
  VerificationContext validateIntegrity(
    Insertable<IndexedEntry> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('path')) {
      context.handle(
        _pathMeta,
        path.isAcceptableOrUnknown(data['path']!, _pathMeta),
      );
    } else if (isInserting) {
      context.missing(_pathMeta);
    }
    if (data.containsKey('mtime')) {
      context.handle(
        _mtimeMeta,
        mtime.isAcceptableOrUnknown(data['mtime']!, _mtimeMeta),
      );
    } else if (isInserting) {
      context.missing(_mtimeMeta);
    }
    if (data.containsKey('size')) {
      context.handle(
        _sizeMeta,
        size.isAcceptableOrUnknown(data['size']!, _sizeMeta),
      );
    } else if (isInserting) {
      context.missing(_sizeMeta);
    }
    if (data.containsKey('date')) {
      context.handle(
        _dateMeta,
        date.isAcceptableOrUnknown(data['date']!, _dateMeta),
      );
    } else if (isInserting) {
      context.missing(_dateMeta);
    }
    if (data.containsKey('mood')) {
      context.handle(
        _moodMeta,
        mood.isAcceptableOrUnknown(data['mood']!, _moodMeta),
      );
    }
    if (data.containsKey('excerpt')) {
      context.handle(
        _excerptMeta,
        excerpt.isAcceptableOrUnknown(data['excerpt']!, _excerptMeta),
      );
    } else if (isInserting) {
      context.missing(_excerptMeta);
    }
    if (data.containsKey('search')) {
      context.handle(
        _searchMeta,
        search.isAcceptableOrUnknown(data['search']!, _searchMeta),
      );
    } else if (isInserting) {
      context.missing(_searchMeta);
    }
    if (data.containsKey('favorite')) {
      context.handle(
        _favoriteMeta,
        favorite.isAcceptableOrUnknown(data['favorite']!, _favoriteMeta),
      );
    } else if (isInserting) {
      context.missing(_favoriteMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {path};
  @override
  IndexedEntry map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return IndexedEntry(
      path: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}path'],
      )!,
      mtime: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}mtime'],
      )!,
      size: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}size'],
      )!,
      date: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}date'],
      )!,
      mood: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}mood'],
      ),
      tags: $IndexedEntriesTable.$convertertags.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}tags'],
        )!,
      ),
      people: $IndexedEntriesTable.$converterpeople.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}people'],
        )!,
      ),
      excerpt: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}excerpt'],
      )!,
      search: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}search'],
      )!,
      favorite: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}favorite'],
      )!,
      trackers: $IndexedEntriesTable.$convertertrackers.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}trackers'],
        )!,
      ),
    );
  }

  @override
  $IndexedEntriesTable createAlias(String alias) {
    return $IndexedEntriesTable(attachedDatabase, alias);
  }

  static TypeConverter<List<String>, String> $convertertags =
      const StringsConverter();
  static TypeConverter<List<String>, String> $converterpeople =
      const StringsConverter();
  static TypeConverter<Map<String, Object>, String> $convertertrackers =
      const TrackersConverter();
}

class IndexedEntry extends DataClass implements Insertable<IndexedEntry> {
  final String path;
  final int mtime;

  /// -1 si la lecture a échoué : le fichier sera relu.
  final int size;

  /// ISO 8601, avec le décalage d'origine s'il y en a un.
  final String date;
  final int? mood;
  final List<String> tags;
  final List<String> people;
  final String excerpt;

  /// Texte, étiquettes et personnes, passés par [normalize].
  final String search;
  final bool favorite;

  /// Valeurs des suivis : nombres ou textes.
  final Map<String, Object> trackers;
  const IndexedEntry({
    required this.path,
    required this.mtime,
    required this.size,
    required this.date,
    this.mood,
    required this.tags,
    required this.people,
    required this.excerpt,
    required this.search,
    required this.favorite,
    required this.trackers,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['path'] = Variable<String>(path);
    map['mtime'] = Variable<int>(mtime);
    map['size'] = Variable<int>(size);
    map['date'] = Variable<String>(date);
    if (!nullToAbsent || mood != null) {
      map['mood'] = Variable<int>(mood);
    }
    {
      map['tags'] = Variable<String>(
        $IndexedEntriesTable.$convertertags.toSql(tags),
      );
    }
    {
      map['people'] = Variable<String>(
        $IndexedEntriesTable.$converterpeople.toSql(people),
      );
    }
    map['excerpt'] = Variable<String>(excerpt);
    map['search'] = Variable<String>(search);
    map['favorite'] = Variable<bool>(favorite);
    {
      map['trackers'] = Variable<String>(
        $IndexedEntriesTable.$convertertrackers.toSql(trackers),
      );
    }
    return map;
  }

  IndexedEntriesCompanion toCompanion(bool nullToAbsent) {
    return IndexedEntriesCompanion(
      path: Value(path),
      mtime: Value(mtime),
      size: Value(size),
      date: Value(date),
      mood: mood == null && nullToAbsent ? const Value.absent() : Value(mood),
      tags: Value(tags),
      people: Value(people),
      excerpt: Value(excerpt),
      search: Value(search),
      favorite: Value(favorite),
      trackers: Value(trackers),
    );
  }

  factory IndexedEntry.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return IndexedEntry(
      path: serializer.fromJson<String>(json['path']),
      mtime: serializer.fromJson<int>(json['mtime']),
      size: serializer.fromJson<int>(json['size']),
      date: serializer.fromJson<String>(json['date']),
      mood: serializer.fromJson<int?>(json['mood']),
      tags: serializer.fromJson<List<String>>(json['tags']),
      people: serializer.fromJson<List<String>>(json['people']),
      excerpt: serializer.fromJson<String>(json['excerpt']),
      search: serializer.fromJson<String>(json['search']),
      favorite: serializer.fromJson<bool>(json['favorite']),
      trackers: serializer.fromJson<Map<String, Object>>(json['trackers']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'path': serializer.toJson<String>(path),
      'mtime': serializer.toJson<int>(mtime),
      'size': serializer.toJson<int>(size),
      'date': serializer.toJson<String>(date),
      'mood': serializer.toJson<int?>(mood),
      'tags': serializer.toJson<List<String>>(tags),
      'people': serializer.toJson<List<String>>(people),
      'excerpt': serializer.toJson<String>(excerpt),
      'search': serializer.toJson<String>(search),
      'favorite': serializer.toJson<bool>(favorite),
      'trackers': serializer.toJson<Map<String, Object>>(trackers),
    };
  }

  IndexedEntry copyWith({
    String? path,
    int? mtime,
    int? size,
    String? date,
    Value<int?> mood = const Value.absent(),
    List<String>? tags,
    List<String>? people,
    String? excerpt,
    String? search,
    bool? favorite,
    Map<String, Object>? trackers,
  }) => IndexedEntry(
    path: path ?? this.path,
    mtime: mtime ?? this.mtime,
    size: size ?? this.size,
    date: date ?? this.date,
    mood: mood.present ? mood.value : this.mood,
    tags: tags ?? this.tags,
    people: people ?? this.people,
    excerpt: excerpt ?? this.excerpt,
    search: search ?? this.search,
    favorite: favorite ?? this.favorite,
    trackers: trackers ?? this.trackers,
  );
  IndexedEntry copyWithCompanion(IndexedEntriesCompanion data) {
    return IndexedEntry(
      path: data.path.present ? data.path.value : this.path,
      mtime: data.mtime.present ? data.mtime.value : this.mtime,
      size: data.size.present ? data.size.value : this.size,
      date: data.date.present ? data.date.value : this.date,
      mood: data.mood.present ? data.mood.value : this.mood,
      tags: data.tags.present ? data.tags.value : this.tags,
      people: data.people.present ? data.people.value : this.people,
      excerpt: data.excerpt.present ? data.excerpt.value : this.excerpt,
      search: data.search.present ? data.search.value : this.search,
      favorite: data.favorite.present ? data.favorite.value : this.favorite,
      trackers: data.trackers.present ? data.trackers.value : this.trackers,
    );
  }

  @override
  String toString() {
    return (StringBuffer('IndexedEntry(')
          ..write('path: $path, ')
          ..write('mtime: $mtime, ')
          ..write('size: $size, ')
          ..write('date: $date, ')
          ..write('mood: $mood, ')
          ..write('tags: $tags, ')
          ..write('people: $people, ')
          ..write('excerpt: $excerpt, ')
          ..write('search: $search, ')
          ..write('favorite: $favorite, ')
          ..write('trackers: $trackers')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    path,
    mtime,
    size,
    date,
    mood,
    tags,
    people,
    excerpt,
    search,
    favorite,
    trackers,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is IndexedEntry &&
          other.path == this.path &&
          other.mtime == this.mtime &&
          other.size == this.size &&
          other.date == this.date &&
          other.mood == this.mood &&
          other.tags == this.tags &&
          other.people == this.people &&
          other.excerpt == this.excerpt &&
          other.search == this.search &&
          other.favorite == this.favorite &&
          other.trackers == this.trackers);
}

class IndexedEntriesCompanion extends UpdateCompanion<IndexedEntry> {
  final Value<String> path;
  final Value<int> mtime;
  final Value<int> size;
  final Value<String> date;
  final Value<int?> mood;
  final Value<List<String>> tags;
  final Value<List<String>> people;
  final Value<String> excerpt;
  final Value<String> search;
  final Value<bool> favorite;
  final Value<Map<String, Object>> trackers;
  final Value<int> rowid;
  const IndexedEntriesCompanion({
    this.path = const Value.absent(),
    this.mtime = const Value.absent(),
    this.size = const Value.absent(),
    this.date = const Value.absent(),
    this.mood = const Value.absent(),
    this.tags = const Value.absent(),
    this.people = const Value.absent(),
    this.excerpt = const Value.absent(),
    this.search = const Value.absent(),
    this.favorite = const Value.absent(),
    this.trackers = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  IndexedEntriesCompanion.insert({
    required String path,
    required int mtime,
    required int size,
    required String date,
    this.mood = const Value.absent(),
    required List<String> tags,
    required List<String> people,
    required String excerpt,
    required String search,
    required bool favorite,
    this.trackers = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : path = Value(path),
       mtime = Value(mtime),
       size = Value(size),
       date = Value(date),
       tags = Value(tags),
       people = Value(people),
       excerpt = Value(excerpt),
       search = Value(search),
       favorite = Value(favorite);
  static Insertable<IndexedEntry> custom({
    Expression<String>? path,
    Expression<int>? mtime,
    Expression<int>? size,
    Expression<String>? date,
    Expression<int>? mood,
    Expression<String>? tags,
    Expression<String>? people,
    Expression<String>? excerpt,
    Expression<String>? search,
    Expression<bool>? favorite,
    Expression<String>? trackers,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (path != null) 'path': path,
      if (mtime != null) 'mtime': mtime,
      if (size != null) 'size': size,
      if (date != null) 'date': date,
      if (mood != null) 'mood': mood,
      if (tags != null) 'tags': tags,
      if (people != null) 'people': people,
      if (excerpt != null) 'excerpt': excerpt,
      if (search != null) 'search': search,
      if (favorite != null) 'favorite': favorite,
      if (trackers != null) 'trackers': trackers,
      if (rowid != null) 'rowid': rowid,
    });
  }

  IndexedEntriesCompanion copyWith({
    Value<String>? path,
    Value<int>? mtime,
    Value<int>? size,
    Value<String>? date,
    Value<int?>? mood,
    Value<List<String>>? tags,
    Value<List<String>>? people,
    Value<String>? excerpt,
    Value<String>? search,
    Value<bool>? favorite,
    Value<Map<String, Object>>? trackers,
    Value<int>? rowid,
  }) {
    return IndexedEntriesCompanion(
      path: path ?? this.path,
      mtime: mtime ?? this.mtime,
      size: size ?? this.size,
      date: date ?? this.date,
      mood: mood ?? this.mood,
      tags: tags ?? this.tags,
      people: people ?? this.people,
      excerpt: excerpt ?? this.excerpt,
      search: search ?? this.search,
      favorite: favorite ?? this.favorite,
      trackers: trackers ?? this.trackers,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (path.present) {
      map['path'] = Variable<String>(path.value);
    }
    if (mtime.present) {
      map['mtime'] = Variable<int>(mtime.value);
    }
    if (size.present) {
      map['size'] = Variable<int>(size.value);
    }
    if (date.present) {
      map['date'] = Variable<String>(date.value);
    }
    if (mood.present) {
      map['mood'] = Variable<int>(mood.value);
    }
    if (tags.present) {
      map['tags'] = Variable<String>(
        $IndexedEntriesTable.$convertertags.toSql(tags.value),
      );
    }
    if (people.present) {
      map['people'] = Variable<String>(
        $IndexedEntriesTable.$converterpeople.toSql(people.value),
      );
    }
    if (excerpt.present) {
      map['excerpt'] = Variable<String>(excerpt.value);
    }
    if (search.present) {
      map['search'] = Variable<String>(search.value);
    }
    if (favorite.present) {
      map['favorite'] = Variable<bool>(favorite.value);
    }
    if (trackers.present) {
      map['trackers'] = Variable<String>(
        $IndexedEntriesTable.$convertertrackers.toSql(trackers.value),
      );
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('IndexedEntriesCompanion(')
          ..write('path: $path, ')
          ..write('mtime: $mtime, ')
          ..write('size: $size, ')
          ..write('date: $date, ')
          ..write('mood: $mood, ')
          ..write('tags: $tags, ')
          ..write('people: $people, ')
          ..write('excerpt: $excerpt, ')
          ..write('search: $search, ')
          ..write('favorite: $favorite, ')
          ..write('trackers: $trackers, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$JournalIndex extends GeneratedDatabase {
  _$JournalIndex(QueryExecutor e) : super(e);
  $JournalIndexManager get managers => $JournalIndexManager(this);
  late final $IndexedEntriesTable indexedEntries = $IndexedEntriesTable(this);
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [indexedEntries];
}

typedef $$IndexedEntriesTableCreateCompanionBuilder =
    IndexedEntriesCompanion Function({
      required String path,
      required int mtime,
      required int size,
      required String date,
      Value<int?> mood,
      required List<String> tags,
      required List<String> people,
      required String excerpt,
      required String search,
      required bool favorite,
      Value<Map<String, Object>> trackers,
      Value<int> rowid,
    });
typedef $$IndexedEntriesTableUpdateCompanionBuilder =
    IndexedEntriesCompanion Function({
      Value<String> path,
      Value<int> mtime,
      Value<int> size,
      Value<String> date,
      Value<int?> mood,
      Value<List<String>> tags,
      Value<List<String>> people,
      Value<String> excerpt,
      Value<String> search,
      Value<bool> favorite,
      Value<Map<String, Object>> trackers,
      Value<int> rowid,
    });

class $$IndexedEntriesTableFilterComposer
    extends Composer<_$JournalIndex, $IndexedEntriesTable> {
  $$IndexedEntriesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get path => $composableBuilder(
    column: $table.path,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get mtime => $composableBuilder(
    column: $table.mtime,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get size => $composableBuilder(
    column: $table.size,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get date => $composableBuilder(
    column: $table.date,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get mood => $composableBuilder(
    column: $table.mood,
    builder: (column) => ColumnFilters(column),
  );

  ColumnWithTypeConverterFilters<List<String>, List<String>, String> get tags =>
      $composableBuilder(
        column: $table.tags,
        builder: (column) => ColumnWithTypeConverterFilters(column),
      );

  ColumnWithTypeConverterFilters<List<String>, List<String>, String>
  get people => $composableBuilder(
    column: $table.people,
    builder: (column) => ColumnWithTypeConverterFilters(column),
  );

  ColumnFilters<String> get excerpt => $composableBuilder(
    column: $table.excerpt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get search => $composableBuilder(
    column: $table.search,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get favorite => $composableBuilder(
    column: $table.favorite,
    builder: (column) => ColumnFilters(column),
  );

  ColumnWithTypeConverterFilters<
    Map<String, Object>,
    Map<String, Object>,
    String
  >
  get trackers => $composableBuilder(
    column: $table.trackers,
    builder: (column) => ColumnWithTypeConverterFilters(column),
  );
}

class $$IndexedEntriesTableOrderingComposer
    extends Composer<_$JournalIndex, $IndexedEntriesTable> {
  $$IndexedEntriesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get path => $composableBuilder(
    column: $table.path,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get mtime => $composableBuilder(
    column: $table.mtime,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get size => $composableBuilder(
    column: $table.size,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get date => $composableBuilder(
    column: $table.date,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get mood => $composableBuilder(
    column: $table.mood,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get tags => $composableBuilder(
    column: $table.tags,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get people => $composableBuilder(
    column: $table.people,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get excerpt => $composableBuilder(
    column: $table.excerpt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get search => $composableBuilder(
    column: $table.search,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get favorite => $composableBuilder(
    column: $table.favorite,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get trackers => $composableBuilder(
    column: $table.trackers,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$IndexedEntriesTableAnnotationComposer
    extends Composer<_$JournalIndex, $IndexedEntriesTable> {
  $$IndexedEntriesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get path =>
      $composableBuilder(column: $table.path, builder: (column) => column);

  GeneratedColumn<int> get mtime =>
      $composableBuilder(column: $table.mtime, builder: (column) => column);

  GeneratedColumn<int> get size =>
      $composableBuilder(column: $table.size, builder: (column) => column);

  GeneratedColumn<String> get date =>
      $composableBuilder(column: $table.date, builder: (column) => column);

  GeneratedColumn<int> get mood =>
      $composableBuilder(column: $table.mood, builder: (column) => column);

  GeneratedColumnWithTypeConverter<List<String>, String> get tags =>
      $composableBuilder(column: $table.tags, builder: (column) => column);

  GeneratedColumnWithTypeConverter<List<String>, String> get people =>
      $composableBuilder(column: $table.people, builder: (column) => column);

  GeneratedColumn<String> get excerpt =>
      $composableBuilder(column: $table.excerpt, builder: (column) => column);

  GeneratedColumn<String> get search =>
      $composableBuilder(column: $table.search, builder: (column) => column);

  GeneratedColumn<bool> get favorite =>
      $composableBuilder(column: $table.favorite, builder: (column) => column);

  GeneratedColumnWithTypeConverter<Map<String, Object>, String> get trackers =>
      $composableBuilder(column: $table.trackers, builder: (column) => column);
}

class $$IndexedEntriesTableTableManager
    extends
        RootTableManager<
          _$JournalIndex,
          $IndexedEntriesTable,
          IndexedEntry,
          $$IndexedEntriesTableFilterComposer,
          $$IndexedEntriesTableOrderingComposer,
          $$IndexedEntriesTableAnnotationComposer,
          $$IndexedEntriesTableCreateCompanionBuilder,
          $$IndexedEntriesTableUpdateCompanionBuilder,
          (
            IndexedEntry,
            BaseReferences<_$JournalIndex, $IndexedEntriesTable, IndexedEntry>,
          ),
          IndexedEntry,
          PrefetchHooks Function()
        > {
  $$IndexedEntriesTableTableManager(
    _$JournalIndex db,
    $IndexedEntriesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$IndexedEntriesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$IndexedEntriesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$IndexedEntriesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> path = const Value.absent(),
                Value<int> mtime = const Value.absent(),
                Value<int> size = const Value.absent(),
                Value<String> date = const Value.absent(),
                Value<int?> mood = const Value.absent(),
                Value<List<String>> tags = const Value.absent(),
                Value<List<String>> people = const Value.absent(),
                Value<String> excerpt = const Value.absent(),
                Value<String> search = const Value.absent(),
                Value<bool> favorite = const Value.absent(),
                Value<Map<String, Object>> trackers = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => IndexedEntriesCompanion(
                path: path,
                mtime: mtime,
                size: size,
                date: date,
                mood: mood,
                tags: tags,
                people: people,
                excerpt: excerpt,
                search: search,
                favorite: favorite,
                trackers: trackers,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String path,
                required int mtime,
                required int size,
                required String date,
                Value<int?> mood = const Value.absent(),
                required List<String> tags,
                required List<String> people,
                required String excerpt,
                required String search,
                required bool favorite,
                Value<Map<String, Object>> trackers = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => IndexedEntriesCompanion.insert(
                path: path,
                mtime: mtime,
                size: size,
                date: date,
                mood: mood,
                tags: tags,
                people: people,
                excerpt: excerpt,
                search: search,
                favorite: favorite,
                trackers: trackers,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$IndexedEntriesTable, IndexedEntry>(table),
                  BaseReferences<
                    _$JournalIndex,
                    $IndexedEntriesTable,
                    IndexedEntry
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$IndexedEntriesTableProcessedTableManager =
    ProcessedTableManager<
      _$JournalIndex,
      $IndexedEntriesTable,
      IndexedEntry,
      $$IndexedEntriesTableFilterComposer,
      $$IndexedEntriesTableOrderingComposer,
      $$IndexedEntriesTableAnnotationComposer,
      $$IndexedEntriesTableCreateCompanionBuilder,
      $$IndexedEntriesTableUpdateCompanionBuilder,
      (
        IndexedEntry,
        BaseReferences<_$JournalIndex, $IndexedEntriesTable, IndexedEntry>,
      ),
      IndexedEntry,
      PrefetchHooks Function()
    >;

class $JournalIndexManager {
  final _$JournalIndex _db;
  $JournalIndexManager(this._db);
  $$IndexedEntriesTableTableManager get indexedEntries =>
      $$IndexedEntriesTableTableManager(_db, _db.indexedEntries);
}
