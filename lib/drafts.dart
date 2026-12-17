import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'entry.dart';

class Draft {
  Draft(
    this.entry, {
    this.path,
    this.original,
    List<String>? attachments,
    this.template,
  }) : attachments = attachments ?? [];

  Entry entry;

  /// Entrée en cours de modification ; `null` pour une nouvelle.
  String? path;

  /// Texte du fichier à l'ouverture, pour détecter les conflits.
  String? original;

  /// Chemins des fichiers à joindre.
  List<String> attachments;

  /// Texte du modèle inséré, ou `null`.
  String? template;
}

/// L'unique brouillon. Une seule instance par fichier : elle ordonne les accès.
class Drafts {
  Drafts(this.file);

  final File file;

  Future<void> _last = Future.value();

  /// Exécute après les opérations déjà demandées, même si elles ont échoué.
  Future<T> _queue<T>(Future<T> Function() action) {
    final result = _last.then((_) => action());
    _last = result.then((_) {}, onError: (_) {});
    return result;
  }

  Future<void> write(Draft d) {
    final e = d.entry;
    // Encodé tout de suite : l'éditeur peut modifier [d] avant l'écriture.
    final text = jsonEncode({
      'date': e.date,
      'mood': e.mood,
      'favorite': e.favorite,
      'tags': e.tags,
      'people': e.people,
      'body': e.body,
      'extra': e.extra,
      'trackers': e.trackers,
      'raw': e.raw,
      'path': d.path,
      'original': d.original,
      'attachments': d.attachments,
      'template': d.template,
    });
    return _queue(() async {
      final random = Random.secure().nextInt(1 << 32);
      final temp = File('${file.path}.$random.tmp');
      try {
        await temp.create(recursive: true, exclusive: true);
        await temp.writeAsString(text, flush: true);
        await temp.rename(file.path);
      } catch (_) {
        if (temp.existsSync()) temp.deleteSync();
        rethrow;
      }
    });
  }

  /// `null` s'il n'y a pas de brouillon, ou s'il est illisible : il est alors
  /// renommé en `.illisible` pour que l'écriture suivante ne le détruise pas.
  Future<Draft?> read() => _queue(() async {
    if (!file.existsSync()) return null;
    try {
      final json =
          jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      final extra = json['extra'] as Map<String, dynamic>;
      var trackers = json['trackers'] as Map?;
      // Avant les suivis, `suivis` restait dans `extra` : écrit deux fois, il
      // rendrait l'entrée illisible.
      final old = extra['suivis'];
      if (trackers == null &&
          old is Map &&
          old.values.every((v) => v is num || v is String)) {
        trackers = old;
        extra.remove('suivis');
      }
      return Draft(
        Entry(
          date: json['date'] as String,
          mood: json['mood'] as int?,
          // Absent des brouillons de l'étape 1.
          favorite: json['favorite'] as bool? ?? false,
          tags: List<String>.from(json['tags'] as List),
          people: List<String>.from(json['people'] as List),
          body: json['body'] as String,
          extra: extra,
          raw: json['raw'] as bool,
          trackers: Map<String, Object>.from(trackers ?? {}),
        ),
        path: json['path'] as String?,
        original: json['original'] as String?,
        attachments: List<String>.from(json['attachments'] as List),
        template: json['template'] as String?,
      );
    } catch (_) {
      var aside = '${file.path}.illisible';
      for (var i = 2; File(aside).existsSync(); i++) {
        aside = '${file.path}.illisible-$i';
      }
      // Si le renommage échoue, l'erreur remonte : mieux que de perdre le texte.
      await file.rename(aside);
      return null;
    }
  });

  Future<void> clear() => _queue(() async {
    if (file.existsSync()) await file.delete();
  });
}
