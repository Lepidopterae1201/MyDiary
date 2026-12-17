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
import '../journal_index.dart';
import '../journal_store.dart';
import '../theme.dart';
import '../widgets.dart';
import 'edit_screen.dart';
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
    required this.index,
    required this.path,
    required this.title,
    required this.onChanged,
  });

  final JournalStore store;
  final String path;
  final String title;
  final Drafts drafts;
  final Device device;
  final JournalIndex index;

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
        index: widget.index,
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

  /// [favorite] : l'état voulu, l'inverse de celui affiché.
  Future<void> _setFavorite(bool favorite) async {
    // Gardé jusqu'au rechargement : l'étoile affichée est alors à jour.
    if (_busy) return;
    _busy = true;
    try {
      final messenger = ScaffoldMessenger.of(context);
      void say(String text) =>
          messenger.showSnackBar(SnackBar(content: Text(text)));
      SaveResult? result;
      try {
        final original = await widget.store.read(_path);
        final entry = parseEntry(original);
        if (entry.raw) {
          say('Cette entrée est illisible : elle ne peut pas être modifiée.');
        } else {
          entry.favorite = favorite;
          result = await widget.store.save(
            entry: entry,
            now: DateTime.now(),
            path: _path,
            original: original,
          );
          if (result.conflict) say(conflictMessage);
        }
      } catch (e) {
        say('Enregistrement impossible : $e');
      }
      await widget.onChanged();
      if (!mounted) return;
      setState(() {
        _path = result?.path ?? _path;
        _loaded = _load();
      });
      // Un échec de lecture est déjà affiché par l'écran.
      await _loaded.then((_) {}, onError: (_) {});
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
            return Scaffold(
              appBar: AppBar(
                leading: IconButton(
                  tooltip: 'Retour',
                  onPressed: back,
                  icon: const BackButtonIcon(),
                ),
                actions: [
                  if (data != null && !data.$1.raw) ...[
                    IconButton(
                      tooltip: data.$1.favorite
                          ? 'Retirer des favoris'
                          : 'Ajouter aux favoris',
                      onPressed: () => _setFavorite(!data.$1.favorite),
                      icon: Icon(
                        data.$1.favorite ? Icons.star : Icons.star_border,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Modifier',
                      onPressed: _edit,
                      icon: const Icon(Icons.edit),
                    ),
                  ],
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
                      padding: const EdgeInsets.fromLTRB(28, 8, 28, 32),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            maxWidth: contentWidth,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            spacing: 22,
                            children: _content(context, data.$1, data.$2),
                          ),
                        ),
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
    if (entry.raw) {
      return [DateHeader('', fallback: widget.title), Text(entry.body)];
    }
    final theme = Theme.of(context);
    final dir = p.join(widget.store.root.path, p.dirname(_path));
    final (text, photos) = splitPhotos(entry.body);
    final shown = {
      for (final (_, src) in photos) ?localImage(dir, Uri.parse(src))?.path,
    };
    final others = [
      for (final f in attachments)
        if (!shown.contains(_real(f))) f,
    ];
    final mood = entry.mood;
    return [
      DateHeader(entry.date, fallback: widget.title),
      if (mood != null || entry.tags.isNotEmpty || entry.people.isNotEmpty)
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (mood != null) ...[
              MoodFace(mood),
              Text(
                moodLabels[mood - 1],
                style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
              ),
            ],
            for (final t in entry.tags) Chip(label: Text('#$t')),
            for (final name in entry.people)
              Chip(avatar: personIcon, label: Text(name)),
          ],
        ),
      const Divider(height: 1),
      fm.Theme(
        data: fm.ThemeData(
          brightness: theme.brightness,
          colorSchemeSeed: theme.colorScheme.primary,
        ),
        // Sans `onTapLink`, toucher un lien n'ouvre rien.
        child: Builder(
          builder: (inner) => MarkdownBody(
            data: text,
            // Un journal s'écrit ligne à ligne : chaque retour est gardé.
            softLineBreak: true,
            styleSheet: MarkdownStyleSheet.fromTheme(
              fm.Theme.of(inner),
            ).copyWith(p: proseStyle(context), listBullet: proseStyle(context)),
            imageBuilder: (uri, title, alt) =>
                _image(context, localImage(dir, uri), alt),
          ),
        ),
      ),
      if (photos.isNotEmpty)
        LayoutBuilder(
          builder: (context, box) => Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final (alt, src) in photos)
                SizedBox(
                  width: photos.length == 1
                      ? box.maxWidth
                      : (box.maxWidth - 10) / 2,
                  height: photos.length == 1 ? 240 : 140,
                  child: _thumbnail(context, dir, alt, src),
                ),
            ],
          ),
        ),
      if (others.isNotEmpty)
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final f in others)
              Chip(
                avatar: const Icon(Icons.attach_file, size: 18),
                label: Text(p.basename(f.path)),
              ),
          ],
        ),
    ];
  }

  String _real(File f) {
    try {
      return f.resolveSymbolicLinksSync();
    } on FileSystemException {
      return f.path;
    }
  }

  Widget _image(BuildContext context, File? file, String? alt, {BoxFit? fit}) {
    final missing = Text('[image non affichée : ${alt ?? ''}]');
    if (file == null) return missing;
    return Image.file(
      file,
      fit: fit,
      // Une photo en pleine taille peut saturer la mémoire.
      cacheWidth:
          (MediaQuery.sizeOf(context).width *
                  MediaQuery.devicePixelRatioOf(context))
              .round(),
      semanticLabel: alt,
      errorBuilder: (_, _, _) => missing,
    );
  }

  Widget _thumbnail(BuildContext context, String dir, String alt, String src) {
    final file = localImage(dir, Uri.parse(src));
    final image = ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: _image(context, file, alt, fit: BoxFit.cover),
    );
    if (file == null) return image;
    // La vignette recadre : toucher montre la photo entière.
    return Tooltip(
      message: 'Agrandir $alt',
      child: InkWell(
        onTap: () => showDialog<void>(
          context: context,
          builder: (context) => Dialog.fullscreen(
            child: Stack(
              children: [
                Positioned.fill(
                  child: InteractiveViewer(child: _image(context, file, alt)),
                ),
                const SafeArea(child: CloseButton()),
              ],
            ),
          ),
        ),
        child: image,
      ),
    );
  }
}

final _photoLine = RegExp(r'^!\[((?:\\.|[^\]\\])*)\]\(([^)\s]+)\)[ \t]*$');

/// Sépare du texte les images seules sur leur ligne à la fin de l'entrée
/// (là où l'appli les ajoute) : elles s'affichent en vignettes.
(String, List<(String, String)>) splitPhotos(String body) {
  final lines = body.split('\n');
  final photos = <(String, String)>[];
  while (lines.isNotEmpty) {
    final line = lines.last.trimRight();
    final m = _photoLine.firstMatch(line);
    if (m != null && Uri.tryParse(m[2]!) != null) {
      final alt = m[1]!.replaceAllMapped(RegExp(r'\\(.)'), (x) => x[1]!);
      photos.insert(0, (alt, m[2]!));
    } else if (line.isNotEmpty) {
      break;
    }
    lines.removeLast();
  }
  return (lines.join('\n'), photos);
}
