import 'package:material_ui/material_ui.dart';

import '../drafts.dart';
import '../journal_index.dart';
import '../journal_store.dart';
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

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _sync);
    _sync();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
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

  @override
  Widget build(BuildContext context) => Scaffold(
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
              if (rows.isEmpty) {
                return const Center(child: Text('Aucune entrée.'));
              }
              return ListView.builder(
                itemCount: rows.length,
                itemBuilder: (context, i) => _row(rows[i]),
              );
            },
          ),
        ),
      ],
    ),
  );

  Widget _row(IndexedEntry row) {
    final date = formatDate(row.date);
    final mood = row.mood;
    return ListTile(
      title: Text(
        mood == null ? date : '$date · $mood/5',
        semanticsLabel: mood == null ? date : '$date, humeur $mood sur 5',
      ),
      subtitle: Text(row.excerpt, maxLines: 2, overflow: TextOverflow.ellipsis),
      onTap: () => Navigator.of(context).push(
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
      ),
    );
  }
}
