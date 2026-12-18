import 'dart:io';

import 'package:android_file_picker/android_file_picker.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';
import 'package:local_auth_android/local_auth_android.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;

import '../backup.dart';
import '../lock.dart';
import '../reminder.dart';

const _key = 'journal';
const _backupDate = 'derniere_sauvegarde';
const _backupDir = 'dossier_sauvegardes';
const _lock = 'verrou';
const _remindActive = 'rappel.actif';
const _remindMinutes = 'rappel.minutes';
const _remindId = 1;
const _window = MethodChannel('mydiary/fenetre');

/// Le fichier du code de l'appli, sur PC.
Future<File> lockFile() async =>
    File(p.join((await getApplicationSupportDirectory()).path, 'verrou.json'));

/// Chemin réel du document choisi, ou `null` s'il n'y en a pas.
String? archivePath(Uri uri) {
  if (uri.scheme == 'file') return uri.toFilePath();
  if (uri.scheme != 'content' || uri.pathSegments.isEmpty) return null;
  final id = uri.pathSegments.last;
  final colon = id.indexOf(':');
  if (colon < 0) return null;
  final volume = id.substring(0, colon), rest = id.substring(colon + 1);
  if (uri.host == 'com.android.providers.downloads.documents') {
    return volume == 'raw' ? rest : null;
  }
  if (uri.host != 'com.android.externalstorage.documents') return null;
  // shortcut: utilisateur Android principal seul, à revoir pour un profil.
  return switch (volume) {
    'primary' => '/storage/emulated/0/$rest',
    'home' => '/storage/emulated/0/Documents/$rest',
    _ => '/storage/$volume/$rest',
  };
}

/// `grantedInexact` : notifications permises, alarmes exactes refusées.
enum ReminderPermission { granted, grantedInexact, denied }

/// Répétition quotidienne : un soir ignoré n'arrête pas les suivants.
const reminderRepeat = DateTimeComponents.time;

/// Ce qui dépend de la plateforme, remplacé dans les tests.
class Device {
  Future<bool> hasAccess() async =>
      !Platform.isAndroid || await Permission.manageExternalStorage.isGranted;

  /// Sur Android, ouvre les réglages si « tous les fichiers » est refusé.
  Future<bool> requestAccess() async =>
      !Platform.isAndroid ||
      await Permission.manageExternalStorage.request().isGranted;

  Future<String?> pickFolder([String title = 'Dossier du journal']) =>
      // `pickDirectory` rend une URI `content://` sur Android, illisible par
      // `dart:io` : il faut un vrai chemin.
      // ignore: deprecated_member_use
      FilePicker.getDirectoryPath(dialogTitle: title);

  /// Chemins des fichiers à joindre ; sur Android, des copies en cache.
  /// [images] : sur Android, seule une demande d'images propose la galerie.
  Future<List<String>> pickFiles({bool images = false}) async => [
    for (final file in await FilePicker.pickFiles(
      type: images ? FileType.image : FileType.any,
    ))
      ?file.path,
  ];

  /// L'archive à restaurer, sans la copie en cache d'Android : elle peut
  /// être très grosse.
  Future<String?> pickArchive() async {
    final file = await FilePicker.pickFile(
      dialogTitle: 'Archive à restaurer',
      androidOptions: const FilePickerAndroidOptions(
        safOptions: AndroidSAFOptions(copyToCache: false),
      ),
    );
    if (file == null) return null;
    return archivePath(file.uri) ??
        (throw BackupException(
          'Archive inaccessible : choisissez-la en parcourant le stockage '
          'du téléphone, pas dans « Récents » ni « Téléchargements ».',
        ));
  }

