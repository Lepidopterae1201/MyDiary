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
    Map<String, Object>? trackers,
    this.raw = false,
    this.favorite = false,
  }) : tags = tags ?? [],
       people = people ?? [],
       extra = extra ?? {},
       trackers = trackers ?? {};

  /// ISO 8601 avec décalage, ou vide : `DateTime` perdrait le décalage.
  String date;
  int? mood;
  bool favorite;
  List<String> tags;
  List<String> people;
  String body;

  /// Suivis de l'auteur (clé `suivis`) : nombres ou textes.
  Map<String, Object> trackers;

  /// Clés inconnues de l'en-tête, réécrites telles quelles.
  Map<String, Object?> extra;

  /// En-tête inexploitable : [body] est le fichier entier, jamais réécrit.
  bool raw;
}

final _opening = RegExp(r'^---[ \t]*\n');
final _header = RegExp(
  r'^---[ \t]*\n(.*?)^---[ \t]*(?:\n|$)',
  multiLine: true,
  dotAll: true,
);

/// Vrai si un nombre serait réécrit autrement (007, 1.10, +33...).
bool _lossy(YamlNode node) => switch (node) {
  YamlMap() => node.nodes.values.any(_lossy),
  YamlList() => node.nodes.any(_lossy),
  _ => node.value is num && node.span.text.trim() != jsonEncode(node.value),
};

/// `12.50` et `12.5` s'écrivent pareil ; les zéros d'un entier comptent.
String _noZeros(String number) => number
    .replaceFirstMapped(RegExp(r'(\.\d*?)0+$'), (m) => m[1]!)
    .replaceFirst(RegExp(r'\.$'), '');

/// Comme [_lossy] pour les valeurs de `suivis`, zéros de fraction tolérés.
bool _lossyTracker(YamlNode node) =>
    node.value is num &&
    _noZeros(node.span.text.trim()) != _noZeros(jsonEncode(node.value));

Entry parseEntry(String text) {
  var src = text.startsWith('\uFEFF') ? text.substring(1) : text;
  src = src.replaceAll('\r\n', '\n');
  if (!src.startsWith(_opening)) return Entry(date: '', body: src);
  final rawEntry = Entry(date: '', body: text, raw: true);
  final match = _header.firstMatch(src);
  if (match == null) return rawEntry;
  try {
    // L'aller-retour JSON donne des Map/List ordinaires et lève une erreur ici,
    // plutôt qu'à l'écriture, sur ce qu'on ne saurait pas réécrire.
    final root = loadYamlNode(match[1]!);
    final map =
        jsonDecode(jsonEncode(root.value ?? {})) as Map<String, dynamic>;
    final date = map.remove('date') as String? ?? '';
    final mood = map.remove('humeur') as int?;
    final favorite = map.remove('favori') as bool? ?? false;
    if (date.isNotEmpty && DateTime.tryParse(date) == null) return rawEntry;
    if (mood != null && (mood < 1 || mood > 5)) return rawEntry;
    List<String> strings(String key) =>
        List<String>.from(map.remove(key) as List? ?? const []);
    final tags = strings('etiquettes');
    final people = strings('personnes');
    final trackers = Map<String, Object>.from(
      map.remove('suivis') as Map? ?? const {},
    );
    if (trackers.values.any((v) => v is! num && v is! String)) return rawEntry;
    if (trackers.isNotEmpty &&
        ((root as YamlMap).nodes['suivis'] as YamlMap).nodes.values.any(
          _lossyTracker,
        )) {
      return rawEntry;
    }
    // Il ne reste que les clés inconnues.
    if (map.keys.any((k) => _lossy((root as YamlMap).nodes[k]!))) {
      return rawEntry;
    }
    return Entry(
      date: date,
      mood: mood,
      favorite: favorite,
      tags: tags,
      people: people,
      trackers: trackers,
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
  if (e.favorite) out.writeln('favori: true');
  if (e.tags.isNotEmpty) out.writeln('etiquettes: ${jsonEncode(e.tags)}');
  if (e.people.isNotEmpty) out.writeln('personnes: ${jsonEncode(e.people)}');
  if (e.trackers.isNotEmpty) out.writeln('suivis: ${jsonEncode(e.trackers)}');
  for (final MapEntry(:key, :value) in e.extra.entries) {
    // loadYaml écarte true, false et null, qui doivent rester des chaînes.
    final plain =
        RegExp(r'^[A-Za-z_][\w-]*$').hasMatch(key) && loadYaml(key) == key;
    final name = plain ? key : jsonEncode(key);
    out.writeln('$name: ${jsonEncode(value)}');
  }
  out.write('---\n${e.body}');
  return out.toString();
}
