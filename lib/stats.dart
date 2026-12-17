import 'journal_index.dart';
import 'journal_settings.dart';

/// Durée affichée par l'écran des statistiques, en mois.
enum StatsPeriod {
  month(1),
  quarter(3),
  year(12);

  const StatsPeriod(this.months);
  final int months;
}

/// Chiffres d'un suivi numérique sur la période courante et la précédente.
class TrackerStats {
  TrackerStats({
    required this.tracker,
    required this.total,
    required this.previousTotal,
    required this.activeDays,
    required this.previousActiveDays,
    required this.weeklyTotals,
    required this.weeklyActiveDays,
  });

  final Tracker tracker;
  final num total;
  final num previousTotal;
  final int activeDays;
  final int previousActiveDays;

  /// Une valeur par semaine (lundi à dimanche), jours de la période seulement.
  final List<num> weeklyTotals;
  final List<int> weeklyActiveDays;

  bool get isEmpty =>
      total == 0 &&
      activeDays == 0 &&
      previousTotal == 0 &&
      previousActiveDays == 0;
}

String _key(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

/// Somme par jour (`aaaa-mm-jj`) des valeurs numériques du suivi [name].
Map<String, num> _dailySums(List<IndexedEntry> rows, String name) {
  final sums = <String, num>{};
  for (final row in rows) {
    final value = row.trackers[name];
    if (value is! num || row.date.length < 10) continue;
    final day = row.date.substring(0, 10);
    // `2026-02-30` se normalise en mars : la clé ne serait plus celle du jour.
    final parsed = DateTime.tryParse('${day}T00:00:00Z');
    if (parsed == null || _key(parsed) != day) continue;
    sums.update(day, (s) => s + value, ifAbsent: () => value);
  }
  return sums;
}

/// Total et nombre de jours actifs (somme > 0) entre [from] et [to] inclus.
(num, int) _sumBetween(Map<String, num> days, String from, String to) {
  num total = 0;
  var active = 0;
  for (final e in days.entries) {
    if (e.key.compareTo(from) < 0 || e.key.compareTo(to) > 0) continue;
    total += e.value;
    if (e.value > 0) active++;
  }
  return (total, active);
}

/// Sans le bruit des flottants : 1,1 + 2,2 vaut 3,3.
num _clean(num n) => n is double ? double.parse(n.toStringAsFixed(9)) : n;

/// Un élément par suivi numérique de [trackers], dans l'ordre.
List<TrackerStats> computeStats(
  List<IndexedEntry> rows,
  List<Tracker> trackers,
  StatsPeriod period,
  DateTime today,
) {
  final n = period.months;
  final end = DateTime.utc(today.year, today.month, today.day);
  final start = DateTime.utc(today.year, today.month - n + 1, 1);
  final previousStart = DateTime.utc(today.year, today.month - 2 * n + 1, 1);
  // Même quantième qu'aujourd'hui, ramené au dernier jour du mois s'il manque.
  final lastDay = DateTime.utc(today.year, today.month - n + 1, 0);
  final previousEnd = DateTime.utc(
    lastDay.year,
    lastDay.month,
    today.day < lastDay.day ? today.day : lastDay.day,
  );
  final firstMonday = start.subtract(Duration(days: start.weekday - 1));
  final weeks = end.difference(firstMonday).inDays ~/ 7 + 1;

  return [
    for (final t in trackers)
      if (t.type == TrackerType.number)
        () {
          final days = _dailySums(rows, t.name);
          final (total, active) = _sumBetween(days, _key(start), _key(end));
          final (prevTotal, prevActive) = _sumBetween(
            days,
            _key(previousStart),
            _key(previousEnd),
          );
          final weeklyTotals = List<num>.filled(weeks, 0);
          final weeklyActive = List<int>.filled(weeks, 0);
          for (final e in days.entries) {
            if (e.key.compareTo(_key(start)) < 0 ||
                e.key.compareTo(_key(end)) > 0) {
              continue;
            }
            final day = DateTime.parse('${e.key}T00:00:00Z');
            final i = day.difference(firstMonday).inDays ~/ 7;
            weeklyTotals[i] += e.value;
            if (e.value > 0) weeklyActive[i]++;
          }
          return TrackerStats(
            tracker: t,
            total: _clean(total),
            previousTotal: _clean(prevTotal),
            activeDays: active,
            previousActiveDays: prevActive,
            weeklyTotals: [for (final w in weeklyTotals) _clean(w)],
            weeklyActiveDays: weeklyActive,
          );
        }(),
  ];
}
