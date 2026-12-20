import 'dart:async';
import 'dart:io';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../drafts.dart';
import '../entry.dart';
import '../journal_index.dart';
import '../journal_settings.dart';
import '../journal_store.dart';
import '../search.dart';
import '../theme.dart';
import '../widgets.dart';
import 'setup_screen.dart';

/// ISO 8601 avec décalage, à la seconde : `toIso8601String` l'omet.
String isoWithOffset(DateTime d) {
  String two(int n) => '$n'.padLeft(2, '0');
  final minutes = d.timeZoneOffset.inMinutes;
  final abs = minutes.abs();
  return '${d.toIso8601String().substring(0, 19)}'
      '${minutes < 0 ? '-' : '+'}${two(abs ~/ 60)}:${two(abs % 60)}';
}

const conflictMessage =
    'Le fichier a changé ailleurs : enregistré comme nouvelle entrée';

/// Ouvre l'éditeur sur [path], ou sur une nouvelle entrée. Un brouillon
/// existant est d'abord proposé ; repris, il remplace ce qui était demandé.
/// Renvoie `null` si rien n'a été enregistré.
Future<SaveResult?> openEditor(
  BuildContext context, {
  required JournalStore store,
  required Drafts drafts,
  required Device device,
  required JournalIndex index,
  String? path,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  void say(String text) =>
      messenger.showSnackBar(SnackBar(content: Text(text)));

  Draft? draft;
  try {
    // Obligatoire avant toute écriture, qui remplace le brouillon.
    draft = await drafts.read();
    if (!context.mounted) return null;
    if (draft != null) {
      final resume = await _askResume(context, draft);
      if (resume == null) return null;
      if (!resume) {
        await drafts.clear();
        draft = null;
      }
    }
  } catch (e) {
    say('Brouillon inaccessible : $e');
    return null;
  }

  // Sans réglages lisibles : ni suivis ni modèle, l'éditeur marche quand même.
  var trackers = <Tracker>[];
  String? defaultTemplate;
  try {
    final config = JournalSettings(store.root).read();
    trackers = config.trackers;
    defaultTemplate = config.defaultTemplate;
  } catch (e) {
    say('Liste des suivis illisible.');
  }
  var templates = <String, String>{};
  try {
    templates = JournalSettings(store.root).templates();
  } catch (e) {
    debugPrint('Modèles illisibles : $e');
  }

  if (draft == null) {
    if (path == null) {
      final template = templates[defaultTemplate];
      draft = Draft(
        Entry(date: isoWithOffset(DateTime.now()), body: template ?? ''),
        template: template,
      );
    } else {
      try {
        final original = await store.read(path);
        final entry = parseEntry(original);
        if (entry.raw) {
          say('Cette entrée est illisible : elle ne peut pas être modifiée.');
          return null;
        }
        draft = Draft(entry, path: path, original: original);
      } catch (e) {
        say('Lecture impossible : $e');
        return null;
      }
    }
  }
  // Propositions de saisie : sans elles, on écrit quand même.
  var rows = <IndexedEntry>[];
  try {
    rows = await index.select(index.indexedEntries).get();
  } catch (e) {
    debugPrint('Index illisible : $e');
  }
  if (!context.mounted) return null;
  final initial = draft;
  final result = await Navigator.of(context).push(
    MaterialPageRoute<SaveResult>(
      builder: (_) => EditScreen(
        store: store,
        drafts: drafts,
        device: device,
        draft: initial,
        tags: distinct(rows.expand((r) => r.tags)),
        people: distinct(rows.expand((r) => r.people)),
        trackers: trackers,
        templates: templates,
      ),
    ),
  );
  if (result != null && result.conflict) {
    say(conflictMessage);
  }
  return result;
}

/// `true` : reprendre ; `false` : abandonner ; `null` : ne rien faire.
Future<bool?> _askResume(BuildContext context, Draft draft) => showDialog<bool>(
  context: context,
  builder: (context) => AlertDialog(
    title: const Text('Un brouillon n\'a pas été enregistré'),
    content: Text(
      draft.entry.body,
      maxLines: 5,
      overflow: TextOverflow.ellipsis,
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(false),
        child: const Text('Abandonner'),
      ),
      TextButton(
        autofocus: true,
        onPressed: () => Navigator.of(context).pop(true),
        child: const Text('Reprendre'),
      ),
    ],
  ),
);

