import 'package:flutter_test/flutter_test.dart';
import 'package:spendle/features/update/update_info.dart';

const fallback =
    'https://github.com/RichardBryanlr/Spendle/releases/latest/download/spendle.apk';

void main() {
  group('version.json', () {
    test('versão nova usa o APK exato da build', () {
      final u = parseUpdateInfo(
        '{"version":"1.0.0","build":42,"apk":"https://github.com/RichardBryanlr/Spendle/releases/download/v1.0.0-build.42/spendle.apk"}',
        installedBuild: 41,
        fallbackApkUrl: fallback,
      );
      expect(u, isNotNull);
      expect(u!.build, 42);
      expect(u.version, '1.0.0');
      expect(u.apkUri.path, endsWith('/v1.0.0-build.42/spendle.apk'));
      expect(u.fileName, 'spendle-42.apk');
    });

    test('mesma build ou mais velha não é atualização', () {
      for (final installed in [42, 43]) {
        expect(
          parseUpdateInfo(
            '{"version":"1.0.0","build":42}',
            installedBuild: installed,
            fallbackApkUrl: fallback,
          ),
          isNull,
        );
      }
    });

    test('sem campo apk (site antigo) usa o link fixo', () {
      final u = parseUpdateInfo(
        '{"version":"1.0.0","build":7}',
        installedBuild: 1,
        fallbackApkUrl: fallback,
      );
      expect(u!.apkUri.toString(), fallback);
    });

    test('apk fora do GitHub ou sem https é ignorado', () {
      for (final apk in [
        'http://github.com/x/spendle.apk',
        'https://exemplo.com/spendle.apk',
        'https://github.com.exemplo.com/spendle.apk',
        'https://github.com:8443/spendle.apk',
      ]) {
        final u = parseUpdateInfo(
          '{"build":7,"apk":"$apk"}',
          installedBuild: 1,
          fallbackApkUrl: fallback,
        );
        expect(u!.apkUri.toString(), fallback, reason: apk);
      }
    });

    test('arquivo estragado não quebra', () {
      for (final body in ['', 'oi', '[1,2]', '{"build":"x"}']) {
        expect(
          () => parseUpdateInfo(
            body,
            installedBuild: 1,
            fallbackApkUrl: fallback,
          ),
          returnsNormally,
          reason: body,
        );
      }
      expect(
        parseUpdateInfo('oi', installedBuild: 1, fallbackApkUrl: fallback),
        isNull,
      );
    });
  });

  test('nome do APK baixado', () {
    expect(buildFromApkFileName(apkFileName(15)), 15);
    expect(buildFromApkFileName('spendle-15.apk.part'), isNull);
    expect(buildFromApkFileName('outro.apk'), isNull);
  });
}
