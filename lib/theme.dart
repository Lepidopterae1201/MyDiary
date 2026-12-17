import 'package:material_ui/material_ui.dart';

/// Apparence « Carnet » : papier le jour, encre la nuit.
const serif = 'Literata';
const contentWidth = 640.0;

ThemeData carnetTheme(Brightness brightness) {
  final day = brightness == Brightness.light;
  final paper = Color(day ? 0xFFF7F2E7 : 0xFF1B1A17);
  final ink = Color(day ? 0xFF2B2620 : 0xFFE9E2D3);
  final muted = Color(day ? 0xFF675E50 : 0xFFADA493);
  final accent = Color(day ? 0xFF2F5D62 : 0xFF93C3C6);
  final chip = Color(day ? 0xFFECE4D2 : 0xFF2A2823);
  final line = Color(day ? 0xFFDDD3BD : 0xFF3A372F);
  return ThemeData(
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

/// Le texte du journal, en lecture comme en écriture.
TextStyle proseStyle(BuildContext context) => TextStyle(
  fontFamily: serif,
  fontSize: 18,
  height: 1.7,
  color: Theme.of(context).colorScheme.onSurface,
);