class EditScreen extends StatefulWidget {
  const EditScreen({
    super.key,
    required this.store,
    required this.drafts,
    required this.device,
    required this.draft,
    this.tags = const [],
    this.people = const [],
    this.trackers = const [],
    this.templates = const {},
  });

  final JournalStore store;
  final Drafts drafts;
  final Device device;
  final Draft draft;

  /// Étiquettes et personnes déjà présentes dans le journal.
  final List<String> tags;
  final List<String> people;

  /// Suivis définis dans `journal.yaml`.
  final List<Tracker> trackers;

  /// Nom → texte, proposés pour une nouvelle entrée.
  final Map<String, String> templates;

  @override
  State<EditScreen> createState() => _EditScreenState();
}

class _EditScreenState extends State<EditScreen> {
  late final Draft _draft = widget.draft;
  Entry get _entry => _draft.entry;

  late final _body = TextEditingController(text: _entry.body);

  /// Les suivis définis, puis les valeurs sans définition, gardées telles
  /// quelles. Un nombre dans le fichier reste un nombre même si le brouillon
  /// repris contient une saisie illisible.
  late final List<Tracker> _trackers = [
    ...widget.trackers,
    for (final MapEntry(:key, :value) in _entry.trackers.entries)
      if (!widget.trackers.any((t) => t.name == key))
        Tracker(
          name: key,
          type: value is num || _before?.trackers[key] is num
              ? TrackerType.number
              : TrackerType.text,
        ),
  ];

  /// L'entrée telle qu'à l'ouverture, ou `null` pour une nouvelle.
  late final Entry? _before = _draft.original == null
      ? null
      : parseEntry(_draft.original!);
  late final _trackerFields = {
    for (final t in _trackers)
      t.name: TextEditingController(
        text: switch (_entry.trackers[t.name]) {
          final num n => formatNumber(n),
          final v => v?.toString() ?? '',
        },
      ),
  };

  /// Le brouillon sur disque contient tout ce qui est à l'écran.
  bool _draftSaved = false;

  late final AppLifecycleListener _lifecycle;
  Timer? _timer;

  /// Des changements ne sont pas encore dans le brouillon.
  bool _dirty = false;

  /// Dernière écriture du brouillon : la quitter attend son résultat.
  Future<bool> _written = Future.value(true);

  /// Sélecteur de fichiers ouvert : enregistrer perdrait la sélection.
  bool _picking = false;

