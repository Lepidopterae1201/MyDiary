import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../backup.dart';
import '../reminder.dart';
import '../theme.dart';
import 'appearance_screen.dart';
import 'list_screen.dart';
import 'setup_screen.dart';
import 'templates_screen.dart';
import 'trackers_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.device,
    required this.root,
    required this.onChoose,
    required this.onOpen,
    required this.onRemind,
  });

  final Device device;

  /// Dossier du journal.
  final Directory root;

  /// Choisit un autre dossier ; renvoie un message d'erreur, ou `null`.
  final Future<String?> Function() onChoose;

  /// Ouvre ce dossier comme journal ; renvoie un message si c'est refusé.
  final Future<String?> Function(String path) onOpen;

  /// Reprogramme le rappel d'après le journal (appelé à chaque réglage).
  final Future<void> Function() onRemind;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _busy = false;
  String? _message;
  DateTime? _last;
  String? _folder;
  bool _lock = false;
  static const _inexactNote =
      'Alarmes exactes non autorisées : l\'heure peut varier de '
      'quelques minutes.';
  ReminderSettings _reminder = const ReminderSettings();
  String? _reminderNote;

  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _read() async {
    final date = await widget.device.lastBackup();
    final folder = await widget.device.backupFolder();
    final lock = await widget.device.lockEnabled();
    final reminder = await widget.device.reminderSettings();
    String? note;
    if (reminder.enabled && widget.device.canRemind) {
      if (!await widget.device.notificationsAllowed()) {
        note =
            'Notifications refusées : autorisez-les dans les réglages '
            'd\'Android';
      } else if (!await widget.device.canScheduleExactReminders()) {
        note = _inexactNote;
      }
    }
    if (mounted) {
      setState(() {
        _reminderNote = note;
        _reminder = reminder;
        _last = date;
        _folder = folder;
        _lock = lock;
      });
    }
  }

  Future<void> _saveReminder(ReminderSettings s, [String? note]) async {
    await widget.device.saveReminderSettings(s);
    if (!mounted) return;
    setState(() {
      _reminder = s;
      _reminderNote = note;
    });
    await widget.onRemind();
  }

  Future<void> _toggleReminder(bool on) async {
    if (!on) return _saveReminder(ReminderSettings(minutes: _reminder.minutes));
    // Les permissions ne sont demandées qu'ici, à l'activation.
    ReminderPermission permission;
    try {
      permission = await widget.device.requestReminderPermission();
    } catch (_) {
      permission = ReminderPermission.denied;
    }
    if (!mounted) return;
    if (permission == ReminderPermission.denied) {
      setState(
        () => _reminderNote =
            'Notifications refusées : autorisez-les pour MyDiary dans les '
            'réglages d\'Android.',
      );
      return;
    }
    await _saveReminder(
      ReminderSettings(enabled: true, minutes: _reminder.minutes),
      permission == ReminderPermission.grantedInexact ? _inexactNote : null,
    );
  }

  Future<void> _pickReminderTime() async {
    final at = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: _reminder.minutes ~/ 60,
        minute: _reminder.minutes % 60,
      ),
      initialEntryMode: TimePickerEntryMode.input,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (at == null) return;
    await _saveReminder(
      ReminderSettings(
        enabled: _reminder.enabled,
        minutes: at.hour * 60 + at.minute,
      ),
      _reminderNote,
    );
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

  /// Activer, désactiver ou changer le code demande toujours de s'identifier.
  /// Sur PC, les codes sont demandés avant [_run] : pendant la saisie, rien
  /// n'est en cours.
  Future<void> _toggleLock() async {
    final device = widget.device;
    // L'interrupteur peut précéder la lecture des réglages : un code existant
    // ne doit pas être remplacé sans l'ancien.
    bool? enabled;
    await _run(() async {
      enabled = await device.lockEnabled();
      return null;
    });
    if (enabled == null || !mounted) return;
    final on = !enabled!;
    String? code;
    if (!device.systemAuth) {
      code = on
          ? await _codeDialog('Nouveau code', confirm: true)
          : await _codeDialog('Code actuel', confirm: false);
      if (code == null) return;
    }
    await _run(() async {
      if (device.systemAuth) {
        if (on && !await device.canAuthenticate()) {
          return 'Définissez d\'abord un verrouillage d\'écran sur le '
              'téléphone (code, schéma ou empreinte).';
        }
        if (!await device.authenticate()) return 'Non confirmé.';
        await device.setLockEnabled(on);
      } else if (on) {
        await device.setCode(code!);
      } else {
        if (!await device.checkCode(code!)) return 'Code incorrect.';
        await device.setLockEnabled(false);
      }
      try {
        await device.setSecureScreen(on);
      } catch (e) {
        // Le réglage est déjà écrit : il doit être relu.
        debugPrint('Écran sécurisé indisponible : $e');
      }
      await _read();
      return on ? 'Verrou activé.' : 'Verrou désactivé.';
    });
  }

  Future<void> _changeCode() async {
    if (_busy) return;
    final current = await _codeDialog('Code actuel', confirm: false);
    if (current == null) return;
    var ok = false;
    await _run(() async {
      ok = await widget.device.checkCode(current);
      return ok ? null : 'Code incorrect.';
    });
    if (!ok || !mounted) return;
    final code = await _codeDialog('Nouveau code', confirm: true);
    if (code == null) return;
    await _run(() async {
      await widget.device.setCode(code);
      return 'Code changé.';
    });
  }

  void _open(Widget screen) =>
      Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => screen));

  /// Un code, tapé deux fois si [confirm] ; `null` si annulé.
  Future<String?> _codeDialog(String label, {required bool confirm}) =>
      showDialog<String>(
        context: context,
        builder: (context) => _CodeDialog(label: label, confirm: confirm),
      );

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
                    SwitchListTile(
                      value: _lock,
                      onChanged: _busy ? null : (_) => _toggleLock(),
                      secondary: const Icon(Icons.lock_outline),
                      title: const Text('Verrouiller l\'appli'),
                      subtitle: Text(
                        widget.device.systemAuth
                            ? 'Empreinte, visage ou code du téléphone, à '
                                  'l\'ouverture et après 1 min en arrière-plan.'
                            : 'Code de l\'appli, à l\'ouverture, après 5 min '
                                  'sans activité ou avec Ctrl+L.',
                      ),
                    ),
                    if (_lock && !widget.device.systemAuth)
                      ListTile(
                        enabled: !_busy,
                        leading: const Icon(Icons.password),
                        title: const Text('Changer le code'),
                        onTap: _changeCode,
                      ),
                    if (message != null)
                      Semantics(
                        liveRegion: true,
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Text(message),
                        ),
                      ),
                    // En dernier : le message du travail en cours reste visible.
                    ListTile(
                      enabled: !_busy,
                      leading: const Icon(Icons.palette_outlined),
                      title: const Text('Apparence'),
                      subtitle: const Text('Thème, couleur, police, taille'),
                      onTap: () => _open(const AppearanceScreen()),
                    ),
                    SwitchListTile(
                      value: _reminder.enabled && widget.device.canRemind,
                      onChanged: widget.device.canRemind
                          ? _toggleReminder
                          : null,
                      secondary: const Icon(Icons.notifications_outlined),
                      title: const Text('Rappel du soir'),
                      subtitle: Text(
                        !widget.device.canRemind
                            ? 'Disponible sur le téléphone'
                            : _reminderNote ??
                                  'Une notification chaque soir, sauf si '
                                      'vous avez déjà écrit ce jour-là.',
                      ),
                    ),
                    if (widget.device.canRemind)
                      ListTile(
                        enabled: _reminder.enabled,
                        leading: const Icon(Icons.schedule),
                        title: const Text('Heure du rappel'),
                        subtitle: Text(
                          '${(_reminder.minutes ~/ 60).toString().padLeft(2, '0')}'
                          ':${(_reminder.minutes % 60).toString().padLeft(2, '0')}',
                        ),
                        onTap: _pickReminderTime,
                      ),
                    ListTile(
                      enabled: !_busy,
                      leading: const Icon(Icons.checklist),
                      title: const Text('Suivis'),
                      subtitle: const Text('Dépenses, repas, sport…'),
                      onTap: () => _open(TrackersScreen(root: widget.root)),
                    ),
                    ListTile(
                      enabled: !_busy,
                      leading: const Icon(Icons.description_outlined),
                      title: const Text('Modèles'),
                      subtitle: const Text('Le texte d\'une nouvelle entrée'),
                      onTap: () => _open(TemplatesScreen(root: widget.root)),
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

/// Ses champs vivent avec lui : libérés après l'animation de fermeture.
class _CodeDialog extends StatefulWidget {
  const _CodeDialog({required this.label, required this.confirm});

  final String label;
  final bool confirm;

  @override
  State<_CodeDialog> createState() => _CodeDialogState();
}

class _CodeDialogState extends State<_CodeDialog> {
  final _first = TextEditingController(), _second = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _first.dispose();
    _second.dispose();
    super.dispose();
  }

  void _submit() {
    if (widget.confirm && _first.text.runes.length < 4) {
      setState(() => _error = 'Au moins 4 caractères.');
    } else if (widget.confirm && _first.text != _second.text) {
      setState(() => _error = 'Les deux codes diffèrent.');
    } else {
      Navigator.pop(context, _first.text);
    }
  }

  TextField _field(TextEditingController c, String label, bool auto) =>
      TextField(
        controller: c,
        autofocus: auto,
        obscureText: true,
        autocorrect: false,
        enableSuggestions: false,
        decoration: InputDecoration(labelText: label),
        onSubmitted: (_) => _submit(),
      );

  @override
  Widget build(BuildContext context) {
    final error = _error;
    return AlertDialog(
      title: Text(widget.confirm ? 'Code de l\'appli' : 'Confirmer'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          _field(_first, widget.label, true),
          if (widget.confirm) _field(_second, 'Confirmer le code', false),
          if (error != null) Semantics(liveRegion: true, child: Text(error)),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Annuler'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Valider')),
      ],
    );
  }
}
