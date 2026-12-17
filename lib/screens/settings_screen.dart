import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../backup.dart';
import '../theme.dart';
import 'list_screen.dart';
import 'setup_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.device,
    required this.root,
    required this.onChoose,
    required this.onOpen,
  });

  final Device device;

  /// Dossier du journal.
  final Directory root;

  /// Choisit un autre dossier ; renvoie un message d'erreur, ou `null`.
  final Future<String?> Function() onChoose;

  /// Ouvre ce dossier comme journal ; renvoie un message si c'est refusé.
  final Future<String?> Function(String path) onOpen;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _busy = false;
  String? _message;
  DateTime? _last;
  String? _folder;

  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _read() async {
    final date = await widget.device.lastBackup();
    final folder = await widget.device.backupFolder();
    if (mounted) {
      setState(() {
        _last = date;
        _folder = folder;
      });
    }
  }

  /// Un seul travail à la fois ; [job] renvoie le message à afficher.
  Future<void> _run(Future<String?> Function() job) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    String? message;
    try {
      message = await job();
    } on BackupException catch (e) {
      message = e.message;
    } catch (e) {
      message = 'Échec : $e';
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _message = message;
      });
    }
  }

  Future<void> _backup() => _run(() async {
    final device = widget.device;
    await device.ensureAccess();
    var dest = await device.backupFolder();
    if (dest == null || dest.isEmpty || !Directory(dest).existsSync()) {
      dest = await device.pickUsableFolder('Dossier des sauvegardes');
      if (dest == null) return null;
    }
    final File file;
    try {
      file = await createBackup(widget.root, Directory(dest), DateTime.now());
    } catch (_) {
      // Sinon un dossier refusé resterait le seul proposé.
      await device.saveBackupFolder('');
      await _read();
      rethrow;
    }
    await device.saveBackupFolder(dest);
    await device.saveLastBackup(DateTime.now());
    await _read();
    return 'Sauvegarde enregistrée : ${file.path}';
  });

  Future<void> _changeFolder() => _run(() async {
    final dest = await widget.device.pickUsableFolder(
      'Dossier des sauvegardes',
    );
    if (dest == null) return null;
    if (isWithin(dest, widget.root.path)) {
      throw BackupException('La destination ne peut pas être dans le journal.');
    }
    await widget.device.saveBackupFolder(dest);
    await _read();
    return null;
  });

  Future<void> _restore() async {
    String? restored;
    await _run(() async {
      final device = widget.device;
      await device.ensureAccess();
      final archive = await device.pickArchive();
      if (archive == null || !mounted) return null;
      final proceed = await _confirm(
        'Choisissez un dossier vide : le journal y sera restauré, '
            'rien ne sera écrasé.',
        'Choisir le dossier',
      );
      if (!proceed) return null;
      final target = await device.pickUsableFolder(
        'Dossier vide pour la restauration',
      );
      if (target == null) return null;
      // Chaque entrée y serait en double.
      if (isWithin(target, widget.root.path)) {
        throw BackupException(
          'Le dossier de restauration ne peut pas être dans le journal.',
        );
      }
      await restoreBackup(File(archive), Directory(target));
      restored = target;
      return 'Sauvegarde restaurée dans $target';
    });
    final target = restored;
    if (target == null || !mounted) return;
    final open = await _confirm(
      'Sauvegarde restaurée dans $target. L\'ouvrir comme journal ?',
      'Ouvrir',
    );
    if (open && mounted) {
      await _run(() => widget.onOpen(target));
    }
  }

  Future<bool> _confirm(String text, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          content: Text(text),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Annuler'),
            ),
            FilledButton(
              autofocus: true,
              onPressed: () => Navigator.pop(context, true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;

  @override
  Widget build(BuildContext context) {
    final last = _last;
    final message = _message;
    final folder = _folder;
    // Quitter pendant le travail perdrait son résultat.
    return PopScope(
      canPop: !_busy,
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () =>
              Navigator.of(context).maybePop(),
        },
        // Une portée : le focus perdu reste sous les raccourcis.
        child: FocusScope(
          autofocus: true,
          child: Scaffold(
            appBar: AppBar(title: const Text('Réglages')),
            body: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: contentWidth),
                child: ListView(
                  children: [
                    if (_busy)
                      const LinearProgressIndicator(
                        semanticsLabel: 'Travail en cours',
                      ),
                    ListTile(
                      autofocus: true,
                      enabled: !_busy,
                      leading: const Icon(Icons.save_outlined),
                      title: const Text('Sauvegarder maintenant'),
                      subtitle: Text(
                        '${last == null ? 'Aucune sauvegarde.' : 'Dernière sauvegarde : ${formatDate(last.toIso8601String())}'}\n'
                        'Dossier : ${folder == null || folder.isEmpty ? 'à choisir' : folder}',
                      ),
                      onTap: _backup,
                    ),
                    ListTile(
                      enabled: !_busy,
                      leading: const Icon(Icons.drive_folder_upload_outlined),
                      title: const Text('Changer le dossier des sauvegardes'),
                      onTap: _changeFolder,
                    ),
                    ListTile(
                      enabled: !_busy,
                      leading: const Icon(Icons.restore),
                      title: const Text('Restaurer une sauvegarde'),
                      onTap: _restore,
                    ),
                    ListTile(
                      enabled: !_busy,
                      leading: const Icon(Icons.folder_outlined),
                      title: const Text('Changer le dossier du journal'),
                      subtitle: Text(widget.root.path),
                      onTap: () => _run(widget.onChoose),
                    ),
                    if (message != null)
                      Semantics(
                        liveRegion: true,
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Text(message),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