  Future<DateTime?> lastBackup() async {
    final ms = await SharedPreferencesAsync().getInt(_backupDate);
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  Future<void> saveLastBackup(DateTime date) =>
      SharedPreferencesAsync().setInt(_backupDate, date.millisecondsSinceEpoch);

  Future<String?> backupFolder() =>
      SharedPreferencesAsync().getString(_backupDir);

  Future<void> saveBackupFolder(String path) =>
      SharedPreferencesAsync().setString(_backupDir, path);

  /// Demande l'autorisation puis un dossier ; `null` si annulé.
  Future<String?> pickUsableFolder(String title) async {
    await ensureAccess();
    final path = await pickFolder(title);
    // Android renvoie « / » pour un dossier qu'il ne sait pas situer.
    if (path != null && (path == '/' || !Directory(path).existsSync())) {
      throw BackupException('Ce dossier est inaccessible.');
    }
    return path;
  }

  /// Sans autorisation, Android liste un dossier partiel sans erreur.
  Future<void> ensureAccess() async {
    if (!await requestAccess()) {
      throw BackupException(
        'Autorisez l\'accès à tous les fichiers, puis recommencez.',
      );
    }
  }

  Future<String?> savedFolder() => SharedPreferencesAsync().getString(_key);

  Future<void> saveFolder(String path) =>
      SharedPreferencesAsync().setString(_key, path);

  /// Android : le verrou du téléphone ; sur PC, un code propre à l'appli.
  bool get systemAuth => Platform.isAndroid;

  DateTime now() => DateTime.now();

  /// Dernière authentification système réussie.
  DateTime? authenticatedAt;

  Future<CodeStore> _codes() async => CodeStore(await lockFile());

  /// Sur PC, actif tant que le fichier du code existe.
  Future<bool> lockEnabled() async => systemAuth
      ? await SharedPreferencesAsync().getBool(_lock) ?? false
      : await (await _codes()).exists;

  /// Sur PC, l'activation passe par [setCode].
  Future<void> setLockEnabled(bool on) async {
    if (systemAuth) {
      await SharedPreferencesAsync().setBool(_lock, on);
    } else if (!on) {
      await (await _codes()).remove();
    }
  }

  Future<void> setCode(String code) async => (await _codes()).set(code);

  Future<bool> checkCode(String code) async => (await _codes()).check(code);

  /// Le téléphone a un verrouillage d'écran ou une empreinte.
  Future<bool> canAuthenticate() => LocalAuthentication().isDeviceSupported();

  /// Empreinte, visage ou code du téléphone ; `false` si refusé ou annulé.
  Future<bool> authenticate() async {
    try {
      final ok = await LocalAuthentication().authenticate(
        localizedReason: 'Confirmez que c\'est bien vous.',
        // Le système ne traduit pas ces textes.
        authMessages: const [
          AndroidAuthMessages(
            signInTitle: 'MyDiary',
            signInHint: 'Empreinte, visage ou code du téléphone',
            cancelButton: 'Annuler',
          ),
        ],
      );
      if (ok) authenticatedAt = now();
      return ok;
    } on LocalAuthException {
      return false;
    }
  }

  /// Le rappel du soir n'existe que sur Android.
  bool get canRemind => Platform.isAndroid;

  final _notifications = FlutterLocalNotificationsPlugin();

  AndroidFlutterLocalNotificationsPlugin? get _android => _notifications
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  Future<ReminderSettings> reminderSettings() async {
    final prefs = SharedPreferencesAsync();
    // Une valeur de mauvais type est ignorée, comme des minutes illisibles.
    final active = await prefs.getBool(_remindActive).catchError((_) => null);
    final minutes = int.tryParse(await prefs.getString(_remindMinutes) ?? '');
    return ReminderSettings(
      enabled: active ?? false,
      minutes: minutes != null && minutes >= 0 && minutes < 1440
          ? minutes
          : defaultReminderMinutes,
    );
  }

  Future<void> saveReminderSettings(ReminderSettings s) async {
    final prefs = SharedPreferencesAsync();
    await prefs.setBool(_remindActive, s.enabled);
    await prefs.setString(_remindMinutes, '${s.minutes}');
  }

  Future<void> initReminders() => _notifications.initialize(
    settings: const InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
    ),
  );

  Future<ReminderPermission> requestReminderPermission() async {
    if (!canRemind) return ReminderPermission.denied;
    final android = _android;
    if (android == null) return ReminderPermission.denied;
    if (await android.requestNotificationsPermission() != true) {
      return ReminderPermission.denied;
    }
    if (await android.canScheduleExactNotifications() != true) {
      await android.requestExactAlarmsPermission();
    }
    return await android.canScheduleExactNotifications() == true
        ? ReminderPermission.granted
        : ReminderPermission.grantedInexact;
  }

  /// Vrai hors Android, ou si l'état est illisible.
  Future<bool> notificationsAllowed() async {
    if (!canRemind) return true;
    try {
      return await _android?.areNotificationsEnabled() ?? true;
    } catch (_) {
      return true;
    }
  }

  /// Vrai hors Android, ou si l'état est illisible.
  Future<bool> canScheduleExactReminders() async {
    if (!canRemind) return true;
    try {
      return await _android?.canScheduleExactNotifications() ?? true;
    } catch (_) {
      return true;
    }
  }

  Future<void> scheduleReminder(DateTime at) async {
    if (!canRemind) return;
    final exact = await _android?.canScheduleExactNotifications() == true;
    await _notifications.zonedSchedule(
      id: _remindId,
      title: reminderTitle,
      body: reminderBody,
      // Depuis l'instant UTC : pas besoin de base de fuseaux horaires.
      scheduledDate: tz.TZDateTime.from(at.toUtc(), tz.UTC),
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'rappel_du_soir',
          'Rappel du soir',
          channelDescription: 'Un rappel quotidien pour écrire dans le journal',
        ),
      ),
      matchDateTimeComponents: reminderRepeat,
      androidScheduleMode: exact
          ? AndroidScheduleMode.exactAllowWhileIdle
          : AndroidScheduleMode.inexactAllowWhileIdle,
    );
  }

  Future<void> cancelReminder() async {
    if (canRemind) await _notifications.cancel(id: _remindId);
  }

  /// Android : rien dans les applis récentes ni les captures d'écran.
  Future<void> setSecureScreen(bool on) async {
    if (Platform.isAndroid) await _window.invokeMethod('secure', on);
  }
}

class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key, required this.onChoose});

  /// Renvoie un message d'erreur, ou `null`.
  final Future<String?> Function() onChoose;

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  String? _error;

  Future<void> _choose() async {
    final error = await widget.onChoose();
    if (mounted) setState(() => _error = error);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('MyDiary')),
    body: Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          spacing: 16,
          children: [
            const Text(
              'Choisissez le dossier où seront rangées vos entrées.',
              textAlign: TextAlign.center,
            ),
            FilledButton(
              autofocus: true,
              onPressed: _choose,
              child: const Text('Choisir le dossier'),
            ),
            if (_error != null) Text(_error!, textAlign: TextAlign.center),
          ],
        ),
      ),
    ),
  );
}
