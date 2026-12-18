import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AccentColor {
  const AccentColor(this.id, this.name, this.light, this.dark);
  final String id, name;
  final Color light, dark;
}

/// Contraste >= 4,5:1 avec le papier (0xFFF7F2E7 / 0xFF1B1A17), vérifié en test.
const accents = [
  AccentColor('vert-bleu', 'Vert-bleu', Color(0xFF2F5D62), Color(0xFF93C3C6)),
  AccentColor('bleu', 'Bleu', Color(0xFF2B5C9E), Color(0xFF9DC1F0)),
  AccentColor('violet', 'Violet', Color(0xFF6A4C93), Color(0xFFC4AEE6)),
  AccentColor('rose', 'Rose', Color(0xFFA23B5E), Color(0xFFF0A9C0)),
  AccentColor('orange', 'Orange', Color(0xFF9A4D12), Color(0xFFF0B27A)),
  AccentColor('vert', 'Vert', Color(0xFF3F6B2E), Color(0xFFA9D49A)),
];

AccentColor accentFor(String id) =>
    accents.firstWhere((a) => a.id == id, orElse: () => accents.first);

class FontChoice {
  const FontChoice(this.id, this.name, this.family, {this.handwritten = false});
  final String id, name, family;
  final bool handwritten;
}

const fonts = [
  FontChoice('literata', 'Literata', 'Literata'),
  FontChoice('atkinson', 'Atkinson Hyperlegible', 'AtkinsonHyperlegible'),
  FontChoice('lora', 'Lora', 'Lora'),
  FontChoice('source-sans', 'Source Sans', 'SourceSans3'),
  FontChoice('caveat', 'Caveat', 'Caveat', handwritten: true),
  FontChoice('kalam', 'Kalam', 'Kalam', handwritten: true),
  FontChoice('patrick-hand', 'Patrick Hand', 'PatrickHand', handwritten: true),
  FontChoice('shantell', 'Shantell Sans', 'ShantellSans', handwritten: true),
];

FontChoice fontFor(String id) =>
    fonts.firstWhere((f) => f.id == id, orElse: () => fonts.first);

@immutable
class Appearance {
  const Appearance({
    this.mode = ThemeMode.system,
    this.accent = 'vert-bleu',
    this.font = 'literata',
    this.size = 18,
  });
  final ThemeMode mode;
  final String accent, font;
  final double size;
  static const minSize = 14.0, maxSize = 26.0;

  Appearance copyWith({
    ThemeMode? mode,
    String? accent,
    String? font,
    double? size,
  }) => Appearance(
    mode: mode ?? this.mode,
    accent: accent ?? this.accent,
    font: font ?? this.font,
    size: size ?? this.size,
  );

  @override
  bool operator ==(Object other) =>
      other is Appearance &&
      other.mode == mode &&
      other.accent == accent &&
      other.font == font &&
      other.size == size;

  @override
  int get hashCode => Object.hash(mode, accent, font, size);
}

/// Réglages propres à l'appareil ; `prefs == null` : rien n'est enregistré.
class AppearanceController extends ChangeNotifier {
  AppearanceController({Appearance initial = const Appearance(), this.prefs})
    : _value = initial;

  Appearance _value;
  final SharedPreferencesAsync? prefs;

  Appearance get value => _value;

  static Future<AppearanceController> load([
    SharedPreferencesAsync? prefs,
  ]) async {
    prefs ??= SharedPreferencesAsync();
    const d = Appearance();
    final mode = await prefs.getString('apparence.theme');
    final accent = await prefs.getString('apparence.accent');
    final font = await prefs.getString('apparence.police');
    final size = double.tryParse(
      await prefs.getString('apparence.taille') ?? '',
    );
    return AppearanceController(
      initial: Appearance(
        mode:
            ThemeMode.values.where((m) => m.name == mode).firstOrNull ?? d.mode,
        accent: accents.any((a) => a.id == accent) ? accent! : d.accent,
        font: fonts.any((f) => f.id == font) ? font! : d.font,
        size:
            size != null &&
                size == size.roundToDouble() &&
                size >= Appearance.minSize &&
                size <= Appearance.maxSize
            ? size
            : d.size,
      ),
      prefs: prefs,
    );
  }

  Future<void> set(Appearance a) async {
    _value = a;
    notifyListeners();
    final p = prefs;
    if (p == null) return;
    await p.setString('apparence.theme', a.mode.name);
    await p.setString('apparence.accent', a.accent);
    await p.setString('apparence.police', a.font);
    await p.setString('apparence.taille', a.size.toString());
  }

  Future<void> reset() => set(const Appearance());
}

class AppearanceScope extends InheritedNotifier<AppearanceController> {
  const AppearanceScope({
    super.key,
    required AppearanceController super.notifier,
    required super.child,
  });

  static AppearanceController of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppearanceScope>()!.notifier!;
}
