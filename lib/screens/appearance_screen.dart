import 'package:material_ui/material_ui.dart';

import '../appearance.dart';
import '../widgets.dart';

/// Thème, couleur, police et taille du texte ; chaque changement est
/// enregistré tout de suite.
class AppearanceScreen extends StatelessWidget {
  const AppearanceScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = AppearanceScope.of(context);
    final a = controller.value;
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final font = fontFor(a.font);
    Widget heading(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Text(text, style: Theme.of(context).textTheme.titleMedium),
    );
    return SettingsPage(
      title: 'Apparence',
      header: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(12),
            // Borné : à la taille 26 la liste garde l'essentiel de l'écran.
            child: Column(
              children: [
                // La couleur choisie, en trait sous l'échantillon.
                Container(
                  key: const Key('apercu-accent'),
                  height: 4,
                  color: scheme.primary,
                ),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 96),
                  child: SingleChildScrollView(
                    child: Text(
                      'Été à Noël, 12 345 pas : « Quelle belle journée ! »',
                      key: const Key('apercu'),
                      style: TextStyle(
                        fontFamily: font.family,
                        fontSize: a.size,
                        height: 1.7,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      children: [
        heading('Thème'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SegmentedButton<ThemeMode>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: ThemeMode.system, label: Text('Système')),
              ButtonSegment(value: ThemeMode.light, label: Text('Clair')),
              ButtonSegment(value: ThemeMode.dark, label: Text('Sombre')),
            ],
            selected: {a.mode},
            onSelectionChanged: (s) =>
                controller.set(a.copyWith(mode: s.single)),
          ),
        ),
        heading('Couleur'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final c in accents)
                Semantics(
                  label: c.name,
                  button: true,
                  selected: c.id == a.accent,
                  onTap: () => controller.set(a.copyWith(accent: c.id)),
                  child: ExcludeSemantics(
                    child: InkResponse(
                      onTap: () => controller.set(a.copyWith(accent: c.id)),
                      radius: 28,
                      child: Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: dark ? c.dark : c.light,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: scheme.onSurface,
                            width: c.id == a.accent ? 3 : 0,
                          ),
                        ),
                        child: c.id == a.accent
                            ? Icon(
                                Icons.check,
                                color: dark ? Colors.black : Colors.white,
                              )
                            : null,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        heading('Police'),
        RadioGroup<String>(
          groupValue: a.font,
          onChanged: (id) => controller.set(a.copyWith(font: id)),
          child: Column(
            children: [
              for (final f in fonts)
                RadioListTile<String>(
                  value: f.id,
                  title: Text(f.name, style: TextStyle(fontFamily: f.family)),
                  subtitle: f.handwritten
                      ? const Text(
                          'manuscrite, moins confortable sur un long texte',
                        )
                      : null,
                ),
            ],
          ),
        ),
        heading('Taille du texte : ${a.size.round()}'),
        Slider(
          value: a.size,
          min: Appearance.minSize,
          max: Appearance.maxSize,
          divisions: 12,
          label: '${a.size.round()}',
          semanticFormatterCallback: (v) => '${v.round()} points',
          onChanged: (v) => controller.set(a.copyWith(size: v)),
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton(
              onPressed: a == const Appearance() ? null : controller.reset,
              child: const Text('Rétablir'),
            ),
          ),
        ),
      ],
    );
  }
}
