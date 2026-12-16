import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _key = 'journal';

/// Ce qui dépend de la plateforme, remplacé dans les tests.
class Device {
  Future<bool> hasAccess() async =>
      !Platform.isAndroid || await Permission.manageExternalStorage.isGranted;

  /// Sur Android, ouvre les réglages si « tous les fichiers » est refusé.
  Future<bool> requestAccess() async =>
      !Platform.isAndroid ||
      await Permission.manageExternalStorage.request().isGranted;

  Future<String?> pickFolder() =>
      // `pickDirectory` rend une URI `content://` sur Android, illisible par
      // `dart:io` : il faut un vrai chemin.
      // ignore: deprecated_member_use
      FilePicker.getDirectoryPath(dialogTitle: 'Dossier du journal');

  /// Chemins des fichiers à joindre ; sur Android, des copies en cache.
  Future<List<String>> pickFiles() async => [
    for (final file in await FilePicker.pickFiles()) ?file.path,
  ];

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
