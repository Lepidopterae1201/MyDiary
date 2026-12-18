import 'journal_index.dart';
import 'screens/setup_screen.dart';

const reminderTitle = 'MyDiary';
const reminderBody = 'Et si vous écriviez quelques lignes ce soir ?';

const defaultReminderMinutes = 21 * 60;

class ReminderSettings {
  const ReminderSettings({
    this.enabled = false,
    this.minutes = defaultReminderMinutes,
  });

  final bool enabled;

  /// Minutes depuis minuit, de 0 à 1439.
  final int minutes;

  @override
  bool operator ==(Object other) =>
      other is ReminderSettings &&
      other.enabled == enabled &&
      other.minutes == minutes;

  @override
  int get hashCode => Object.hash(enabled, minutes);
}

/// Prochain rappel, en heure locale : aujourd'hui si l'heure n'est pas
/// passée et que rien n'est écrit aujourd'hui, sinon demain.
DateTime nextReminder({
  required DateTime now,
  required int minutes,
  required bool entryToday,
}) {
  // Reconstruit par le calendrier : l'heure locale visée survit aux
  // changements d'heure.
  DateTime at(int dayOffset) => DateTime(
    now.year,
    now.month,
    now.day + dayOffset,
    minutes ~/ 60,
    minutes % 60,
  );
  final today = at(0);
  return entryToday || !today.isAfter(now) ? at(1) : today;
}

/// Reprogramme (ou annule) le rappel ; n'échoue jamais.
Future<void> refreshReminder(Device device, List<IndexedEntry> rows) async {
  try {
    final settings = device.canRemind
        ? await device.reminderSettings()
        : const ReminderSettings();
    if (!device.canRemind || !settings.enabled) {
      await device.cancelReminder();
      return;
    }
    final now = device.now();
    final key =
        '${now.year.toString().padLeft(4, '0')}-'
        '${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')}';
    await device.scheduleReminder(
      nextReminder(
        now: now,
        minutes: settings.minutes,
        // Une date illisible ne peut pas être égale à une date réelle.
        entryToday: rows.any((r) => _isDay(r.date, key)),
      ),
    );
  } catch (_) {
    // Un rappel manqué ne doit jamais gêner le journal.
  }
}

/// [date] (ISO 8601) tombe le jour [key] ; `2026-12-18garbage` non.
bool _isDay(String date, String key) =>
    date.length >= 10 &&
    date.substring(0, 10) == key &&
    (date.length == 10 || 'T '.contains(date[10]));
