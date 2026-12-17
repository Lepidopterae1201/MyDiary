import 'journal_index.dart';

const _accents = {
  'a': 'àáâãäåāăą',
  'c': 'çćĉċč',
  'd': 'ďđ',
  'e': 'èéêëēĕėęě',
  'g': 'ĝğġģ',
  'h': 'ĥħ',
  'i': 'ìíîïĩīĭįı',
  'j': 'ĵ',
  'k': 'ķ',
  'l': 'ĺļľŀł',
  'n': 'ñńņň',
  'o': 'òóôõöøōŏő',
  'r': 'ŕŗř',
  's': 'śŝşšș',
  't': 'ţťŧț',
  'u': 'ùúûüũūŭůűų',
  'w': 'ŵ',
  'y': 'ýÿŷ',
  'z': 'źżž',
  'oe': 'œ',
  'ae': 'æ',
  "'": '’‘ʼ',
};

final _plain = {
  for (final MapEntry(:key, :value) in _accents.entries)
    for (final rune in value.runes) rune: key,
};

/// Diacritiques combinants des textes décomposés (NFD).
final _combining = RegExp('[̀-ͯ]');

/// Minuscules, sans accents latins, apostrophe droite.
String normalize(String s) {
  final out = StringBuffer();
  for (final rune in s.toLowerCase().replaceAll(_combining, '').runes) {
    out.write(_plain[rune] ?? String.fromCharCode(rune));
  }
  return out.toString();
}

class Query {
  Query({
    this.text = '',
    this.person,
    this.tag,
    this.mood,
    this.favorites = false,
  });

  String text;
  String? person;
  String? tag;
  int? mood;
  bool favorites;

  bool get isEmpty =>
      text.trim().isEmpty &&
      person == null &&
      tag == null &&
      mood == null &&
      !favorites;
}

/// Comparaison en Dart : `%`, `_` et `\` sont cherchés tels quels.
bool matches(IndexedEntry row, Query q) =>
    (q.person == null ||
        row.people.map(normalize).contains(normalize(q.person!))) &&
    (q.tag == null || row.tags.map(normalize).contains(normalize(q.tag!))) &&
    (q.mood == null || row.mood == q.mood) &&
    (!q.favorites || row.favorite) &&
    normalize(q.text).split(RegExp(r'\s+')).every(row.search.contains);

/// Une valeur par forme normalisée, triées.
List<String> distinct(Iterable<String> values) =>
    {for (final v in values) normalize(v): v}.values.toList()
      ..sort((a, b) => normalize(a).compareTo(normalize(b)));
