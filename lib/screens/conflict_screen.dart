import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../entry.dart';
import '../journal_store.dart';
import '../theme.dart';
import '../widgets.dart';
import 'list_screen.dart';

const _changedMessage = 'Cette entrée a changé : relisez les deux versions.';

typedef _Version = ({String text, Entry entry, DateTime modified});

/// Les deux versions d'une entrée ; rend `true` si le conflit est résolu.
class ConflictScreen extends StatefulWidget {
  const ConflictScreen({
    super.key,
    required this.store,
    required this.conflict,
  });

  final JournalStore store;
  final Conflict conflict;

  @override
  State<ConflictScreen> createState() => _ConflictScreenState();
}

class _ConflictScreenState extends State<ConflictScreen> {
  late Future<(_Version?, _Version)> _loaded = _load();
  bool _busy = false;

  Future<_Version> _version(String path) async {
    final text = await widget.store.read(path);
    return (
      text: text,
      entry: parseEntry(text),
      modified: File(p.join(widget.store.root.path, path)).lastModifiedSync(),
    );
  }

  /// L'original est `null` s'il n'existe plus.
  Future<(_Version?, _Version)> _load() async {
    _Version? original;
    try {
      original = await _version(widget.conflict.original);
    } on FileSystemException {
      final path = p.join(widget.store.root.path, widget.conflict.original);
      // Présent mais illisible : rien à proposer.
      if (FileSystemEntity.typeSync(path) != FileSystemEntityType.notFound) {
        rethrow;
      }
    }
    return (original, await _version(widget.conflict.copy));
  }

  Future<void> _resolve(Keep keep, _Version? original, _Version copy) async {
    if (_busy) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    void say(String text) =>
        messenger.showSnackBar(SnackBar(content: Text(text)));
    try {
      await widget.store.resolve(
        widget.conflict,
        keep,
        seenOriginal: original?.text,
        seenCopy: copy.text,
      );
      if (mounted) Navigator.of(context).pop(true);
      return;
    } on ConflictChanged {
      say(_changedMessage);
    } catch (e) {
      say('Résolution impossible : $e');
    }
    if (!mounted) return;
    // La copie a disparu : plus rien à résoudre ici.
    if (!File(p.join(widget.store.root.path, widget.conflict.copy))
        .existsSync()) {
      Navigator.of(context).pop(false);
      return;
    }
    setState(() {
      _loaded = _load();
    });
    // Les boutons restent inactifs tant que l'ancien texte est affiché.
    await _loaded.then((_) {}, onError: (_) {});
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    void back() => Navigator.of(context).maybePop();
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): back},
      child: Focus(
        autofocus: true,
        child: Scaffold(
          appBar: AppBar(
            leading: IconButton(
              tooltip: 'Retour',
              onPressed: back,
              icon: const BackButtonIcon(),
            ),
          ),
          body: FutureBuilder(
            future: _loaded,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      'Lecture impossible.\n${widget.conflict.copy}',
                      textAlign: TextAlign.center,
                    ),
                  ),
                );
              }
              final data = snapshot.data;
              return data == null ? const SizedBox() : _body(data.$1, data.$2);
            },
          ),
        ),
      ),
    );
  }

  Widget _body(_Version? original, _Version copy) {
    Widget button(String label, Keep keep) => OutlinedButton(
      onPressed: _busy ? null : () => _resolve(keep, original, copy),
      child: Text(label),
    );
    final versions = [
      if (original != null)
        _column(original, [button('Garder celle-ci', Keep.original)]),
      _column(copy, [
        button('Garder celle-ci', Keep.copy),
        if (original == null) button('Mettre à la corbeille', Keep.original),
      ]),
    ];
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 2 * contentWidth),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 24,
            children: [
              LayoutBuilder(
                builder: (context, box) =>
                    MediaQuery.sizeOf(context).width >= 700
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 24,
                        children: [
                          for (final v in versions) Expanded(child: v),
                        ],
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 32,
                        children: versions,
                      ),
              ),
              if (original != null)
                Center(child: button('Garder les deux', Keep.both)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _column(_Version version, List<Widget> actions) {
    final (text: _, :entry, :modified) = version;
    final mood = entry.mood;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Semantics(
            header: true,
            child: Text(
              'Modifiée le ${formatDate(modified.toIso8601String())}',
              style: TextStyle(color: Theme.of(context).colorScheme.primary),
            ),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (entry.favorite)
                const Icon(Icons.star, semanticLabel: 'Favori'),
              if (mood != null) ...[MoodFace(mood), Text(moodLabels[mood - 1])],
              for (final t in entry.tags) Chip(label: Text('#$t')),
              for (final name in entry.people)
                Chip(avatar: personIcon, label: Text(name)),
            ],
          ),
          const Divider(height: 1),
          Text(entry.body, style: proseStyle(context)),
          Wrap(spacing: 8, runSpacing: 8, children: actions),
        ],
      ),
    );
  }
}
