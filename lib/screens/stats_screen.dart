import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../journal_index.dart';
import '../journal_settings.dart';
import '../stats.dart';
import '../theme.dart';
import '../widgets.dart';

/// Totaux et jours actifs des suivis numériques, par semaine.
class StatsScreen extends StatefulWidget {
  const StatsScreen({super.key, required this.index, required this.root});

  final JournalIndex index;
  final Directory root;

  @override
  State<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends State<StatsScreen> {
  late final Stream<List<IndexedEntry>> _entries = widget.index.watchEntries();
  List<Tracker> _trackers = const [];
  String? _error;
  StatsPeriod _period = StatsPeriod.month;

  @override
  void initState() {
    super.initState();
    try {
      _trackers = JournalSettings(widget.root).read().trackers;
    } on FormatException {
      _error =
          'Le fichier des suivis est illisible : corrigez-le dans '
          'Réglages, Suivis.';
    } on FileSystemException {
      _error = 'Le dossier des suivis est illisible.';
    }
  }

  @override
  Widget build(BuildContext context) {
    final numeric = _trackers.where((t) => t.type == TrackerType.number);
    return Scaffold(
      appBar: AppBar(title: const Text('Statistiques')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: contentWidth),
          child: _error != null || numeric.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    _error ??
                        'Aucun suivi numérique. Ajoutez-en un dans Réglages, '
                            'Suivis.',
                  ),
                )
              : StreamBuilder<List<IndexedEntry>>(
                  stream: _entries,
                  builder: (context, snapshot) {
                    if (!snapshot.hasData) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    final stats = computeStats(
                      snapshot.data!,
                      _trackers,
                      _period,
                      DateTime.now(),
                    );
                    return ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        SegmentedButton<StatsPeriod>(
                          segments: const [
                            ButtonSegment(
                              value: StatsPeriod.month,
                              label: Text('Mois'),
                            ),
                            ButtonSegment(
                              value: StatsPeriod.quarter,
                              label: Text('3 mois'),
                            ),
                            ButtonSegment(
                              value: StatsPeriod.year,
                              label: Text('Année'),
                            ),
                          ],
                          selected: {_period},
                          onSelectionChanged: (s) =>
                              setState(() => _period = s.first),
                        ),
                        for (final s in stats) _StatsCard(stats: s),
                      ],
                    );
                  },
                ),
        ),
      ),
    );
  }
}

String _days(int n) => '$n jour${n > 1 ? 's' : ''}';

String _withUnit(num n, String? unit) =>
    unit == null || unit.isEmpty ? formatNumber(n) : '${formatNumber(n)} $unit';

class _StatsCard extends StatelessWidget {
  const _StatsCard({required this.stats});

  final TrackerStats stats;

  @override
  Widget build(BuildContext context) {
    final t = stats.tracker;
    final total = _withUnit(stats.total, t.unit);
    final days = '${_days(stats.activeDays)} avec une valeur';
    final empty = stats.total == 0 && stats.activeDays == 0;
    return Semantics(
      container: true,
      label: '${t.name} : $total, $days',
      child: Card(
        margin: const EdgeInsets.only(top: 16),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(t.name, style: Theme.of(context).textTheme.titleMedium),
              if (empty)
                const Text('Rien noté sur cette période')
              else
                Text(total, style: Theme.of(context).textTheme.headlineMedium),
              Text(
                'précédente : ${_withUnit(stats.previousTotal, t.unit)}, '
                '${_days(stats.previousActiveDays)}',
              ),
              if (!empty) ...[
                _Bars(
                  title: 'Total par semaine',
                  values: stats.weeklyTotals,
                  unit: t.unit,
                ),
                _Bars(
                  title: 'Jours avec une valeur par semaine',
                  values: stats.weeklyActiveDays,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Bars extends StatelessWidget {
  const _Bars({required this.title, required this.values, this.unit});

  final String title;
  final List<num> values;
  final String? unit;

  @override
  Widget build(BuildContext context) {
    final max = values.fold<num>(0, (a, b) => b > a ? b : a);
    final color = Theme.of(context).colorScheme.primary;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Semantics(
        label: '$title : ${values.map((v) => _withUnit(v, unit)).join(', ')}',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(child: Text(title)),
            ExcludeSemantics(
              child: SizedBox(
                height: 48,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (final v in values)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 0.5),
                          child: FractionallySizedBox(
                            heightFactor: max <= 0 || v <= 0 ? 0 : v / max,
                            child: ColoredBox(color: color),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
