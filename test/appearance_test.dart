import 'dart:io';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_diary/appearance.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

double luminance(Color c) {
  double f(double v) =>
      v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * f(c.r) + 0.7152 * f(c.g) + 0.0722 * f(c.b);
}

double contrast(Color a, Color b) {
  final x = luminance(a), y = luminance(b);
  return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
}

void main() {
  late SharedPreferencesAsync prefs;
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    prefs = SharedPreferencesAsync();
  });

  test('défauts', () {
    const a = Appearance();
    expect(a.mode, ThemeMode.system);
    expect(a.accent, 'vert-bleu');
    expect(a.font, 'literata');
    expect(a.size, 18);
    expect(a, const Appearance());
    expect(a.copyWith(size: 20), isNot(a));
    expect(accentFor('zzz').id, 'vert-bleu');
    expect(fontFor('zzz').id, 'literata');
  });

  test('set puis load redonne les valeurs', () async {
    final c = await AppearanceController.load(prefs);
    expect(c.value, const Appearance());
    const v = Appearance(
      mode: ThemeMode.dark,
      accent: 'rose',
      font: 'caveat',
      size: 22,
    );
    await c.set(v);
    expect((await AppearanceController.load(prefs)).value, v);
  });

  test('valeurs inconnues ou hors bornes : défauts', () async {
    await prefs.setString('apparence.taille', 'abc');
    await prefs.setString('apparence.accent', 'zzz');
    await prefs.setString('apparence.theme', 'zzz');
    await prefs.setString('apparence.police', 'zzz');
    expect((await AppearanceController.load(prefs)).value, const Appearance());
    await prefs.setString('apparence.taille', '99');
    expect((await AppearanceController.load(prefs)).value.size, 18);
  });

  test('taille enregistrée : entière et bornée seulement', () async {
    for (final (stored, want) in [
      ('18.7', 18.0),
      ('14.3', 18.0),
      ('NaN', 18.0),
      ('-3', 18.0),
      ('1e9', 18.0),
      ('Infinity', 18.0),
      ('22', 22.0),
      ('22.0', 22.0),
    ]) {
      await prefs.setString('apparence.taille', stored);
      expect(
        (await AppearanceController.load(prefs)).value.size,
        want,
        reason: stored,
      );
    }
  });

  test('set et reset notifient ; reset enregistre les défauts', () async {
    final c = await AppearanceController.load(prefs);
    var n = 0;
    c.addListener(() => n++);
    await c.set(const Appearance(size: 24));
    expect(n, 1);
    await c.reset();
    expect(n, 2);
    expect(c.value, const Appearance());
    expect((await AppearanceController.load(prefs)).value, const Appearance());
    expect(await prefs.getString('apparence.taille'), isNotNull);
  });

  test('sans préférences, rien n\'est enregistré mais cela notifie', () async {
    final c = AppearanceController();
    var n = 0;
    c.addListener(() => n++);
    await c.set(const Appearance(size: 20));
    expect(c.value.size, 20);
    expect(n, 1);
  });

  test('catalogues', () {
    expect(accents.length, 6);
    expect(fonts.length, 8);
    expect({for (final a in accents) a.id}.length, 6);
    expect({for (final f in fonts) f.id}.length, 8);
    expect(accents.first.id, 'vert-bleu');
    expect(fonts.first.id, 'literata');
  });

  test('contraste des accents avec le papier >= 4,5', () {
    for (final a in accents) {
      expect(
        contrast(a.light, const Color(0xFFF7F2E7)),
        greaterThanOrEqualTo(4.5),
        reason: '${a.id} clair',
      );
      expect(
        contrast(a.dark, const Color(0xFF1B1A17)),
        greaterThanOrEqualTo(4.5),
        reason: '${a.id} sombre',
      );
    }
  });

  test('polices déclarées, fichiers et licences présents', () {
    final yaml = File('pubspec.yaml').readAsStringSync();
    for (final f in fonts) {
      expect(yaml, contains('family: ${f.family}'), reason: f.family);
      expect(
        File('assets/fonts/OFL-${f.family}.txt').existsSync(),
        isTrue,
        reason: 'licence ${f.family}',
      );
      expect(yaml, contains('assets/fonts/OFL-${f.family}.txt'));
    }
    final assets = RegExp(
      r'^ +(?:- )?asset: (\S+)',
      multiLine: true,
    ).allMatches(yaml).map((m) => m.group(1)!);
    expect(assets, isNotEmpty);
    for (final p in assets) {
      expect(File(p).existsSync(), isTrue, reason: p);
    }
  });
}