  /// Enregistrement ou départ en cours : ignore les doubles actions.
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        if (state != AppLifecycleState.resumed) _flush();
      },
      onExitRequested: () async {
        // Fermer malgré un échec d'écriture perdrait le texte.
        return await _flush() ? AppExitResponse.exit : AppExitResponse.cancel;
      },
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    _lifecycle.dispose();
    _body.dispose();
    for (final c in _trackerFields.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _say(String text) {
    if (!mounted) return;
    // Le message le plus récent remplace le précédent, sans attendre son tour.
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  void _changed() {
    _dirty = true;
    // Aussi pour le compteur de mots.
    setState(() => _draftSaved = false);
    _timer?.cancel();
    _timer = Timer(const Duration(seconds: 1), _flush);
  }

  /// Écrit le brouillon s'il a changé ; `false` si l'écriture a échoué.
  Future<bool> _flush() {
    _timer?.cancel();
    if (!_dirty) return _written;
    _dirty = false;
    return _written = _write();
  }

  /// Nouvelle entrée qui ne contient que le modèle, tel quel.
  bool get _intact =>
      _draft.path == null &&
      _draft.template != null &&
      _entry.body == _draft.template &&
      _entry.mood == null &&
      _entry.tags.isEmpty &&
      _entry.people.isEmpty &&
      _entry.trackers.isEmpty &&
      _draft.attachments.isEmpty;

  Future<bool> _write() async {
    try {
      // Intacte : rien à garder, un brouillon d'avant est effacé.
      final intact = _intact;
      await (intact ? widget.drafts.clear() : widget.drafts.write(_draft));
      if (mounted && !_dirty) setState(() => _draftSaved = !intact);
      return true;
    } catch (e) {
      _dirty = true;
      _say('Brouillon non enregistré : $e');
      return false;
    }
  }

  Future<void> _leave() async {
    if (_busy) return;
    setState(() => _busy = true);
    // En cas d'échec on reste : le texte n'existe qu'à l'écran.
    if (await _flush()) {
      if (mounted) Navigator.of(context).pop();
    } else if (mounted) {
      setState(() => _busy = false);
    }
  }

  /// Change le jour : l'heure et le décalage écrits sont conservés.
  Future<void> _pickDate() async {
    if (_busy) return;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final first = DateTime(1900);
    var current =
        DateTime.tryParse(_entry.date.split(RegExp('[T ]')).first) ?? today;
    if (current.isBefore(first)) current = first;
    if (current.isAfter(today)) current = today;
    final picked = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: first,
      lastDate: today,
    );
    if (picked == null || !mounted || _busy) return;
    final day = picked.toIso8601String().substring(0, 10);
    final date = _entry.date.isEmpty
        ? day
        : _entry.date.replaceFirst(RegExp(r'^[+-]?\d{4,6}-?\d\d-?\d\d'), day);
    if (date == _entry.date) return;
    _entry.date = date;
    _changed();
  }

  /// La date et l'heure écrites, sans le décalage : elles rangent et nomment
  /// une nouvelle entrée.
  /// En UTC : une heure sautée au passage à l'heure d'été y reste telle quelle.
  DateTime? get _wallClock {
    final match = RegExp(
      r'^(\d{4})-?(\d\d)-?(\d\d)(?:[T ](\d\d)(?::?(\d\d)(?::?(\d\d))?)?)?',
    ).firstMatch(_entry.date);
    if (match == null) return null;
    int part(int i) => int.parse(match[i] ?? '0');
    return DateTime.utc(part(1), part(2), part(3), part(4), part(5), part(6));
  }

  Future<void> _save() async {
    if (_busy || _picking) return;
    setState(() => _busy = true);
    // Le brouillon d'abord, au cas où l'appli serait tuée pendant la suite.
    await _flush();
    if (_intact) {
      if (mounted) Navigator.of(context).pop();
      return;
    }
    final missing = _draft.attachments.where((a) => !File(a).existsSync());
    final notNumber = _notNumber;
    SaveResult? result;
    if (notNumber != null) {
      _say('« $notNumber » n\'est pas un nombre.');
    } else if (missing.isNotEmpty) {
      _say(
        'Pièce jointe introuvable : ${missing.map(p.basename).join(', ')}. '
        'Retirez-la pour enregistrer.',
      );
    } else {
      try {
        result = await widget.store.save(
          entry: _entry,
          // Une copie de conflit reste nommée à l'instant présent.
          now: (_draft.path == null ? _wallClock : null) ?? DateTime.now(),
          path: _draft.path,
          original: _draft.original,
          attachments: [for (final a in _draft.attachments) File(a)],
        );
      } catch (e) {
        _say('Enregistrement impossible : $e. Le brouillon est conservé.');
      }
    }
    if (result == null) {
      if (mounted) setState(() => _busy = false);
      return;
    }
    _timer?.cancel();
    _dirty = false;
    try {
      await widget.drafts.clear();
    } catch (e) {
      _say('Entrée enregistrée, mais le brouillon n\'a pas été effacé : $e');
    }
    if (mounted) Navigator.of(context).pop(result);
  }

  /// Un suivi nombre dont la saisie n'est pas un nombre. Une valeur déjà
  /// dans le fichier, inchangée, ne bloque pas : l'auteur ne l'a pas tapée.
  String? get _notNumber {
    final before = _before;
    // Original devenu illisible : l'enregistrement le refusera et le dira.
    if (before != null && before.raw) return null;
    for (final t in _trackers) {
      final value = _entry.trackers[t.name];
      if (t.type == TrackerType.number &&
          value is String &&
          value != before?.trackers[t.name]) {
        return t.name;
      }
    }
    return null;
  }

  /// Une saisie illisible reste du texte : elle n'est pas perdue.
  void _setTracker(Tracker t, String text) {
    final typed = text.trim();
    if (typed.isEmpty) {
      _entry.trackers.remove(t.name);
    } else {
      _entry.trackers[t.name] = t.type == TrackerType.number
          ? parseNumber(typed) ?? typed
          : typed;
    }
    _changed();
  }

  Widget _trackerField(Tracker t) => TextField(
    key: Key('suivi-${t.name}'),
    controller: _trackerFields[t.name],
    readOnly: _busy,
    keyboardType: t.type == TrackerType.number
        ? const TextInputType.numberWithOptions(signed: true, decimal: true)
        : TextInputType.text,
    textCapitalization: TextCapitalization.sentences,
    decoration: InputDecoration(labelText: t.name, suffixText: t.unit),
    onChanged: (text) => _setTracker(t, text),
  );

  Future<void> _attach({bool images = false}) async {
    if (_picking) return;
    _picking = true;
    try {
      final files = await widget.device.pickFiles(images: images);
      if (!mounted || files.isEmpty) return;
      setState(() => _draft.attachments.addAll(files));
      _changed();
    } catch (e) {
      _say('Impossible de joindre le fichier : $e');
    } finally {
      _picking = false;
    }
  }

  /// Entoure la sélection de `||` ; sans sélection, insère `||||` et place le
  /// curseur au milieu.
  void _spoiler() {
    final text = _body.text;
    final sel = _body.selection;
    final a = sel.isValid ? sel.start : text.length;
    final b = sel.isValid ? sel.end : text.length;
    final next =
        '${text.substring(0, a)}||${text.substring(a, b)}||${text.substring(b)}';
    _body.value = TextEditingValue(
      text: next,
      selection: a == b
          ? TextSelection.collapsed(offset: a + 2)
          : TextSelection(baseOffset: a + 2, extentOffset: b + 2),
    );
    _entry.body = next;
    _changed();
  }

  /// [name] vide : aucun. Un texte resté tel quel est remplacé ; sinon le
  /// modèle s'ajoute à la fin et « Aucun » ne fait rien.
  void _useTemplate(String name) {
    final text = widget.templates[name];
    final body = _entry.body;
    String next;
    if (body == (_draft.template ?? '')) {
      next = text ?? '';
      _draft.template = text;
    } else if (text == null) {
      return;
    } else {
      next = '$body${body.endsWith('\n') ? '\n' : '\n\n'}$text';
    }
    _body.text = next;
    _entry.body = next;
    _changed();
  }

  int get _words => _entry.body
      .split('\n')
      .where((line) => !line.startsWith('!['))
      .expand((line) => line.split(RegExp(r'\s+')))
      .where((word) => word.contains(RegExp(r'[\p{L}\p{N}]', unicode: true)))
      .length;

  /// Ajoute des étiquettes ou des personnes, séparées par des virgules.
  /// [known] : valeurs du journal, proposées selon ce qui est tapé.
  Future<void> _addTo(
    String kind,
    List<String> known,
    List<String> list,
    ValueSetter<List<String>> set,
  ) async {
    if (_busy) return;
    var text = '';
    final taken = {for (final v in list) normalize(v)};
    final added = await showDialog<List<String>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialog) {
          final parts = text.split(',');
          final typed = normalize(parts.last.trim());
          final before = parts.sublist(0, parts.length - 1);
          final used = {...taken, for (final v in before) normalize(v.trim())};
          return AlertDialog(
            scrollable: true,
            title: Text('Ajouter : $kind'),
            content: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              spacing: 12,
              children: [
                TextField(
                  key: const Key('ajout'),
                  autofocus: true,
                  textCapitalization: kind == 'personne'
                      ? TextCapitalization.words
                      : TextCapitalization.none,
                  decoration: const InputDecoration(
                    helperText: 'Plusieurs : séparez par des virgules',
                  ),
                  onChanged: (v) => setDialog(() => text = v),
                  onSubmitted: (_) =>
                      Navigator.of(context).pop(text.split(',')),
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final value in known)
                      if (!used.contains(normalize(value)) &&
                          normalize(value).contains(typed))
                        ActionChip(
                          label: Text(value),
                          // Remplace le début tapé par la valeur choisie.
                          onPressed: () =>
                              Navigator.of(context).pop([...before, value]),
                        ),
                  ],
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Annuler'),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).pop(text.split(',')),
                child: const Text('Ajouter'),
              ),
            ],
          );
        },
      ),
    );
    if (added == null || !mounted) return;
    final all = [...list];
    for (final part in added) {
      final value = part.trim();
      if (value.isNotEmpty && !all.contains(value)) all.add(value);
    }
    set(all);
    _changed();
  }

  List<Widget> _chips(
    String kind,
    List<String> known,
    List<String> list,
    ValueSetter<List<String>> set, {
    Widget? avatar,
    String prefix = '',
  }) => [
    for (final value in list)
      InputChip(
        avatar: avatar,
        label: Text('$prefix$value'),
        deleteButtonTooltipMessage: 'Retirer $value',
        onDeleted: _busy
            ? null
            : () {
                set([...list]..remove(value));
                _changed();
              },
      ),
    ActionChip(
      label: Text('+ $kind'),
      onPressed: () => _addTo(kind, known, list, set),
    ),
  ];

  Widget _moodButton(int i) => IconButton(
    tooltip: 'Humeur $i sur 5',
    isSelected: _entry.mood == i,
    style: IconButton.styleFrom(
      backgroundColor: _entry.mood == i
          ? Theme.of(context).colorScheme.surfaceContainerHighest
          : null,
      side: _entry.mood == i
          ? BorderSide(color: Theme.of(context).colorScheme.primary, width: 2)
          : null,
    ),
    onPressed: _busy
        ? null
        : () {
            _entry.mood = _entry.mood == i ? null : i;
            _changed();
          },
    icon: MoodFace(i),
  );

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _leave();
    },
    child: CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): _save,
        const SingleActivator(LogicalKeyboardKey.escape): _leave,
      },
      // Une portée : le focus perdu reste sous les raccourcis.
      child: FocusScope(
        child: Scaffold(
          appBar: AppBar(
            leading: IconButton(
              tooltip: 'Retour',
              onPressed: _leave,
              icon: const BackButtonIcon(),
            ),
            actions: [
              if (_draftSaved)
                Center(
                  child: Text(
                    'Brouillon enregistré',
                    style: TextStyle(
                      fontSize: 14,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              IconButton(
                tooltip: 'Enregistrer',
                onPressed: _busy ? null : _save,
                icon: const Icon(Icons.check),
              ),
            ],
          ),
          body: Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(28, 8, 28, 24),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: contentWidth),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 20,
                        children: [
                          DateHeader(
                            _entry.date,
                            fallback: 'Entrée',
                            onTap: _pickDate,
                          ),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              for (var i = 1; i <= 5; i++) _moodButton(i),
                            ],
                          ),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              ..._chips(
                                'étiquette',
                                widget.tags,
                                _entry.tags,
                                (v) => _entry.tags = v,
                                prefix: '#',
                              ),
                              ..._chips(
                                'personne',
                                widget.people,
                                _entry.people,
                                (v) => _entry.people = v,
                                avatar: personIcon,
                              ),
                            ],
                          ),
                          ..._trackers.map(_trackerField),
                          const Divider(height: 1),
                          Semantics(
                            label: 'Texte',
                            child: TextField(
                              key: const Key('texte'),
                              controller: _body,
                              readOnly: _busy,
                              autofocus: true,
                              minLines: 10,
                              maxLines: null,
                              textCapitalization: TextCapitalization.sentences,
                              style: proseStyle(context),
                              decoration: const InputDecoration.collapsed(
                                hintText: 'Racontez votre journée…',
                              ),
                              onChanged: (text) {
                                _entry.body = text;
                                _changed();
                              },
                            ),
                          ),
                          for (final (i, path) in _draft.attachments.indexed)
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: const Icon(Icons.attach_file),
                              title: Text(p.basename(path)),
                              subtitle: File(path).existsSync()
                                  ? null
                                  : const Text('Fichier introuvable'),
                              trailing: IconButton(
                                tooltip: 'Retirer ${p.basename(path)}',
                                icon: const Icon(Icons.close),
                                onPressed: _busy
                                    ? null
                                    : () {
                                        _draft.attachments.removeAt(i);
                                        _changed();
                                      },
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const Divider(height: 1),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 24, 4),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          IconButton(
                            tooltip: 'Joindre un fichier',
                            onPressed: _busy ? null : _attach,
                            icon: const Icon(Icons.attach_file),
                          ),
                          IconButton(
                            tooltip: 'Joindre une image',
                            onPressed: _busy
                                ? null
                                : () => _attach(images: true),
                            icon: const Icon(Icons.image_outlined),
                          ),
                          IconButton(
                            tooltip: 'Spoiler',
                            onPressed: _busy ? null : _spoiler,
                            icon: const Icon(Icons.visibility_off_outlined),
                          ),
                          if (_draft.path == null)
                            PopupMenuButton<String>(
                              tooltip: 'Modèle',
                              enabled: !_busy,
                              icon: const Icon(Icons.description_outlined),
                              onSelected: _useTemplate,
                              itemBuilder: (_) => [
                                for (final name in widget.templates.keys)
                                  PopupMenuItem(value: name, child: Text(name)),
                                const PopupMenuItem(
                                  value: '',
                                  child: Text('Aucun'),
                                ),
                              ],
                            ),
                        ],
                      ),
                      Text(
                        '$_words ${_words > 1 ? 'mots' : 'mot'}',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
