import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:my_diary/appearance.dart';
import 'package:my_diary/theme.dart';

void main() {
  test('l\'accent suit la luminosité, le défaut est inchangé', () {
    expect(
      carnetTheme(Brightness.light).colorScheme.primary,
      const Color(0xFF2F5D62),
    );
    expect(
      carnetTheme(Brightness.dark).colorScheme.primary,
      const Color(0xFF93C3C6),
    );
    const a = Appearance(accent: 'bleu');
    expect(
      carnetTheme(Brightness.light, a).colorScheme.primary,
      accentFor('bleu').light,
    );
    expect(
      carnetTheme(Brightness.dark, a).colorScheme.primary,
      accentFor('bleu').dark,
    );
  });

  testWidgets('proseStyle lit l\'extension, avec repli', (tester) async {
    late TextStyle chosen, fallback;
    Widget probe(ThemeData theme) => MaterialApp(
      theme: theme,
      home: Builder(
        builder: (c) {
          if (theme.extensions.isEmpty) {
            fallback = proseStyle(c);
          } else {
            chosen = proseStyle(c);
          }
          return const SizedBox();
        },
      ),
    );
    await tester.pumpWidget(
      probe(
        carnetTheme(
          Brightness.light,
          const Appearance(font: 'kalam', size: 22),
        ),
      ),
    );
    expect(chosen.fontFamily, 'Kalam');
    expect(chosen.fontSize, 22);
    await tester.pumpWidget(probe(ThemeData()));
    await tester.pumpAndSettle(); // le thème s'anime
    expect(fallback.fontFamily, 'Literata');
    expect(fallback.fontSize, 18);
  });
}
