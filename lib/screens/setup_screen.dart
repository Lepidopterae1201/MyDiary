import 'dart:io';

import 'package:android_file_picker/android_file_picker.dart';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../backup.dart';

const _key = 'journal';
const _backupDate = 'derniere_sauvegarde';
const _backupDir = 'dossier_sauvegardes';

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
  Future<List<String>> pickFiles() async => [
    for (final file in await FilePicker.pickFiles()) ?file.path,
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
