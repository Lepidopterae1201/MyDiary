import 'package:material_ui/material_ui.dart';

import 'appearance.dart';

/// Apparence « Carnet » : papier le jour, encre la nuit.
const serif = 'Literata';
const contentWidth = 640.0;

ThemeData carnetTheme(
  Brightness brightness, [
  Appearance appearance = const Appearance(),
]) {
  final day = brightness == Brightness.light;
  final paper = Color(day ? 0xFFF7F2E7 : 0xFF1B1A17);
  final ink = Color(day ? 0xFF2B2620 : 0xFFE9E2D3);
  final muted = Color(day ? 0xFF675E50 : 0xFFADA493);
  final choice = accentFor(appearance.accent);
  final accent = day ? choice.light : choice.dark;
  final chip = Color(day ? 0xFFECE4D2 : 0xFF2A2823);
  final line = Color(day ? 0xFFDDD3BD : 0xFF3A372F);
  return ThemeData(
    extensions: [ProseTheme(fontFor(appearance.font).family, appearance.size)],
    fontFamily: 'SourceSans3',
    scaffoldBackgroundColor: paper,
    colorScheme:
        ColorScheme.fromSeed(
          seedColor: Colors.teal,
          brightness: brightness,
        ).copyWith(
          primary: accent,
          onPrimary: paper,
          surface: paper,
          onSurface: ink,
          onSurfaceVariant: muted,
          surfaceContainerHighest: chip,
          outlineVariant: line,
        ),
    appBarTheme: AppBarTheme(
      backgroundColor: paper,
      foregroundColor: ink,
      scrolledUnderElevation: 0,
    ),
    chipTheme: ChipThemeData(
      backgroundColor: chip,
      side: BorderSide.none,
      shape: const StadiumBorder(),
    ),
    dividerTheme: DividerThemeData(color: line),
    // Le retour prédictif fermerait la page sans passer par `didPopRoute`,
    // donc sous le verrou.
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {TargetPlatform.android: FadeForwardsPageTransitionsBuilder()},
    ),
  );
}

/// Police et taille du texte du journal, choisies dans les réglages.
class ProseTheme extends ThemeExtension<ProseTheme> {
  const ProseTheme(this.family, this.size);
  final String family;
  final double size;

  @override
  ProseTheme copyWith({String? family, double? size}) =>
      ProseTheme(family ?? this.family, size ?? this.size);

  @override
  ProseTheme lerp(ProseTheme? other, double t) =>
      t < 0.5 ? this : other ?? this;
}

/// Le texte du journal, en lecture comme en écriture.
TextStyle proseStyle(BuildContext context) {
  final theme = Theme.of(context);
  final prose = theme.extension<ProseTheme>();
  return TextStyle(
    fontFamily: prose?.family ?? serif,
    fontSize: prose?.size ?? 18,
    height: 1.7,
    color: theme.colorScheme.onSurface,
  );
}
