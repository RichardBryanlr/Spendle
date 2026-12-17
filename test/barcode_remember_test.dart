import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendle/core/money.dart';
import 'package:spendle/features/shopping/product_memory.dart';
import 'package:spendle/features/scanner/scanner_screen.dart';
import 'package:spendle/ui/theme/spendle_theme.dart';

import 'mobile_shell_test.dart' show field;
import 'voucher_uses_test.dart' show openWithVouchers;

void main() {
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await initializeDateFormatting('pt_BR');
  });
  setUp(
    () => SharedPreferences.setMockInitialValues({
      'tutorial.welcome_seen': true,
      'tutorial.about_you_seen': true,
      'tutorial.intros_seen': [
        'home',
        'shopping',
        'vouchers',
        'settings',
        'plan',
        'goals',
        'households',
        'financing',
        'cards',
        'billImport',
      ],
    }),
  );

  testWidgets('número digitado que não é código de produto é recusado', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    String? result = 'nada';
    await tester.pumpWidget(
      MaterialApp(
        theme: SpendleColors.byId('musgo_lima').toThemeData(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async =>
                  result = await scanCode(context, ScanKind.barcode),
              child: const Text('ler'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('ler'));
    await tester.pumpAndSettle();
    // O código curto do verso do tubo de pasta de dente.
    await tester.enterText(find.byType(EditableText), '015410');
    await tester.tap(find.text('Usar'));
    await tester.pumpAndSettle();
    expect(result, isNull);
    expect(find.textContaining('Confira os 13 números'), findsOneWidget);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets(
    'gasto no vale: o nome digitado de um código novo fica guardado',
    (tester) async {
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      // Nenhuma base aberta conhece o código.
      productLookupClient = () =>
          MockClient((_) async => http.Response('{"status":0}', 404));
      addTearDown(() => productLookupClient = http.Client.new);
      final repo = await openWithVouchers(tester);
      await tester.tap(find.text('Vales'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Adicionar gasto'));
      await tester.pumpAndSettle();
      // Sem câmera (como no Windows), o código é digitado.
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      await tester.tap(find.byTooltip('Ler código de barras'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText).last, '7891024134702');
      await tester.tap(find.text('Usar'));
      // A busca nas bases abertas não acha nada nos testes (sem internet).
      await tester.pumpAndSettle();
      debugDefaultTargetPlatformOverride = null;

      expect(find.textContaining('Não achei esse produto'), findsOneWidget);
      await tester.enterText(field('Nome'), 'Colgate Total 12 90g');
      await tester.enterText(field(formatCents(0)), '${formatCents(0)}1299');
      await tester.enterText(field('Tipo *'), 'Mercado');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Adicionar'));
      await tester.pumpAndSettle();

      final product = (await repo.products.watchAll().first).single;
      expect(product.barcode, '7891024134702');
      expect(product.name, 'Colgate Total 12 90g');
      debugDefaultTargetPlatformOverride = null;
    },
  );
}
