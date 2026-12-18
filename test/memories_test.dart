import 'package:flutter_test/flutter_test.dart';
import 'package:my_diary/journal_index.dart';
import 'package:my_diary/memories.dart';

var _n = 0;
IndexedEntry row(String date) => IndexedEntry(
  path: 'p${_n++}',
  mtime: 0,
  size: 0,
  date: date,
  tags: [],
  people: [],
  excerpt: '',
  search: '',
  favorite: false,
  trackers: {},
);

final today = DateTime(2026, 12, 18);

List<(int, int)> shape(List<MemoryYear> m) => [
  for (final y in m) (y.year, y.entries.length),
];

void main() {
  test('années vides comprises, hors année courante et autres jours', () {
    final m = memoriesFor(
      [
        row('2026-12-18'),
        row('2025-12-18'),
        row('2025-12-19'),
        row('2023-12-18'),
      ],
      DateTime(2026, 12, 18),
      today,
    );
    expect(shape(m), [(2025, 1), (2024, 0), (2023, 1)]);
  });

  test('ordre des entrées conservé', () {
    final a = row('2025-12-18T08:00:00');
    final b = row('2025-12-18T09:00:00');
    final m = memoriesFor([a, b], DateTime(2026, 12, 18), today);
    expect(m.single.entries, [a, b]);
  });

  test('29 février', () {
    final rows = [row('2024-02-29'), row('2025-02-28')];
    expect(shape(memoriesFor(rows, DateTime(2024, 2, 29), today)), [
      (2025, 1),
      (2024, 1),
    ]);
    expect(shape(memoriesFor(rows, DateTime(2026, 2, 28), today)), [(2025, 1)]);
  });

  test('dates invalides ignorées', () {
    final rows = ['', '2025-12', '2025-02-30', '2025-1x-18'].map(row).toList();
    expect(memoriesFor(rows, DateTime(2026, 2, 28), today), isEmpty);
  });

  test('aucune entrée à cette date', () {
    expect(
      memoriesFor([row('2025-01-01')], DateTime(2026, 12, 18), today),
      isEmpty,
    );
  });
}
