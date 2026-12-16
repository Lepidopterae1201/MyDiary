import 'dart:io';

// `flutter_markdown_plus` lit le thème de `flutter/material`, pas celui de
// `material_ui` : il faut lui en fournir un.
// ignore: deprecated_member_use
import 'package:flutter/material.dart' as fm;
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../drafts.dart';
import '../entry.dart';
import '../journal_store.dart';
import 'edit_screen.dart';
import 'list_screen.dart';
import 'setup_screen.dart';

/// Le fichier désigné par [uri] s'il est relatif et reste dans [dir], liens
/// symboliques compris. Tout le reste (réseau, `data:`, absolu) : `null`.
File? localImage(String dir, Uri uri) {
  if (uri.hasScheme || uri.hasAuthority) return null;
  try {
    final relative = Uri.decodeComponent(uri.path);
    // Dart tronque un chemin à l'octet nul.
    if (p.isAbsolute(relative) || relative.contains('\x00')) return null;
    final path = p.normalize(p.join(dir, relative));
    if (!p.isWithin(dir, path)) return null;
    // Lève si le fichier n'existe pas.
    final real = File(path).resolveSymbolicLinksSync();
    if (!p.isWithin(Directory(dir).resolveSymbolicLinksSync(), real)) {
      return null;
    }
    return File(real);
  } on Object {
    // Encodage invalide (ArgumentError) ou fichier absent.
    return null;
  }
}

class ReadScreen extends StatefulWidget {
  const ReadScreen({
    super.key,
    required this.store,
    required this.drafts,
    required this.device,
    required this.path,
    required this.title,
    required this.onChanged,
  });

  final JournalStore store;
  final String path;
  final String title;
  final Drafts drafts;
  final Device device;

  /// Après un enregistrement ou une suppression : met la liste à jour.
  final Future<void> Function() onChanged;

  @override
  State<ReadScreen> createState() => _ReadScreenState();
}

class _ReadScreenState extends State<ReadScreen> {
  /// Change après un conflit : l'entrée enregistrée est un autre fichier.
  late String _path = widget.path;
  late Future<(Entry, List<File>)> _loaded = _load();
  bool _busy = false;

  Future<(Entry, List<File>)> _load() async => (
    parseEntry(await widget.store.read(_path)),
    widget.store.attachmentsOf(_path),
  );

  Future<void> _edit() async {
    if (_busy) return;
    _busy = true;
    try {
      final result = await openEditor(
        context,
        store: widget.store,
        drafts: widget.drafts,
        device: widget.device,
        path: _path,
      );
      if (result == null) return;
      await widget.onChanged();
      if (mounted) {
        setState(() {
          _path = result.path;
          _loaded = _load();
        });
      }
    } finally {
      _busy = false;
    }
  }

  Future<void> _delete() async {
    if (_busy) return;
    _busy = true;
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Supprimer cette entrée ?'),
          content: const Text(
            'Elle sera déplacée dans la corbeille du journal.',
          ),
          actions: [
            TextButton(
              autofocus: true,
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Annuler'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Supprimer'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      var deleted = false;
      try {
        await widget.store.delete(_path);
        deleted = true;
      } catch (e) {
        messenger.showSnackBar(
          SnackBar(content: Text('Suppression impossible : $e')),
        );
      }
      // Même après un échec : le fichier a pu partir sans son dossier.
      await widget.onChanged();
      if (deleted && mounted) Navigator.of(context).pop();
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    void back() => Navigator.of(context).maybePop();
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): back},
      child: Focus(
        autofocus: true,
        child: FutureBuilder(
          future: _loaded,
          builder: (context, snapshot) {
            final data = snapshot.data;
            final date = data?.$1.date ?? '';
            return Scaffold(
              appBar: AppBar(
                leading: IconButton(
                  tooltip: 'Retour',
                  onPressed: back,
                  icon: const BackButtonIcon(),
                ),
                title: Text(date.isEmpty ? widget.title : formatDate(date)),
                actions: [
                  if (data != null && !data.$1.raw)
                    IconButton(
                      tooltip: 'Modifier',
                      onPressed: _edit,
                      icon: const Icon(Icons.edit),
                    ),
                  IconButton(
                    tooltip: 'Supprimer',
                    onPressed: _delete,
                    icon: const Icon(Icons.delete),
                  ),
                ],
              ),
              body: snapshot.hasError
                  ? const Center(child: Text('Lecture impossible.'))
                  : data == null
                  ? const SizedBox()
                  : SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 16,
                        children: _content(context, data.$1, data.$2),
                      ),
                    ),
            );
          },
        ),
      ),
    );
  }

  List<Widget> _content(
    BuildContext context,
    Entry entry,
    List<File> attachments,
  ) {
    if (entry.raw) return [Text(entry.body)];
    final theme = Theme.of(context);
    final dir = p.join(widget.store.root.path, p.dirname(_path));
    return [
      if (entry.mood != null) Text('Humeur : ${entry.mood}/5'),
      fm.Theme(
        data: fm.ThemeData(
          brightness: theme.brightness,
          colorSchemeSeed: theme.colorScheme.primary,
        ),
        // Sans `onTapLink`, toucher un lien n'ouvre rien.
        child: MarkdownBody(
          data: entry.body,
          imageBuilder: (uri, title, alt) {
            final missing = Text('[image non affichée : ${alt ?? ''}]');
            final file = localImage(dir, uri);
            if (file == null) return missing;
            return Image.file(
              file,
              // Une photo en pleine taille peut saturer la mémoire.
              cacheWidth:
                  (MediaQuery.sizeOf(context).width *
                          MediaQuery.devicePixelRatioOf(context))
                      .round(),
              semanticLabel: alt,
              errorBuilder: (_, _, _) => missing,
            );
          },
        ),
      ),
      if (entry.tags.isNotEmpty)
        _group('Étiquettes', [for (final t in entry.tags) Text('#$t')]),
      if (entry.people.isNotEmpty)
        _group('Personnes', [for (final name in entry.people) Text(name)]),
      if (attachments.isNotEmpty)
        _group('Pièces jointes', [
          for (final f in attachments) Text(p.basename(f.path)),
        ]),
    ];
  }

  Widget _group(String label, List<Widget> items) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: Theme.of(context).textTheme.labelLarge),
      Wrap(spacing: 12, runSpacing: 4, children: items),
    ],
  );
}
