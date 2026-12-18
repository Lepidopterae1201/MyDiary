import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../backup.dart';
import '../drafts.dart';
import '../journal_index.dart';
import '../reminder.dart';
import '../journal_store.dart';
import '../search.dart';
import '../widgets.dart';
import 'conflict_screen.dart';
import 'edit_screen.dart';
import 'memories_screen.dart';
import 'read_screen.dart';
import 'settings_screen.dart';
import 'stats_screen.dart';
import 'setup_screen.dart';

const _months = [
  'janv.', 'févr.', 'mars', 'avr.', 'mai', 'juin', //
  'juil.', 'août', 'sept.', 'oct.', 'nov.', 'déc.',
];

/// La date et l'heure telles qu'écrites : le décalage est retiré avant
/// l'analyse, sinon `DateTime` convertirait en UTC.
String formatDate(String iso) {
  final local = iso.replaceFirst(
    RegExp(r'(?<=[T ]\d[\d:.,]*) ?([Zz]|[+-][\d:]+)$'),
    '',
  );
  final d = DateTime.tryParse(local);
  if (d == null) return iso;
  final day = '${d.day} ${_months[d.month - 1]} ${d.year}';
  if (!iso.contains(RegExp('[T ]'))) return day;
  String two(int n) => '$n'.padLeft(2, '0');
  return '$day, ${two(d.hour)}:${two(d.minute)}';
}

class ListScreen extends StatefulWidget {
  const ListScreen({
    super.key,
    required this.device,
    required this.index,
    required this.drafts,
    required this.store,
    required this.onChoose,
    required this.onOpen,
  });

  final Device device;
  final JournalIndex index;
  final Drafts drafts;
  final JournalStore store;

  /// Choisit un autre dossier ; renvoie un message d'erreur, ou `null`.
  final Future<String?> Function() onChoose;

  /// Ouvre ce dossier comme journal ; renvoie un message si c'est refusé.
  final Future<String?> Function(String path) onOpen;

  @override
  State<ListScreen> createState() => _ListScreenState();
}

class _ListScreenState extends State<ListScreen> {
  late final Stream<List<IndexedEntry>> _entries = widget.index.watchEntries();
  late final AppLifecycleListener _lifecycle;
  late final Timer _tick;
  bool _refreshing = false;
  String? _error;
  List<Conflict> _conflicts = const [];
  bool _synced = false;
  bool _opening = false;
  bool _exporting = false;

  /// Dernière sauvegarde ; [_dated] tant qu'elle n'est pas lue : pas de rappel.
  DateTime? _backup;
  bool _dated = false;

