import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spendle/features/update/update_checker.dart';
import 'package:spendle/features/update/update_info.dart';
import 'package:spendle/ui/theme/spendle_theme.dart';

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

  group('Windows', () {
    setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

    final info = parseUpdateInfo(
      '{"version":"1.0.0","build":64,"apk":"https://github.com/RichardBryanlr/Spendle/releases/download/v1.0.0-build.64/spendle.apk"}',
      installedBuild: 63,
      fallbackApkUrl: fallback,
    )!;

    test('o .zip fica na mesma Release do APK', () {
      expect(
        info.windowsZipUri.toString(),
        'https://github.com/RichardBryanlr/Spendle/releases/download/v1.0.0-build.64/spendle-windows.zip',
      );
      expect(
        windowsZipFor(Uri.parse(fallback)).toString(),
        'https://github.com/RichardBryanlr/Spendle/releases/latest/download/spendle-windows.zip',
      );
      // Fora do GitHub, ou outro arquivo: não há link.
      expect(
        windowsZipFor(Uri.parse('https://exemplo.com/download/spendle.apk')),
        isNull,
      );
      expect(
        windowsZipFor(
          Uri.parse('https://github.com/RichardBryanlr/Spendle/x.apk'),
        ),
        isNull,
      );
    });

    Widget banner(UpdateController c) => MaterialApp(
      theme: SpendleColors.byId('musgo_lima').toThemeData(),
      home: Scaffold(body: UpdateBanner(controller: c)),
    );

    testWidgets('versão nova publicada: faixa com o botão Baixar', (
      tester,
    ) async {
      final c = UpdateController.test()
        ..installedBuild = 63
        ..zipPublished = (_) async => true;
      addTearDown(c.dispose);
      await c.offerDownload(info);
      expect(c.phase, UpdatePhase.available);
      await tester.pumpWidget(banner(c));
      await tester.pumpAndSettle();
      expect(find.text('Saiu uma versão nova do Spendle'), findsOneWidget);
      expect(find.text('Baixar'), findsOneWidget);

      // O X esconde até a próxima versão.
      await tester.tap(find.byTooltip('Esconder'));
      await tester.pumpAndSettle();
      expect(find.text('Saiu uma versão nova do Spendle'), findsNothing);
    });

    testWidgets('o .zip ainda subindo: nada aparece', (tester) async {
      Uri? asked;
      final c = UpdateController.test()
        ..installedBuild = 63
        ..zipPublished = (uri) async {
          asked = uri;
          return false;
        };
      addTearDown(c.dispose);
      await c.offerDownload(info);
      expect(asked, info.windowsZipUri);
      expect(c.phase, UpdatePhase.upToDate);
      expect(c.update, isNull);
      await tester.pumpWidget(banner(c));
      await tester.pumpAndSettle();
      expect(find.text('Saiu uma versão nova do Spendle'), findsNothing);
    });

    test('sem versão nova, ou build instalada desconhecida: nada', () async {
      final c = UpdateController.test()
        ..installedBuild = 0
        ..zipPublished = (_) async => true;
      addTearDown(c.dispose);
      await c.offerDownload(info);
      expect(c.phase, UpdatePhase.upToDate);
      c.installedBuild = 64;
      await c.offerDownload(null);
      expect(c.phase, UpdatePhase.upToDate);
    });
  });
}
