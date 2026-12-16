import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendle/app.dart';
import 'package:spendle/core/card_brands.dart';
import 'package:spendle/data/repositories/spendle_repository.dart';
import 'package:spendle/features/cards/card_editor.dart';
import 'package:spendle/features/tutorial/tutorial.dart';
import 'package:spendle/features/update/apk_download.dart';
import 'package:spendle/features/update/update_info.dart';
import 'package:spendle/state/providers.dart';
import 'package:spendle/ui/theme/spendle_theme.dart';
import 'package:spendle/ui/widgets/spendle_widgets.dart';

Widget themed(Widget child, {String theme = 'default'}) => MaterialApp(
  theme: SpendleColors.byId(theme).toThemeData(),
  home: Scaffold(body: Center(child: child)),
);

void main() {
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await initializeDateFormatting('pt_BR');
  });

  group('cores dos bancos', () {
    test('acha o banco pelo apelido', () {
      expect(brandForNickname('Nubank Ultravioleta')?.name, 'Nubank');
      expect(brandForNickname('itau personnalite')?.name, 'Itaú');
      expect(brandForNickname('Cartão BB')?.name, 'Banco do Brasil');
      expect(brandForNickname('Mercado Pago')?.name, 'Mercado Pago');
    });

    test('não confunde palavras parecidas', () {
      expect(brandForNickname('Internet'), isNull);
      expect(brandForNickname('Cartão da mãe'), isNull);
      expect(brandForNickname(''), isNull);
    });

    test('Itaú é laranja e Nubank é roxo', () {
      final itau = cardBrands.firstWhere((b) => b.name == 'Itaú');
      final nubank = cardBrands.firstWhere((b) => b.name == 'Nubank');
      expect(
        HSLColor.fromColor(Color(itau.color)).hue,
        inInclusiveRange(20, 40),
      );
      expect(
        HSLColor.fromColor(Color(nubank.color)).hue,
        inInclusiveRange(270, 290),
      );
    });
  });

  group('contraste dos campos', () {
    for (final t in SpendleColors.all) {
      test('texto legível nos campos do tema ${t.id}', () {
        final fill = t.fieldFill;
        final ratio = _contrast(t.onField, fill);
        expect(ratio, greaterThanOrEqualTo(4.5), reason: t.id);
        // A borda se destaca do fundo da janela.
        expect(
          _contrast(t.fieldBorder.withAlpha(255), t.window),
          greaterThan(1.3),
        );
      });
    }
  });

  group('atualizador', () {
    test('procura de novo depois de 15 minutos', () {
      final t = DateTime(2026, 12, 15, 10);
      expect(shouldCheckAgain(null, t), isTrue);
      expect(shouldCheckAgain(t, t.add(const Duration(minutes: 5))), isFalse);
      expect(shouldCheckAgain(t, t.add(const Duration(minutes: 16))), isTrue);
    });

    test('instala sozinho só ao abrir, com o arquivo pronto e uma vez', () {
      expect(
        shouldAutoInstall(
          coldStart: true,
          alreadyDownloaded: true,
          canInstall: true,
          build: 21,
          autoTriedBuild: null,
        ),
        isTrue,
      );
      expect(
        shouldAutoInstall(
          coldStart: true,
          alreadyDownloaded: true,
          canInstall: true,
          build: 21,
          autoTriedBuild: 21,
        ),
        isFalse,
      );
      expect(
        shouldAutoInstall(
          coldStart: false,
          alreadyDownloaded: true,
          canInstall: true,
          build: 21,
          autoTriedBuild: null,
        ),
        isFalse,
      );
      expect(
        shouldAutoInstall(
          coldStart: true,
          alreadyDownloaded: false,
          canInstall: true,
          build: 21,
          autoTriedBuild: null,
        ),
        isFalse,
      );
    });

    test('espera cada vez mais antes de tentar de novo', () {
      final delays = [for (var i = 0; i < 6; i++) retryDelay(i)];
      for (var i = 1; i < delays.length; i++) {
        expect(delays[i], greaterThanOrEqualTo(delays[i - 1]));
      }
    });

    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('spendle_dl'));
    tearDown(() => dir.deleteSync(recursive: true));

    final bytes = List<int>.generate(1000, (i) => i % 251);
    final url = Uri.parse('https://exemplo.invalid/spendle.apk');

    test('continua um download interrompido de onde parou', () async {
      final target = File('${dir.path}/spendle-21.apk');
      File('${target.path}.part').writeAsBytesSync(bytes.sublist(0, 400));
      String? range;
      final client = MockClient((req) async {
        range = req.headers['range'];
        return http.Response.bytes(
          bytes.sublist(400),
          206,
          headers: {'content-range': 'bytes 400-999/1000'},
        );
      });
      final file = await downloadResumable(url, target, client: client);
      expect(range, 'bytes=400-');
      expect(file.readAsBytesSync(), bytes);
      expect(File('${target.path}.part').existsSync(), isFalse);
    });

    test('recomeça quando o servidor manda o arquivo inteiro', () async {
      final target = File('${dir.path}/spendle-21.apk');
      File('${target.path}.part').writeAsBytesSync([9, 9, 9]);
      final client = MockClient((_) async => http.Response.bytes(bytes, 200));
      final file = await downloadResumable(url, target, client: client);
      expect(file.readAsBytesSync(), bytes);
    });

    test('download cortado não vira APK', () async {
      final target = File('${dir.path}/spendle-21.apk');
      // O servidor diz 1000 bytes, mas a conexão cai depois de 300.
      final client = MockClient.streaming(
        (_, _) async => http.StreamedResponse(
          Stream.value(bytes.sublist(0, 300)),
          200,
          contentLength: 1000,
        ),
      );
      await expectLater(
        downloadResumable(url, target, client: client),
        throwsA(anything),
      );
      expect(target.existsSync(), isFalse);
      // O pedaço fica guardado para continuar depois.
      expect(File('${target.path}.part').lengthSync(), 300);
    });
  });

  group('botão de trilho', () {
    testWidgets('tocar na outra opção troca', (tester) async {
      var index = 0;
      await tester.pumpWidget(
        themed(
          StatefulBuilder(
            builder: (context, setState) => SizedBox(
              width: 340,
              child: PillTabs(
                labels: const ['Despesas mensais', 'Gastos Avulsos'],
                index: index,
                onChanged: (i) => setState(() => index = i),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Gastos Avulsos'));
      await tester.pumpAndSettle();
      expect(index, 1);
    });

    testWidgets('o marcador não sai do trilho enquanto corre', (tester) async {
      var index = 0;
      await tester.pumpWidget(
        themed(
          StatefulBuilder(
            builder: (context, setState) => SizedBox(
              width: 340,
              child: PillTabs(
                labels: const ['Despesas mensais', 'Gastos Avulsos'],
                index: index,
                onChanged: (i) => setState(() => index = i),
              ),
            ),
          ),
        ),
      );
      final marker = find.descendant(
        of: find.byType(PillTabs),
        matching: find.byType(Positioned),
      );
      final track = find.ancestor(of: marker, matching: find.byType(Stack));
      Future<void> run() async {
        // Quadro a quadro, inclusive no "quique" do fim da animação.
        for (var t = 0; t < 400; t += 16) {
          await tester.pump(const Duration(milliseconds: 16));
          final inner = tester.getRect(track.first);
          final rect = tester.getRect(marker);
          expect(rect.left, greaterThanOrEqualTo(inner.left - 0.01));
          expect(rect.right, lessThanOrEqualTo(inner.right + 0.01));
        }
      }

      await tester.tap(find.text('Gastos Avulsos'));
      await run();
      await tester.tap(find.text('Despesas mensais'));
      await run();
      expect(index, 0);
    });

    testWidgets('arrastar o marcador troca', (tester) async {
      var index = 0;
      await tester.pumpWidget(
        themed(
          StatefulBuilder(
            builder: (context, setState) => SizedBox(
              width: 340,
              child: PillTabs(
                labels: const ['Despesas mensais', 'Gastos Avulsos'],
                index: index,
                onChanged: (i) => setState(() => index = i),
              ),
            ),
          ),
        ),
      );
      await tester.drag(find.text('Despesas mensais'), const Offset(200, 0));
      await tester.pumpAndSettle();
      expect(index, 1);
      await tester.drag(find.text('Gastos Avulsos'), const Offset(-200, 0));
      await tester.pumpAndSettle();
      expect(index, 0);
    });
  });

  testWidgets('escolher o banco pinta o cartão e sugere o nome', (
    tester,
  ) async {
    final name = TextEditingController();
    final closing = TextEditingController(text: '1');
    final color = ValueNotifier<int>(0xFF888888);
    await tester.pumpWidget(
      themed(
        SingleChildScrollView(
          child: SizedBox(
            width: 420,
            child: CardEditorForm(
              name: name,
              closing: closing,
              color: color,
              editing: false,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Itaú').first);
    await tester.pumpAndSettle();
    expect(color.value, cardBrands.firstWhere((b) => b.name == 'Itaú').color);
    expect(name.text, 'Itaú');
  });

  group('tutorial', () {
    tearDown(Tutorial.instance.resetForTest);

    testWidgets('dica some com Entendi e não volta', (tester) async {
      SharedPreferences.setMockInitialValues({'tutorial.welcome_seen': true});
      Tutorial.instance.resetForTest();
      await tester.pumpWidget(
        themed(SizedBox(width: 360, child: TipBubble.single(SpendleTip.cards))),
      );
      await tester.pumpAndSettle();
      expect(find.text('Seus cartões'), findsOneWidget);
      await tester.tap(find.text('Entendi'));
      await tester.pumpAndSettle();
      expect(find.text('Seus cartões'), findsNothing);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList('tutorial.tips_seen'), contains('cards'));
    });

    testWidgets('primeira vez no app mostra as boas-vindas', (tester) async {
      SharedPreferences.setMockInitialValues({});
      Tutorial.instance.resetForTest();
      tester.view.physicalSize = const Size(390, 844) * 2;
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            repositoryProvider.overrideWithValue(SpendleRepository.memory()),
          ],
          child: const SpendleApp(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Boas-vindas ao Spendle'), findsOneWidget);
      await tester.tap(find.text('Pular'));
      await tester.pumpAndSettle();
      expect(find.text('Boas-vindas ao Spendle'), findsNothing);
      expect(Tutorial.instance.welcomeSeen, isTrue);
      // Depois das boas-vindas, a primeira dica da tela inicial explica o
      // Livre para gastar.
      expect(find.textContaining('menos os gastos avulsos'), findsOneWidget);
      await tester.tap(find.text('Entendi'));
      await tester.pumpAndSettle();
      expect(find.text('Despesas mensais e gastos avulsos'), findsOneWidget);
    });
  });
}

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}
