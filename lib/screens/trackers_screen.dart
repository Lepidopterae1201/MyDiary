import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../journal_settings.dart';
import '../widgets.dart';

class _Taken implements Exception {}

/// Créer et supprimer les suivis de `journal.yaml`. Pas de renommage.
class TrackersScreen extends StatefulWidget {
  const TrackersScreen({super.key, required this.root});

  final Directory root;

  @override
  State<TrackersScreen> createState() => _TrackersScreenState();
}

class _TrackersScreenState extends State<TrackersScreen> {
  late final _settings = JournalSettings(widget.root);

  /// `null` : `journal.yaml` illisible, rien ne doit l'écraser.
  List<Tracker>? _trackers;
  String? _message;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    try {
      _trackers = _settings.read().trackers;
    } catch (e) {
      _trackers = null;
      _message = 'Liste des suivis illisible (.mydiary/journal.yaml) : $e';
    }
  }

  /// Message d'erreur, ou `null` si [tracker] est écrit.
  String? _add(Tracker tracker) {
    try {
      final lower = tracker.name.toLowerCase();
      _settings.update((c) {
        // Relu juste avant l'écriture : un autre appareil a pu l'ajouter.
        if (c.trackers.any((t) => t.name.toLowerCase() == lower)) {
          throw _Taken();
        }
        return c..trackers.add(tracker);
      });
    } on _Taken {
      return 'Ce suivi existe déjà.';
    } catch (e) {
      return 'Échec : $e';
    }
    setState(() {
      _message = null;
      _load();
    });
    return null;
  }

  Future<void> _delete(Tracker tracker) async {
    final ok = await confirm(
      context,
      'Supprimer le suivi « ${tracker.name} » ? Les valeurs déjà saisies '
          'restent dans les entrées.',
      'Supprimer',
    );
    if (!ok || !mounted) return;
    String? message;
    try {
      _settings.update(
        (c) => c..trackers.removeWhere((t) => t.name == tracker.name),
      );
    } catch (e) {
      message = 'Échec : $e';
    }
    setState(() {
      _load();
      _message = message;
    });
  }

  @override
  Widget build(BuildContext context) {
    final trackers = _trackers;
    return SettingsPage(
      title: 'Suivis',
      message: _message,
      actions: [
        if (trackers != null)
          IconButton(
            tooltip: 'Ajouter un suivi',
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => _TrackerDialog(onAdd: _add),
            ),
            icon: const Icon(Icons.add),
          ),
      ],
      children: [
        if (trackers != null && trackers.isEmpty)
          const ListTile(title: Text('Aucun suivi.')),
        for (final t in trackers ?? <Tracker>[])
          ListTile(
            title: Text(t.name),
            subtitle: Text(
              t.type == TrackerType.text
                  ? 'Texte'
                  : t.unit == null
                  ? 'Nombre'
                  : 'Nombre, en ${t.unit}',
            ),
            trailing: IconButton(
              tooltip: 'Supprimer « ${t.name} »',
              onPressed: () => _delete(t),
              icon: const Icon(Icons.delete_outline),
            ),
          ),
      ],
    );
  }
}

/// Reste ouverte tant que [onAdd] renvoie une erreur : rien de tapé ne se perd.
class _TrackerDialog extends StatefulWidget {
  const _TrackerDialog({required this.onAdd});

  final String? Function(Tracker) onAdd;

  @override
  State<_TrackerDialog> createState() => _TrackerDialogState();
}

class _TrackerDialogState extends State<_TrackerDialog> {
  final _name = TextEditingController(), _unit = TextEditingController();
  var _type = TrackerType.number;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _unit.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _name.text.trim();
    final unit = _unit.text.trim();
    final error = name.isEmpty
        ? 'Donnez un nom au suivi.'
        : widget.onAdd(
            Tracker(
              name: name,
              type: _type,
              unit: _type == TrackerType.number && unit.isNotEmpty
                  ? unit
                  : null,
            ),
          );
    if (error == null) {
      Navigator.pop(context);
    } else {
      setState(() => _error = error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final error = _error;
    return AlertDialog(
      title: const Text('Nouveau suivi'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          TextField(
            key: const Key('suivi-nom'),
            controller: _name,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Nom'),
            onSubmitted: (_) => _submit(),
          ),
          SegmentedButton<TrackerType>(
            segments: const [
              ButtonSegment(value: TrackerType.number, label: Text('Nombre')),
              ButtonSegment(value: TrackerType.text, label: Text('Texte')),
            ],
            selected: {_type},
            onSelectionChanged: (s) => setState(() => _type = s.single),
          ),
          if (_type == TrackerType.number)
            TextField(
              key: const Key('suivi-unite'),
              controller: _unit,
              decoration: const InputDecoration(
                labelText: 'Unité (facultative)',
              ),
              onSubmitted: (_) => _submit(),
            ),
          if (error != null) Semantics(liveRegion: true, child: Text(error)),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Annuler'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Ajouter')),
      ],
    );
  }
}
