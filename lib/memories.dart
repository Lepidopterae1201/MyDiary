import 'journal_index.dart';

/// Les entrées écrites une même année à la date regardée ; vide : « Rien d'écrit ».
class MemoryYear {
  MemoryYear(this.year, this.entries);

  final int year;
  final List<IndexedEntry> entries;
}

bool _isLeap(int y) => y % 4 == 0 && (y % 100 != 0 || y % 400 == 0);

/// Jour `aaaa-mm-jj` de [row], ou null s'il est absent ou impossible.
DateTime? _dayOf(IndexedEntry row) {
  if (row.date.length < 10) return null;
  final day = row.date.substring(0, 10);
  final parsed = DateTime.tryParse('${day}T00:00:00Z');
  if (parsed == null) return null;
  final key =
      '${parsed.year.toString().padLeft(4, '0')}-'
      '${parsed.month.toString().padLeft(2, '0')}-'
      '${parsed.day.toString().padLeft(2, '0')}';
  // `2025-02-30` se normalise en mars : la clé ne serait plus celle du jour.
  return key == day ? parsed : null;
}

/// Le 29 février tombe le 28 les années non bissextiles.
bool _sameDay(DateTime entry, DateTime day) {
  if (entry.month == day.month && entry.day == day.day) return true;
  return day.month == 2 &&
      day.day == 29 &&
      !_isLeap(entry.year) &&
      entry.month == 2 &&
      entry.day == 28;
}

/// Souvenirs de [day] (mois et jour) avant l'année de [today], du plus récent
/// au plus ancien, années vides comprises ; vide s'il n'y en a aucun.
List<MemoryYear> memoriesFor(
  List<IndexedEntry> rows,
  DateTime day,
  DateTime today,
) {
  final byYear = <int, List<IndexedEntry>>{};
  for (final row in rows) {
    final d = _dayOf(row);
    if (d == null || d.year >= today.year || !_sameDay(d, day)) continue;
    byYear.putIfAbsent(d.year, () => []).add(row);
  }
  if (byYear.isEmpty) return [];
  final oldest = byYear.keys.reduce((a, b) => a < b ? a : b);
  return [
    for (var y = today.year - 1; y >= oldest; y--)
      MemoryYear(y, byYear[y] ?? []),
  ];
}
