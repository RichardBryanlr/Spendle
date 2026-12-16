import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:spendle/features/update/apk_download.dart';
import 'package:spendle/features/update/update_info.dart';

// SHA-256 de "spendle" (conferido com sha256sum).
const _hash =
    '5c384bbd4b457ab14c9120d7b94c08fcc609decbcd4c6ba23ec6874fe70d4ca8';

void main() {
  const fallback =
      'https://github.com/x/y/releases/latest/download/spendle.apk';

  test('version.json traz a impressão digital do APK', () {
    final sha = 'A' * 64;
    final u = parseUpdateInfo(
      jsonEncode({
        'build': 9,
        'version': '1.0.0',
        'apk': 'https://github.com/x/y/releases/download/v1/spendle.apk',
        'sha256': sha,
      }),
      installedBuild: 1,
      fallbackApkUrl: fallback,
    )!;
    expect(u.sha256, 'a' * 64, reason: 'fica em minúsculas');
  });

  test('impressão digital estranha é ignorada', () {
    expect(parseSha256(null), isNull);
    expect(parseSha256(12), isNull);
    expect(parseSha256('abc'), isNull);
    expect(parseSha256('g' * 64), isNull);
    expect(parseSha256('${'a' * 64}0'), isNull);
    expect(parseSha256(' ${'0' * 64} '), '0' * 64);
    final old = parseUpdateInfo(
      '{"build":9,"apk":"$fallback"}',
      installedBuild: 1,
      fallbackApkUrl: fallback,
    )!;
    expect(old.sha256, isNull, reason: 'version.json antigo continua valendo');
  });

  group('conferir o APK baixado', () {
    late Directory dir;
    late File apk;
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('spendle_apk');
      apk = File('${dir.path}/spendle-9.apk')..writeAsStringSync('spendle');
    });
    tearDown(() => dir.delete(recursive: true));

    test('o hash calculado é o do conteúdo', () async {
      expect(await sha256OfFile(apk), _hash);
    });

    test('bate: fica o arquivo', () async {
      await verifyApk(apk, await sha256OfFile(apk));
      expect(apk.existsSync(), isTrue);
    });

    test('não bate: apaga o arquivo e avisa', () async {
      await expectLater(
        verifyApk(apk, 'f' * 64),
        throwsA(isA<ApkChecksumException>()),
      );
      expect(apk.existsSync(), isFalse);
    });

    test('sem impressão digital não confere nada', () async {
      await verifyApk(apk, null);
      expect(apk.existsSync(), isTrue);
    });
  });
}
