import 'dart:convert';

import 'package:yaml/yaml.dart';

class Entry {
  Entry({
    required this.date,
    this.mood,
    List<String>? tags,
    List<String>? people,
    this.body = '',
    Map<String, Object?>? extra,
    this.raw = false,
  }) : tags = tags ?? [],
       people = people ?? [],
       extra = extra ?? {};

  /// ISO 8601 avec décalage, ou vide : `DateTime` perdrait le décalage.
  String date;
  int? mood;
  List<String> tags;
  List<String> people;
  String body;

  /// Clés inconnues de l'en-tête, réécrites telles quelles.
  Map<String, Object?> extra;

  /// En-tête inexploitable : [body] est le fichier entier, jamais réécrit.
  bool raw;
}

final _header = RegExp(
  r'^---\n(.*?)^---(?:\n|$)',
  multiLine: true,
  dotAll: true,
);

Entry parseEntry(String text) {
  var src = text.startsWith('﻿') ? text.substring(1) : text;
  src = src.replaceAll('\r\n', '\n');
  if (!src.startsWith('---\n')) return Entry(date: '', body: src);
  final rawEntry = Entry(date: '', body: text, raw: true);
  final match = _header.firstMatch(src);
  if (match == null) return rawEntry;
  try {
    // L'aller-retour JSON donne des Map/List ordinaires et lève une erreur ici,
    // plutôt qu'à l'écriture, sur ce qu'on ne saurait pas réécrire.
    final yaml = loadYaml(match[1]!) ?? {};
    final map = jsonDecode(jsonEncode(yaml)) as Map<String, dynamic>;
    final date = map.remove('date') as String? ?? '';
    final mood = map.remove('humeur') as int?;
    if (date.isNotEmpty && DateTime.tryParse(date) == null) return rawEntry;
    if (mood != null && (mood < 1 || mood > 5)) return rawEntry;
    List<String> strings(String key) =>
        List<String>.from(map.remove(key) as List? ?? const []);
    return Entry(
      date: date,
      mood: mood,
      tags: strings('etiquettes'),
      people: strings('personnes'),
      extra: map,
      body: src.substring(match.end),
    );
  } catch (_) {
    // Erreurs YAML, JSON ou de type : on garde le texte tel quel.
    return rawEntry;
  }
}

/// Les commentaires YAML de l'en-tête ne sont pas conservés.
String serializeEntry(Entry e) {
  if (e.raw) return e.body;
  final out = StringBuffer('---\n');
  if (e.date.isNotEmpty) out.writeln('date: ${e.date}');
  if (e.mood != null) out.writeln('humeur: ${e.mood}');
  if (e.tags.isNotEmpty) out.writeln('etiquettes: ${jsonEncode(e.tags)}');
  if (e.people.isNotEmpty) out.writeln('personnes: ${jsonEncode(e.people)}');
  for (final MapEntry(:key, :value) in e.extra.entries) {
    final name = RegExp(r'^[A-Za-z_][\w-]*$').hasMatch(key)
        ? key
        : jsonEncode(key);
    out.writeln('$name: ${jsonEncode(value)}');
  }
  out.write('---\n${e.body}');
  return out.toString();
}
