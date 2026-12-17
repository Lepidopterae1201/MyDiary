import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as path_lib;
import 'package:path_provider/path_provider.dart';

import 'drafts.dart';
import 'journal_index.dart';
import 'journal_store.dart';
import 'screens/list_screen.dart';
import 'screens/lock_screen.dart';
import 'screens/setup_screen.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final device = Device();
  final support = await getApplicationSupportDirectory();
  runApp(
    MyDiaryApp(
      device: device,
      // L'unique instance : elle ordonne les synchros.
      index: JournalIndex(),
      // L'unique instance, pour la même raison.
      drafts: Drafts(File(path_lib.join(support.path, 'brouillon.json'))),
      folder: await device.savedFolder(),
    ),
  );
}

class MyDiaryApp extends StatefulWidget {
  const MyDiaryApp({
    super.key,
    required this.device,
    required this.index,
    required this.drafts,
    this.folder,
    this.openStore = JournalStore.new,
  });

  final Device device;
  final JournalIndex index;
  final Drafts drafts;

  /// Dossier du journal déjà choisi ; `null` au premier lancement.
  final String? folder;

  final JournalStore Function(Directory root) openStore;

  @override
  State<MyDiaryApp> createState() => _MyDiaryAppState();
}

class _MyDiaryAppState extends State<MyDiaryApp> {
  late String? _folder = widget.folder;
  final _navigator = GlobalKey<NavigatorState>();
  final _back = LockBack();

  @override
  void initState() {
    super.initState();
    // Avant le `MaterialApp` construit ensuite : servi en premier.
    WidgetsBinding.instance.addObserver(_back);
    if (_folder case final folder?) _prepare(folder);
  }

  void _prepare(String folder) =>
      widget.openStore(Directory(folder)).createStignore();

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(_back);
    super.dispose();
  }

  /// Fait de [path] le dossier du journal et revient à la liste. Renvoie un
  /// message si c'est refusé.
  Future<String?> _open(String path) async {
    // Le brouillon serait ensuite enregistré dans l'autre journal.
    if (_folder != null &&
        path != _folder &&
        await widget.drafts.read() != null) {
      return 'Un brouillon est en attente : reprenez-le ou abandonnez-le '
          'avant de changer de journal.';
    }
    await widget.device.saveFolder(path);
    if (!mounted) return null;
    _prepare(path);
    _navigator.currentState!.popUntil((route) => route.isFirst);
    setState(() => _folder = path);
    return null;
  }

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
      return await _open(path);
    } catch (e) {
      return 'Impossible de choisir le dossier : $e';
    }
  }

  @override
  Widget build(BuildContext context) {
    final folder = _folder;
    return MaterialApp(
      title: 'MyDiary',
      locale: const Locale('fr'),
      supportedLocales: const [Locale('fr')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      navigatorKey: _navigator,
      theme: carnetTheme(Brightness.light),
      darkTheme: carnetTheme(Brightness.dark),
      // Au-dessus du Navigator : dialogues et pages restent dessous.
      builder: (context, child) =>
          LockGate(device: widget.device, back: _back, child: child!),
      home: folder == null
          ? SetupScreen(onChoose: _choose)
          : ListScreen(
              key: ValueKey(folder),
              device: widget.device,
              index: widget.index,
              drafts: widget.drafts,
              store: widget.openStore(Directory(folder)),
              onChoose: _choose,
              onOpen: _open,
            ),
    );
  }
}
