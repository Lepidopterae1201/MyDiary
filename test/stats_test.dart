import 'package:flutter_test/flutter_test.dart';
import 'package:my_diary/journal_index.dart';
import 'package:my_diary/journal_settings.dart';
import 'package:my_diary/stats.dart';

IndexedEntry row(String date, Map<String, Object> trackers) => IndexedEntry(
  path: 'p$date${trackers.hashCode}',
  mtime: 0,
  size: 0,
  date: date,
  tags: [],
  people: [],
  excerpt: '',
  search: '',
  favorite: false,
  trackers: trackers,
);

final sport = Tracker(name: 'Sport', type: TrackerType.number, unit: 'min');
final today = DateTime(2026, 12, 17);

TrackerStats one(
  List<IndexedEntry> rows,
  StatsPeriod period, [
  DateTime? now,
]) => computeStats(rows, [sport], period, now ?? today).single;

void main() {
  test('mois : total, jours actifs, semaines', () {
    final s = one([
      row('2026-12-02', {'Sport': 30}),
      row('2026-12-03', {'Sport': 45}),
      row('2026-12-03T10:00:00', {'Sport': 15}),
    ], StatsPeriod.month);
    expect(s.total, 90);
    expect(s.activeDays, 2);
    expect(s.weeklyTotals, [90, 0, 0]);
    expect(s.weeklyActiveDays, [2, 0, 0]);
  });

  test('période précédente du mois', () {
    final s = one([
      row('2026-11-01', {'Sport': 10}),
      row('2026-11-17', {'Sport': 5}),
      row('2026-11-18', {'Sport': 100}),
    ], StatsPeriod.month);
    expect(s.previousTotal, 15);
    expect(s.previousActiveDays, 2);
    expect(s.total, 0);
  });

  test('régularité : somme nulle ou négative, texte ignoré', () {
    final s = one([
      row('2026-12-02', {'Sport': 0}),
      row('2026-12-03', {'Sport': -5}),
      row('2026-12-04', {'Sport': 'beaucoup'}),
      row('2026-12-05', {'Sport': 20}),
    ], StatsPeriod.month);
    expect(s.activeDays, 1);
    expect(s.total, 15);
  });

  test('changement d\'année', () {
    final s = one(
      [
        row('2026-12-01', {'Sport': 1}),
        row('2026-12-10', {'Sport': 2}),
        row('2026-12-11', {'Sport': 4}),
      ],
      StatsPeriod.month,
      DateTime(2027, 1, 10),
    );
    expect(s.previousTotal, 3);
  });

  test('fin de mois : clamp', () {
    final s = one(
      [
        row('2026-02-01', {'Sport': 1}),
        row('2026-02-28', {'Sport': 2}),
        row('2026-03-01', {'Sport': 4}),
      ],
      StatsPeriod.month,
      DateTime(2026, 3, 31),
    );
    expect(s.previousTotal, 3);
    expect(s.total, 4);
  });

  test('année', () {
    final s = one([
      row('2026-01-01', {'Sport': 1}),
      row('2026-12-17', {'Sport': 2}),
      row('2025-01-01', {'Sport': 4}),
      row('2025-12-17', {'Sport': 8}),
      row('2025-12-18', {'Sport': 16}),
      row('2024-12-31', {'Sport': 32}),
    ], StatsPeriod.year);
    expect(s.total, 3);
    expect(s.previousTotal, 12);
    expect(s.weeklyTotals.length, inInclusiveRange(50, 53));
  });

  test('suivis texte, vides, supprimés', () {
    final text = Tracker(name: 'Note', type: TrackerType.text);
    final stats = computeStats(
      [
        row('2026-12-02', {'Ancien': 9, 'Note': 'x'}),
      ],
      [text, sport],
      StatsPeriod.month,
      today,
    );
    expect(stats.length, 1);
    expect(stats.single.isEmpty, isTrue);
  });

  test('date avec décalage', () {
    final s = one([
      row('2026-12-16T23:30:45-05:00', {'Sport': 7}),
    ], StatsPeriod.month);
    expect(s.total, 7);
    expect(s.weeklyTotals, [0, 0, 7]);
  });

  test('dates illisibles ignorées', () {
    final s = one([
      row('', {'Sport': 1}),
      row('2026-12', {'Sport': 2}),
      row('2026-12-xxT10:00:00', {'Sport': 4}),
      row('2026-1x-05', {'Sport': 8}),
      row('2026-12-02', {'Sport': 16}),
    ], StatsPeriod.month);
    expect(s.total, 16);
    expect(s.activeDays, 1);
  });

  test('sommes décimales sans bruit flottant', () {
    final s = one([
      row('2026-12-02', {'Sport': 1.1}),
      row('2026-12-03', {'Sport': 2.2}),
    ], StatsPeriod.month);
    expect(s.total, 3.3);
    expect(s.weeklyTotals.first, 3.3);
  });

  test('date impossible : ignorée, sans exception', () {
    final s = one(
      [
        row('2026-02-30', {'Sport': 10}),
        row('2026-11-99', {'Sport': 20}),
        row('2026-02-02', {'Sport': 5}),
      ],
      StatsPeriod.quarter,
      DateTime(2026, 3, 1),
    );
    expect(s.total, 5);
    expect(s.activeDays, 1);
  });

  test('clé de jour mal formée dans la période : ignorée', () {
    final s = one([
      row('2026-12-0x', {'Sport': 9}),
      row('2026-12-02', {'Sport': 1}),
    ], StatsPeriod.month);
    expect(s.total, 1);
  });
}
