import 'package:material_ui/material_ui.dart';

import '../theme.dart';
import '../drafts.dart';
import '../journal_index.dart';
import '../journal_store.dart';
import '../memories.dart';
import 'list_screen.dart';
import 'read_screen.dart';
import 'setup_screen.dart';

const _months = [
  'janvier', 'février', 'mars', 'avril', 'mai', 'juin', //
  'juillet', 'août', 'septembre', 'octobre', 'novembre', 'décembre',
];

/// Ce qui a été écrit le même jour, les années précédentes.
class MemoriesScreen extends StatefulWidget {
  const MemoriesScreen({
    super.key,
    required this.store,
    required this.drafts,
    required this.device,
    required this.index,
    required this.onChanged,
    this.today,
  });

  final JournalStore store;
  final Drafts drafts;
  final Device device;
  final JournalIndex index;
  final Future<void> Function() onChanged;

  /// Le jour d'aujourd'hui ; la date du jour par défaut (injectable pour les tests).
  final DateTime? today;

  @override
  State<MemoriesScreen> createState() => _MemoriesScreenState();
}

class _MemoriesScreenState extends State<MemoriesScreen> {
  late final Stream<List<IndexedEntry>> _entries = widget.index.watchEntries();
  late final _today = widget.today ?? DateTime.now();
  late DateTime _day = DateTime(_today.year, _today.month, _today.day);
  bool _opening = false;

  Future<void> _pick() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _day,
      firstDate: DateTime(2000),
      lastDate: _today,
    );
    if (picked != null && mounted) setState(() => _day = picked);
  }

  Future<void> _open(IndexedEntry row) async {
    if (_opening) return;
    _opening = true;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ReadScreen(
          store: widget.store,
          drafts: widget.drafts,
          device: widget.device,
          index: widget.index,
          path: row.path,
          title: formatDate(row.date),
          onChanged: widget.onChanged,
        ),
      ),
    );
    _opening = false;
  }

  Widget _tile(MemoryYear m, IndexedEntry? row) {
    if (row == null) {
      return ListTile(
        title: Text('${m.year}'),
        subtitle: const Text("Rien d'écrit ce jour-là"),
      );
    }
    final mood = row.mood;
    return ListTile(
      title: Text(
        mood == null ? '${m.year}' : '${m.year} · $mood/5',
        semanticsLabel: mood == null
            ? '${m.year}'
            : '${m.year}, humeur $mood sur 5',
      ),
      subtitle: Text(
        [row.excerpt, if (row.tags.isNotEmpty) row.tags.join(', ')].join('\n'),
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
      ),
      onTap: () => _open(row),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Ce jour-là'),
          Text(
            '${_day.day} ${_months[_day.month - 1]}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
      actions: [
        IconButton(
          tooltip: 'Choisir une date',
          onPressed: _pick,
          icon: const Icon(Icons.calendar_today),
        ),
      ],
    ),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: contentWidth),
        child: StreamBuilder<List<IndexedEntry>>(
          stream: _entries,
          builder: (context, snapshot) {
            if (!snapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final years = memoriesFor(snapshot.data!, _day, _today);
            if (years.isEmpty) {
              return const Padding(
                padding: EdgeInsets.all(24),
                child: Text('Aucun souvenir à cette date.'),
              );
            }
            return ListView(
              children: [
                for (final m in years)
                  if (m.entries.isEmpty)
                    _tile(m, null)
                  else
                    for (final row in m.entries) _tile(m, row),
              ],
            );
          },
        ),
      ),
    ),
  );
}
