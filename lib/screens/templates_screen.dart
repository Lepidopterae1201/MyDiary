import 'dart:io';
import 'dart:ui' show AppExitResponse;

import 'package:material_ui/material_ui.dart';

import '../journal_settings.dart';
import '../widgets.dart';

/// Créer, modifier, supprimer les modèles et choisir celui par défaut.
class TemplatesScreen extends StatefulWidget {
  const TemplatesScreen({super.key, required this.root});

  final Directory root;

  @override
  State<TemplatesScreen> createState() => _TemplatesScreenState();
}

class _TemplatesScreenState extends State<TemplatesScreen> {
  late final _settings = JournalSettings(widget.root);

  /// `null` : `journal.yaml` illisible, le défaut ne peut pas être changé.
  JournalConfig? _config;
  var _templates = <String, String>{};
  String? _message;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    final errors = <String>[];
    try {
      _config = _settings.read();
    } catch (e) {
      _config = null;
      errors.add('Réglages illisibles (.mydiary/journal.yaml) : $e');
    }
    try {
      _templates = _settings.templates();
    } catch (e) {
      _templates = {};
      errors.add('Modèles illisibles : $e');
    }
    _message = errors.isEmpty ? null : errors.join('\n');
  }

  /// Recharge, puis affiche [message] s'il y en a un.
  void _reload([String? message]) => setState(() {
    _load();
    if (message != null) _message = message;
  });

  Future<void> _edit(String? name) async {
    String? original;
    if (name != null) {
      // Relu : la liste a pu changer sur un autre appareil.
      try {
        original = _settings.templates()[name];
      } catch (e) {
        _reload('Échec : $e');
        return;
      }
      if (original == null) {
        _reload('Modèle introuvable : $name');
        return;
      }
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _TemplateEditor(
          settings: _settings,
          name: name,
          original: original,
        ),
      ),
    );
    if (mounted) _reload();
  }

  Future<void> _delete(String name) async {
    final ok = await confirm(
      context,
      'Supprimer le modèle « $name » ? Il ira dans la corbeille du journal.',
      'Supprimer',
    );
    if (!ok || !mounted) return;
    try {
      _settings.deleteTemplate(name);
      _reload();
    } catch (e) {
      _reload('Échec : $e');
    }
  }

  Future<void> _chooseDefault() async {
    final current = _config?.defaultTemplate;
    // '' : aucun ; `null` : fenêtre fermée sans choix.
    final choice = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Modèle par défaut'),
        children: [
          for (final (value, label) in [
            ('', 'Aucun'),
            for (final name in _templates.keys) (name, name),
          ])
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, value),
              child: Row(
                spacing: 12,
                children: [
                  Icon(
                    value == (current ?? '') ? Icons.check : null,
                    semanticLabel: value == (current ?? '') ? 'Choisi' : null,
                  ),
                  Text(label),
                ],
              ),
            ),
        ],
      ),
    );
    if (choice == null || !mounted) return;
    try {
      _settings.update(
        (c) => c..defaultTemplate = choice.isEmpty ? null : choice,
      );
      _reload();
    } catch (e) {
      _reload('Échec : $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final config = _config;
    final current = config?.defaultTemplate;
    return SettingsPage(
      title: 'Modèles',
      message: _message,
      actions: [
        IconButton(
          tooltip: 'Nouveau modèle',
          onPressed: () => _edit(null),
          icon: const Icon(Icons.add),
        ),
      ],
      children: [
        ListTile(
          enabled: config != null,
          leading: const Icon(Icons.star_outline),
          title: const Text('Modèle par défaut'),
          subtitle: Text(
            current == null
                ? 'Aucun'
                : _templates.containsKey(current)
                ? '« $current »'
                : 'Aucun (« $current » introuvable)',
          ),
          onTap: _chooseDefault,
        ),
        const Divider(),
        for (final name in _templates.keys)
          ListTile(
            title: Text(name),
            onTap: () => _edit(name),
            trailing: IconButton(
              tooltip: 'Supprimer « $name »',
              onPressed: () => _delete(name),
              icon: const Icon(Icons.delete_outline),
            ),
          ),
      ],
    );
  }
}

/// [name] `null` : création. Quitter avec un texte non enregistré est demandé.
class _TemplateEditor extends StatefulWidget {
  const _TemplateEditor({required this.settings, this.name, this.original});

  final JournalSettings settings;
  final String? name;

  /// Le texte lu à l'ouverture : seul lui peut être remplacé.
  final String? original;

  @override
  State<_TemplateEditor> createState() => _TemplateEditorState();
}

class _TemplateEditorState extends State<_TemplateEditor> {
  final _name = TextEditingController();
  late final _text = TextEditingController(text: widget.original);
  String? _message;

  /// Une seule question à la fois, même si Échap et la fermeture se suivent.
  bool _asking = false;

  // Fermer la fenêtre (PC) perdrait le texte tapé sans rien demander.
  late final _lifecycle = AppLifecycleListener(
    onExitRequested: () async => !_changed || await _askDiscard()
        ? AppExitResponse.exit
        : AppExitResponse.cancel,
  );

  @override
  void initState() {
    super.initState();
    _lifecycle;
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _name.dispose();
    _text.dispose();
    super.dispose();
  }

  bool get _changed =>
      _name.text.isNotEmpty || _text.text != (widget.original ?? '');

  void _save() {
    String message;
    try {
      widget.settings.saveTemplate(
        widget.name ?? _name.text.trim(),
        _text.text,
        original: widget.original,
      );
      Navigator.pop(context);
      return;
    } on TemplateChanged {
      message =
          'Ce modèle a changé ailleurs : votre texte n\'a pas été '
          'enregistré. Copiez-le avant de quitter.';
    } on FileSystemException catch (e) {
      // Sans erreur système : un refus de saveTemplate, déjà rédigé.
      message = e.osError == null ? e.message : 'Échec : $e';
    } catch (e) {
      message = 'Échec : $e';
    }
    setState(() => _message = message);
  }

  /// `true` si l'auteur abandonne ; `false` si une question est déjà posée.
  Future<bool> _askDiscard() async {
    if (_asking) return false;
    _asking = true;
    try {
      return await confirm(
        context,
        'Abandonner les modifications de ce modèle ?',
        'Abandonner',
        cancel: 'Continuer',
      );
    } finally {
      _asking = false;
    }
  }

  Future<void> _leave() async {
    // Lu ici, pas dans `canPop` : une frappe pas encore affichée compte.
    if ((!_changed || await _askDiscard()) && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _leave();
    },
    child: SettingsPage(
      title: widget.name ?? 'Nouveau modèle',
      message: _message,
      actions: [
        IconButton(
          tooltip: 'Enregistrer',
          onPressed: _save,
          icon: const Icon(Icons.check),
        ),
      ],
      children: [
        if (widget.name == null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              key: const Key('modele-nom'),
              controller: _name,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Nom'),
            ),
          ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: TextField(
            key: const Key('modele-texte'),
            controller: _text,
            autofocus: widget.name != null,
            maxLines: null,
            minLines: 8,
            keyboardType: TextInputType.multiline,
            decoration: const InputDecoration(
              labelText: 'Texte du modèle',
              alignLabelWithHint: true,
              border: OutlineInputBorder(),
            ),
          ),
        ),
      ],
    ),
  );
}
