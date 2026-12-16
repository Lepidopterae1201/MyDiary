import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../drafts.dart';
import '../journal_index.dart';
import '../journal_store.dart';
import '../search.dart';
import '../widgets.dart';
import 'edit_screen.dart';
import 'read_screen.dart';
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
  });

  final Device device;
  final JournalIndex index;
  final Drafts drafts;
  final JournalStore store;

  /// Choisit un autre dossier ; renvoie un message d'erreur, ou `null`.
  final Future<String?> Function() onChoose;

  @override
  State<ListScreen> createState() => _ListScreenState();
}

class _ListScreenState extends State<ListScreen> {
  late final Stream<List<IndexedEntry>> _entries = widget.index.watchEntries();
  late final AppLifecycleListener _lifecycle;
  String? _error;
  bool _synced = false;
  bool _opening = false;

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
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _text.dispose();
    _searchFocus.dispose();
    _scroll.dispose();
    super.dispose();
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
        appBar: AppBar(title: const Text('MyDiary')),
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
                      if (rows.isNotEmpty || !_query.isEmpty)
                        SliverToBoxAdapter(child: _search(rows)),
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

  /// La recherche et les filtres ; les valeurs proposées viennent des lignes.
  Widget _search(List<IndexedEntry> rows) {
    // Une seule graphie par valeur, comme le filtre qui ignore les accents.
    List<String> distinct(Iterable<String> values) =>
        {for (final v in values) normalize(v): v}.values.toList()
          ..sort((a, b) => normalize(a).compareTo(normalize(b)));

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
