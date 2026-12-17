import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_diary/lock.dart';

void main() {
  group('CodeStore', () {
    late Directory dir;
    late File file;
    late CodeStore store;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('lock');
      // Sous-dossier absent : `set` doit le créer.
      file = File('${dir.path}/prive/verrou.json');
      store = CodeStore(file);
    });
    tearDown(() => dir.deleteSync(recursive: true));

    Map<String, dynamic> content() =>
        jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;

    test('bon et mauvais code', () async {
      expect(await store.exists, false);
      expect(await store.check('1234'), false);
      await store.set('1234');
      expect(await store.exists, true);
      expect(await store.check('1234'), true);
      expect(await store.check('1235'), false);
      expect(await store.check(''), false);
      await store.remove();
      expect(await store.exists, false);
      expect(await store.check('1234'), false);
    });

    test('empreinte PBKDF2-HMAC-SHA256 à 600 000 itérations', () async {
      // Calculée par hashlib.pbkdf2_hmac de Python, sel 0..15.
      file.createSync(recursive: true);
      file.writeAsStringSync(
        jsonEncode({
          'version': 1,
          'iterations': 600000,
          'salt': 'AAECAwQFBgcICQoLDA0ODw==',
          'hash': 'OwfdFOZidMHC5LNpDxgsuPqpejn/Pqxhuvet8ouHIu8=',
        }),
      );
      expect(await store.check('clé 42'), true);
    });

    test('version et itérations lues dans le fichier', () async {
      await store.set('1234');
      expect(content()['version'], 1);
      expect(content()['iterations'], 600000);
      // Calculée par hashlib.pbkdf2_hmac de Python, sel 0..15, 1 itération.
      file.writeAsStringSync(
        jsonEncode({
          'version': 1,
          'iterations': 1,
          'salt': 'AAECAwQFBgcICQoLDA0ODw==',
          'hash': 'Y0xtVb7H72s8cS9u4BJ8zBC5T0A7qF+9ovHSbU1/p4s=',
        }),
      );
      expect(await store.check('clé 42'), true);
      // Version inconnue : refusé, le verrou reste.
      file.writeAsStringSync(jsonEncode({...content(), 'version': 2}));
      expect(await store.check('clé 42'), false);
    });

    test('le fichier ne contient pas le code', () async {
      await store.set('motdepasse');
      expect(file.readAsStringSync(), isNot(contains('motdepasse')));
      expect(
        file.readAsStringSync(),
        isNot(contains(base64Encode(utf8.encode('motdepasse')))),
      );
      expect(file.parent.listSync(), hasLength(1));
    });

    test('deux sels différents', () async {
      await store.set('1234');
      final first = content();
      await store.set('1234');
      expect(base64Decode(first['salt'] as String), hasLength(16));
      expect(content()['salt'], isNot(first['salt']));
      expect(content()['hash'], isNot(first['hash']));
    });

    test('3 caractères refusés', () async {
      await expectLater(store.set('123'), throwsArgumentError);
      // Deux émojis font 4 unités UTF-16 mais 2 caractères.
      await expectLater(store.set('🔒🔒'), throwsArgumentError);
      expect(await store.exists, false);
      await store.set('1234');
      await expectLater(store.set('123'), throwsArgumentError);
      expect(await store.check('1234'), true);
    });

    test('fichier illisible : check faux, exists vrai', () async {
      file.createSync(recursive: true);
      for (final bytes in [
        <int>[],
        utf8.encode('{'),
        utf8.encode('[]'),
        utf8.encode('{"salt":"AAAA","hash":""}'),
        <int>[0xff, 0xfe],
      ]) {
        file.writeAsBytesSync(bytes);
        expect(await store.check('1234'), false);
        expect(await store.exists, true);
      }
      file.deleteSync();
      Directory(file.path).createSync();
      expect(await store.check('1234'), false);
      expect(await store.exists, true);
    });
  });

  group('LockTimer', () {
    late DateTime time;
    late LockTimer timer;
    void wait(int seconds) => time = time.add(Duration(seconds: seconds));

    setUp(() {
      time = DateTime(2026, 12, 17, 12);
      timer = LockTimer(delay: const Duration(minutes: 1), now: () => time);
    });

    test('expiré à 1 min pile, pas à 59 s', () {
      timer.leave();
      wait(59);
      expect(timer.expired, false);
      wait(1);
      expect(timer.expired, true);
    });

    test('touch repousse l\'échéance', () {
      wait(50);
      timer.touch();
      wait(59);
      expect(timer.expired, false);
      wait(1);
      expect(timer.expired, true);
    });

    test('le délai part du départ, pas de la dernière activité', () {
      wait(600);
      timer.leave();
      expect(timer.expired, false);
      wait(59);
      expect(timer.expired, false);
    });

    test('un second leave ne repousse pas l\'échéance', () {
      timer.leave();
      wait(40);
      timer.leave();
      wait(20);
      expect(timer.expired, true);
    });

    test('une fois expiré, le reste malgré touch et leave', () {
      wait(60);
      timer.touch();
      expect(timer.expired, true);
      timer.leave();
      expect(timer.expired, true);
    });

    test('horloge reculée : expiré, et le reste', () {
      timer.leave();
      wait(-3600);
      expect(timer.expired, true);
      wait(3600);
      expect(timer.expired, true);
    });
  });
}
