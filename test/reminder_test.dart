import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_diary/journal_index.dart';
import 'package:my_diary/reminder.dart';
import 'package:my_diary/screens/setup_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

IndexedEntry row(String date) => IndexedEntry(
  path: 'p$date',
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

class RecordingDevice extends Device {
  RecordingDevice(this.at, {this.remind = true});
  final DateTime at;
  bool remind;
  Object? failure;
  final scheduled = <DateTime>[];
  int cancels = 0;

  @override
  DateTime now() => at;
  @override
  bool get canRemind => remind;
  @override
  Future<void> scheduleReminder(DateTime when) async {
    if (failure != null) throw failure!;
    scheduled.add(when);
  }

  @override
  Future<void> cancelReminder() async => cancels++;
}

void main() {
  group('nextReminder', () {
    final now = DateTime(2026, 12, 18, 10);
    DateTime next(int minutes, {DateTime? at, bool entry = false}) =>
        nextReminder(now: at ?? now, minutes: minutes, entryToday: entry);

    test('heure à venir sans entrée : aujourd\'hui', () {
      expect(next(1260), DateTime(2026, 12, 18, 21));
    });
    test('heure à venir avec entrée : demain', () {
      expect(next(1260, entry: true), DateTime(2026, 12, 19, 21));
    });
    test('heure passée ou égale : demain', () {
      expect(next(540), DateTime(2026, 12, 19, 9));
      expect(next(600), DateTime(2026, 12, 19, 10));
    });
    test('bornes 0 et 1439', () {
      expect(next(0), DateTime(2026, 12, 19));
      expect(next(1439), DateTime(2026, 12, 18, 23, 59));
    });
    test('passage de mois et d\'année', () {
      expect(
        next(1260, at: DateTime(2026, 12, 31, 22)),
        DateTime(2027, 1, 1, 21),
      );
      expect(
        next(1260, at: DateTime(2026, 1, 31, 22)),
        DateTime(2026, 2, 1, 21),
      );
    });
    test('changement d\'heure : l\'heure locale visée est conservée', () {
      for (final day in [
        DateTime(2026, 10, 25, 8),
        DateTime(2026, 10, 25, 22),
        DateTime(2026, 3, 29, 8),
        DateTime(2026, 3, 29, 22),
      ]) {
        final r = next(1260, at: day);
        expect((r.hour, r.minute), (21, 0));
        expect(r.isUtc, isFalse);
      }
      final r = next(1260, at: DateTime(2026, 10, 26, 8));
      expect((r.day, r.hour, r.minute), (26, 21, 0));
    });
  });

  group('refreshReminder', () {
    final now = DateTime(2026, 12, 18, 10);
    Future<RecordingDevice> run(
      List<IndexedEntry> rows, {
      bool enabled = true,
      bool remind = true,
      Object? failure,
    }) async {
      await SharedPreferencesAsync().setBool('rappel.actif', enabled);
      final d = RecordingDevice(now, remind: remind)..failure = failure;
      await refreshReminder(d, rows);
      return d;
    }

    setUp(() {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
    });

    test('désactivé : annule', () async {
      final d = await run([], enabled: false);
      expect(d.cancels, 1);
      expect(d.scheduled, isEmpty);
    });
    test('plateforme sans rappel : annule', () async {
      final d = await run([], remind: false);
      expect(d.cancels, 1);
      expect(d.scheduled, isEmpty);
    });
    test('sans entrée : aujourd\'hui 21 h', () async {
      expect((await run([])).scheduled, [DateTime(2026, 12, 18, 21)]);
    });
    test('entrée du jour : demain', () async {
      final d = await run([row('2026-12-18T08:00:00')]);
      expect(d.scheduled, [DateTime(2026, 12, 19, 21)]);
    });
    test('entrée d\'hier ou de demain : ne compte pas', () async {
      final d = await run([row('2026-12-17T23:59:00'), row('2026-12-19')]);
      expect(d.scheduled, [DateTime(2026, 12, 18, 21)]);
    });
    test('date complète avec heure et décalage : compte', () async {
      final d = await run([row('2026-12-18T21:30:45+01:00')]);
      expect(d.scheduled, [DateTime(2026, 12, 19, 21)]);
    });
    test('dates illisibles : sans effet', () async {
      final d = await run([
        row(''),
        row('2026-12'),
        row('2026-02-30'),
        row('2026-12-18garbage'),
      ]);
      expect(d.scheduled, [DateTime(2026, 12, 18, 21)]);
    });
    test('erreur de plateforme avalée', () async {
      final d = await run([], failure: StateError('boum'));
      expect(d.scheduled, isEmpty);
    });
  });

  test('le rappel se répète chaque jour à la même heure', () {
    expect(reminderRepeat, DateTimeComponents.time);
  });

  test('texte de la notification', () {
    expect(reminderTitle, 'MyDiary');
    expect(reminderBody, 'Et si vous écriviez quelques lignes ce soir ?');
  });

  group('réglages', () {
    late SharedPreferencesAsync prefs;
    setUp(() {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      prefs = SharedPreferencesAsync();
    });

    test('défauts et égalité', () async {
      expect(await Device().reminderSettings(), const ReminderSettings());
      expect(const ReminderSettings().minutes, 1260);
      expect(const ReminderSettings().enabled, isFalse);
      expect(
        const ReminderSettings(enabled: true, minutes: 5),
        const ReminderSettings(enabled: true, minutes: 5),
      );
      expect(
        const ReminderSettings(),
        isNot(const ReminderSettings(minutes: 5)),
      );
    });
    test('écriture puis lecture', () async {
      const s = ReminderSettings(enabled: true, minutes: 450);
      await Device().saveReminderSettings(s);
      expect(await Device().reminderSettings(), s);
    });
    test('type erroné pour rappel.actif : désactivé', () async {
      await prefs.setString('rappel.actif', 'oui');
      expect((await Device().reminderSettings()).enabled, isFalse);
    });
    test('minutes invalides : 1260', () async {
      for (final bad in ['abc', '5000', '-3']) {
        await prefs.setString('rappel.minutes', bad);
        expect((await Device().reminderSettings()).minutes, 1260);
      }
    });
  });
}
