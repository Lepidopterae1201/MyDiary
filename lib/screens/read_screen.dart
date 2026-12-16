import 'dart:io';

// `flutter_markdown_plus` lit le thème de `flutter/material`, pas celui de
// `material_ui` : il faut lui en fournir un.
// ignore: deprecated_member_use
import 'package:flutter/material.dart' as fm;
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../entry.dart';
import '../journal_store.dart';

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
    required this.path,
    required this.title,
  });

  final JournalStore store;
  final String path;
  final String title;

  @override
  State<ReadScreen> createState() => _ReadScreenState();
}

class _ReadScreenState extends State<ReadScreen> {
  late final Future<(Entry, List<File>)> _loaded = _load();

  Future<(Entry, List<File>)> _load() async => (
    parseEntry(await widget.store.read(widget.path)),
    widget.store.attachmentsOf(widget.path),
  );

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
            title: Text(widget.title),
          ),
          body: FutureBuilder(
            future: _loaded,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return const Center(child: Text('Lecture impossible.'));
              }
              final data = snapshot.data;
              if (data == null) return const SizedBox();
              final (entry, attachments) = data;
              return SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 16,
                  children: _content(context, entry, attachments),
                ),
              );
            },
          ),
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
    final dir = p.join(widget.store.root.path, p.dirname(widget.path));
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
