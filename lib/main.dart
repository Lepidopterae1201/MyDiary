import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'journal_index.dart';
import 'journal_store.dart';
import 'screens/list_screen.dart';
import 'screens/setup_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final device = Device();
  runApp(
    MyDiaryApp(
      device: device,
      // L'unique instance : elle ordonne les synchros.
      index: JournalIndex(),
      folder: await device.savedFolder(),
    ),
  );
}

class MyDiaryApp extends StatefulWidget {
  const MyDiaryApp({
    super.key,
    required this.device,
    required this.index,
    this.folder,
    this.openStore = JournalStore.new,
  });

  final Device device;
  final JournalIndex index;

  /// Dossier du journal déjà choisi ; `null` au premier lancement.
  final String? folder;

  final JournalStore Function(Directory root) openStore;

  @override
  State<MyDiaryApp> createState() => _MyDiaryAppState();
}

class _MyDiaryAppState extends State<MyDiaryApp> {
  late String? _folder = widget.folder;

  /// Renvoie un message d'erreur, ou `null` (choisi ou annulé).
  Future<String?> _choose() async {
    try {
      if (!await widget.device.requestAccess()) {
        return 'Autorisez l\'accès à tous les fichiers pour choisir le dossier.';
      }
      final path = await widget.device.pickFolder();
      if (path == null) return null;
      // Android renvoie « / » pour un dossier qu'il ne sait pas situer.
      if (path == '/' || !Directory(path).existsSync()) {
        return 'Ce dossier est inaccessible.';
      }
      await widget.device.saveFolder(path);
      if (mounted) setState(() => _folder = path);
      return null;
    } catch (e) {
      return 'Impossible de choisir le dossier : $e';
    }
  }

  ThemeData _theme(Brightness brightness) => ThemeData(
    colorScheme: ColorScheme.fromSeed(
      seedColor: Colors.teal,
      brightness: brightness,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final folder = _folder;
    return MaterialApp(
      title: 'MyDiary',
      theme: _theme(Brightness.light),
      darkTheme: _theme(Brightness.dark),
      home: folder == null
          ? SetupScreen(onChoose: _choose)
          : ListScreen(
              key: ValueKey(folder),
              device: widget.device,
              index: widget.index,
              store: widget.openStore(Directory(folder)),
              onChoose: _choose,
            ),
    );
  }
}
