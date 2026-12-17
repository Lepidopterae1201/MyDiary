import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:cryptography/dart.dart';
import 'package:cryptography/helpers.dart';

/// Empreinte salée du code de l'appli. Tant que le fichier existe, même
/// illisible, le verrou reste.
class CodeStore {
  CodeStore(this.file);

  final File file;

  Future<bool> get exists async =>
      await FileSystemEntity.type(file.path) != FileSystemEntityType.notFound;

  Future<void> set(String code) async {
    if (code.runes.length < 4) {
      // Sans `ArgumentError.value` : le code ne doit pas finir dans un journal.
      throw ArgumentError('Code de moins de 4 caractères');
    }
    final random = Random.secure();
    final salt = List.generate(16, (_) => random.nextInt(256));
    final text = jsonEncode({
      'version': 1,
      'iterations': _iterations,
      'salt': base64Encode(salt),
      'hash': base64Encode(await _hash(code, salt, _iterations)),
    });
    final temp = File('${file.path}.${random.nextInt(1 << 32)}.tmp');
    try {
      await temp.create(recursive: true, exclusive: true);
      await temp.writeAsString(text, flush: true);
      await temp.rename(file.path);
    } catch (_) {
      if (temp.existsSync()) temp.deleteSync();
      rethrow;
    }
  }

  Future<bool> check(String code) async {
    try {
      final json =
          jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      if (json['version'] != 1) return false;
      final expected = base64Decode(json['hash'] as String);
      final salt = base64Decode(json['salt'] as String);
      return constantTimeBytesEquality.equals(
        await _hash(code, salt, json['iterations'] as int),
        expected,
      );
    } catch (_) {
      return false;
    }
  }

  Future<void> remove() async {
    if (await exists) await file.delete();
  }
}

const _iterations = 600000;

/// Hors de l'isolat principal : le calcul dure assez pour figer l'interface.
Future<List<int>> _hash(
  String code,
  List<int> salt,
  int iterations,
) => Isolate.run(() async {
  // Sans les pauses de la bibliothèque, inutiles hors de l'isolat principal.
  final pbkdf2 = DartPbkdf2(
    macAlgorithm: const DartHmac(DartSha256()),
    iterations: iterations,
    bits: 256,
    pausePeriod: Duration.zero,
  );
  final key = await pbkdf2.deriveKeyFromPassword(password: code, nonce: salt);
  return key.extractBytes();
});

/// Échéance du verrou. Une fois expirée, elle le reste : après le
/// déverrouillage, en créer une nouvelle.
class LockTimer {
  LockTimer({required this.delay, required this.now}) : _since = now();

  final Duration delay;
  final DateTime Function() now;

  DateTime _since;
  bool _away = false;
  bool _expired = false;

  /// L'appli passe en arrière-plan : le délai part de maintenant. Répété avant
  /// le retour, il ne repousse rien.
  void leave() {
    if (_expired || _away) return;
    _away = true;
    _since = now();
  }

  /// Activité, ou retour dans l'appli.
  void touch() {
    if (expired) return;
    _away = false;
    _since = now();
  }

  bool get expired {
    if (_expired) return true;
    final elapsed = now().difference(_since);
    // Durée négative : l'horloge a reculé, on verrouille.
    return _expired = elapsed.isNegative || elapsed >= delay;
  }
}