  /// Gardés ici : ils survivent à l'ouverture d'une entrée.
  final _query = Query();
  final _text = TextEditingController();
  final _searchFocus = FocusNode();
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _sync);
    _sync();
    _readBackup();
    _tick = refreshTimer(_refresh);
  }

  /// Les fichiers arrivés d'ailleurs ; jamais deux passes à la fois.
  Future<void> _refresh() async {
    if (_refreshing) return;
    _refreshing = true;
    try {
      await _sync();
    } finally {
      _refreshing = false;
    }
  }

  Future<void> _readBackup() async {
    final date = await widget.device.lastBackup();
    if (mounted) {
      setState(() {
        _backup = date;
        _dated = true;
      });
    }
  }

  Future<void> _settings() async {
    // Comme pour l'éditeur : un double appui ouvrirait deux écrans.
    if (_opening) return;
    _opening = true;
    _searchFocus.unfocus();
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SettingsScreen(
          device: widget.device,
          root: widget.store.root,
          onChoose: widget.onChoose,
          onOpen: widget.onOpen,
          onRemind: _remind,
        ),
      ),
    );
    // Le journal a pu changer sur place : restauré dans son dossier vide.
    _opening = false;
    if (!mounted) return;
    await _readBackup();
    await _sync();
  }

  Future<void> _memories() async {
    if (_opening) return;
    _opening = true;
    _searchFocus.unfocus();
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MemoriesScreen(
          store: widget.store,
          drafts: widget.drafts,
          device: widget.device,
          index: widget.index,
          onChanged: _sync,
        ),
      ),
    );
    _opening = false;
  }

  Future<void> _stats() async {
    if (_opening) return;
    _opening = true;
    _searchFocus.unfocus();
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            StatsScreen(index: widget.index, root: widget.store.root),
      ),
    );
    _opening = false;
  }

  /// La première version lisible : une illisible ne bloque pas les autres.
  Future<void> _resolve() async {
    if (_opening) return;
    _opening = true;
    _searchFocus.unfocus();
    try {
      var conflict = _conflicts.first;
      for (final c in _conflicts) {
        try {
          await widget.store.read(c.copy);
        } on FileSystemException {
          // L'écran le dira si aucune autre n'est lisible.
          continue;
        }
        try {
          await widget.store.read(c.original);
        } on FileSystemException {
          // Absent convient ; présent mais illisible, non.
          final path = p.join(widget.store.root.path, c.original);
          if (FileSystemEntity.typeSync(path) !=
              FileSystemEntityType.notFound) {
            continue;
          }
        }
        conflict = c;
        break;
      }
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<bool>(
          builder: (_) =>
              ConflictScreen(store: widget.store, conflict: conflict),
        ),
      );
      // Même sans résolution : les fichiers ont pu changer.
      if (mounted) await _sync();
    } finally {
      _opening = false;
    }
  }

  Widget _conflictBanner() {
    // Des entrées, pas des fichiers.
    final n = {for (final c in _conflicts) c.original}.length;
    return MaterialBanner(
      content: Text(
        n == 1 ? '1 entrée a deux versions' : '$n entrées ont deux versions',
      ),
      actions: [TextButton(onPressed: _resolve, child: const Text('Voir'))],
    );
  }

  Future<void> _export(List<IndexedEntry> found) async {
    if (_exporting) return;
    setState(() => _exporting = true);
    // Le résultat s'affiche même si on a quitté la liste entre-temps.
    final messenger = ScaffoldMessenger.of(context);
    final paths = [for (final row in found) row.path];
    String? message;
    try {
      final dest = await widget.device.pickUsableFolder('Dossier de l\'export');
      if (dest != null) {
        final file = await exportEntries(
          widget.store.root,
          paths,
          Directory(dest),
          DateTime.now(),
        );
        message = 'Export enregistré : ${file.path}';
      }
    } on BackupException catch (e) {
      message = e.message;
    } catch (e) {
      message = 'L\'export a échoué : $e';
    }
    if (mounted) setState(() => _exporting = false);
    if (message != null) {
      messenger.showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _tick.cancel();
    _text.dispose();
    _searchFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _remind() async {
    try {
      await refreshReminder(widget.device, await widget.index.entries());
    } catch (_) {
      // Un rappel manqué ne doit jamais gêner le journal.
    }
  }

  /// [ask] : réclamer l'autorisation, seulement sur une action de l'auteur.
  Future<void> _sync({bool ask = false}) async {
    String? error;
    try {
      // Sans autorisation, Android liste un dossier partiel sans erreur :
      // synchroniser viderait la liste.
      final granted = ask
          ? await widget.device.requestAccess()
          : await widget.device.hasAccess();
      if (granted) {
        await widget.index.sync(widget.store);
        _conflicts = widget.store.listConflicts();
        // Après la synchro seulement : un index vide programmerait à tort.
        await _remind();
      } else {
        error = 'Accès aux fichiers non autorisé.';
      }
    } catch (_) {
      error = 'Dossier du journal inaccessible : ${widget.store.root.path}';
    }
    if (mounted) {
      setState(() {
        _error = error;
        _synced = true;
      });
    }
  }

  Future<void> _create() async {
    // Un double appui ouvrirait deux éditeurs sur le même brouillon.
    if (_opening) return;
    _opening = true;
    // Sinon Android rouvre le clavier au retour.
    _searchFocus.unfocus();
    try {
      final result = await openEditor(
        context,
        store: widget.store,
        drafts: widget.drafts,
        device: widget.device,
        index: widget.index,
      );
      if (result != null) await _sync();
    } finally {
      _opening = false;
    }
  }

  Future<void> _choose() async {
    final error = await widget.onChoose();
    if (!mounted) return;
    if (error != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error)));
    } else {
      await _sync();
    }
  }

  /// Le champ défile avec la liste : le ramener à l'écran.
  void _find() {
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _searchFocus.requestFocus();
  }

  void _clearText() {
    _text.clear();
    setState(() => _query.text = '');
  }

  void _clearAll() {
    _text.clear();
    setState(() {
      _query
        ..text = ''
        ..person = null
        ..tag = null
        ..mood = null
        ..favorites = false;
    });
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.keyF, control: true): _find,
      const SingleActivator(LogicalKeyboardKey.escape): _clearText,
    },
    // Une portée : le focus perdu reste sous les raccourcis.
    child: FocusScope(
      autofocus: true,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('MyDiary'),
          actions: [
            IconButton(
              tooltip: 'Ce jour-là',
              onPressed: _memories,
              icon: const Icon(Icons.history),
            ),
            IconButton(
              tooltip: 'Statistiques',
              onPressed: _stats,
              icon: const Icon(Icons.bar_chart),
            ),
            IconButton(
              tooltip: 'Réglages',
              onPressed: _settings,
              icon: const Icon(Icons.settings_outlined),
            ),
          ],
        ),
        floatingActionButton: FloatingActionButton(
          tooltip: 'Nouvelle entrée',
          onPressed: _create,
          child: const Icon(Icons.add),
        ),
        body: Column(
          children: [
            if (_error != null)
              MaterialBanner(
                content: Text(_error!),
                actions: [
                  TextButton(
                    onPressed: () => _sync(ask: true),
                    child: const Text('Réessayer'),
                  ),
                  TextButton(
                    onPressed: _choose,
                    child: const Text('Choisir un autre dossier'),
                  ),
                ],
              ),
            if (_conflicts.isNotEmpty) _conflictBanner(),
            Expanded(
              child: StreamBuilder(
                stream: _entries,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return const Center(child: Text('Index illisible.'));
                  }
                  final rows = snapshot.data;
                  if (rows == null || (rows.isEmpty && !_synced)) {
                    return const Center(
                      child: CircularProgressIndicator(
                        semanticsLabel: 'Chargement',
                      ),
                    );
                  }
                  final found = _query.isEmpty
                      ? rows
                      : [
                          for (final row in rows)
                            if (matches(row, _query)) row,
                        ];
                  return CustomScrollView(
                    controller: _scroll,
                    slivers: [
                      if (rows.isNotEmpty && _overdue)
                        SliverToBoxAdapter(
                          child: MaterialBanner(
                            content: Text(
                              _backup == null
                                  ? 'Aucune sauvegarde du journal.'
                                  : 'Aucune sauvegarde depuis plus de 7 jours.',
                            ),
                            actions: [
                              TextButton(
                                onPressed: _settings,
                                child: const Text('Sauvegarder'),
                              ),
                            ],
                          ),
                        ),
                      if (rows.isNotEmpty || !_query.isEmpty)
                        SliverToBoxAdapter(child: _search(rows)),
                      if (!_query.isEmpty && found.isNotEmpty)
                        SliverToBoxAdapter(child: _exportButton(found)),
                      if (found.isEmpty)
                        SliverFillRemaining(
                          hasScrollBody: false,
                          child: Center(
                            child: Text(
                              rows.isEmpty
                                  ? 'Aucune entrée.'
                                  : 'Aucune entrée trouvée.',
                            ),
                          ),
                        )
                      else ...[
                        SliverList.builder(
                          itemCount: found.length,
                          itemBuilder: (context, i) => _row(found[i]),
                        ),
                        // La dernière entrée passe au-dessus du bouton (56 et
                        // ses marges) et de la barre du système.
                        SliverPadding(
                          padding: EdgeInsets.only(
                            bottom: 88 + MediaQuery.paddingOf(context).bottom,
                          ),
                        ),
                      ],
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    ),
  );

  bool get _overdue =>
      _dated &&
      (_backup == null ||
          DateTime.now().difference(_backup!) > const Duration(days: 7));

  Widget _exportButton(List<IndexedEntry> found) => Column(
    children: [
      TextButton.icon(
        onPressed: _exporting ? null : () => _export(found),
        icon: const Icon(Icons.archive_outlined),
        label: const Text('Exporter les résultats'),
      ),
      if (_exporting)
        const LinearProgressIndicator(semanticsLabel: 'Export en cours'),
    ],
  );

  /// La recherche et les filtres ; les valeurs proposées viennent des lignes.
  Widget _search(List<IndexedEntry> rows) {
    // Une seule graphie par valeur, comme le filtre qui ignore les accents.
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          TextField(
            key: const Key('recherche'),
            controller: _text,
            focusNode: _searchFocus,
            decoration: const InputDecoration(
              hintText: 'Rechercher',
              prefixIcon: Icon(Icons.search),
              isDense: true,
            ),
            onChanged: (v) => setState(() => _query.text = v),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              FilterChip(
                label: const Text('Favoris'),
                selected: _query.favorites,
                onSelected: (v) => setState(() => _query.favorites = v),
              ),
              _filter(
                'Personne',
                distinct(rows.expand((r) => r.people)),
                _query.person,
                (v) => _query.person = v,
                text: (v) => v,
                avatar: (_) => personIcon,
              ),
              _filter(
                'Étiquette',
                distinct(rows.expand((r) => r.tags)),
                _query.tag,
                (v) => _query.tag = v,
                text: (v) => '#$v',
              ),
              _filter(
                'Humeur',
                {for (final r in rows) ?r.mood}.toList()..sort(),
                _query.mood,
                (v) => _query.mood = v,
                text: (v) => moodLabels[v - 1],
                avatar: (v) => MoodFace(v, size: 18),
              ),
              if (!_query.isEmpty)
                ActionChip(label: const Text('Effacer'), onPressed: _clearAll),
            ],
          ),
        ],
      ),
    );
  }

  /// Pastille ouvrant le menu des valeurs ; rechoisir la valeur la retire.
  Widget _filter<T extends Object>(
    String label,
    List<T> values,
    T? selected,
    ValueSetter<T?> set, {
    required String Function(T) text,
    Widget Function(T)? avatar,
  }) {
    if (values.isEmpty && selected == null) return const SizedBox.shrink();
    return Builder(
      builder: (context) => FilterChip(
        avatar: selected == null ? null : avatar?.call(selected),
        // La coche masquerait l'icône ; le libellé change déjà.
        showCheckmark: avatar == null,
        label: Text(selected == null ? label : text(selected)),
        tooltip: 'Filtrer par ${label.toLowerCase()}',
        selected: selected != null,
        onSelected: (_) async {
          final box = context.findRenderObject()! as RenderBox;
          final overlay =
              Navigator.of(context).overlay!.context.findRenderObject()!
                  as RenderBox;
          final at = box.localToGlobal(
            box.size.bottomLeft(Offset.zero),
            ancestor: overlay,
          );
          // La valeur choisie reste au menu même si aucune ligne ne l'a plus.
          bool isSelected(T v) =>
              selected != null && normalize('$v') == normalize('$selected');
          final picked = await showMenu<T>(
            context: context,
            position: RelativeRect.fromSize(at & Size.zero, overlay.size),
            items: [
              for (final v in [
                ...values,
                if (selected != null && !values.any(isSelected)) selected,
              ])
                CheckedPopupMenuItem(
                  value: v,
                  checked: isSelected(v),
                  child: Row(
                    spacing: 8,
                    children: [
                      ?avatar?.call(v),
                      Flexible(child: Text(text(v))),
                    ],
                  ),
                ),
            ],
          );
          if (picked != null && mounted) {
            setState(() => set(isSelected(picked) ? null : picked));
          }
        },
      ),
    );
  }

  Widget _row(IndexedEntry row) {
    final date = formatDate(row.date);
    final mood = row.mood;
    return ListTile(
      title: Text(
        mood == null ? date : '$date · $mood/5',
        semanticsLabel: mood == null ? date : '$date, humeur $mood sur 5',
      ),
      subtitle: Text(row.excerpt, maxLines: 2, overflow: TextOverflow.ellipsis),
      trailing: row.favorite
          ? const Icon(Icons.star, semanticLabel: 'Favori')
          : null,
      onTap: () {
        // Sinon Android rouvre le clavier au retour.
        _searchFocus.unfocus();
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => ReadScreen(
              store: widget.store,
              drafts: widget.drafts,
              device: widget.device,
              index: widget.index,
              path: row.path,
              title: date,
              onChanged: _sync,
            ),
          ),
        );
      },
    );
  }
}
