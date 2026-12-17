import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendle/features/shopping/product_memory.dart';

import 'mobile_shell_test.dart' show field;
import 'usability_test.dart' show openPhone;
import 'voucher_uses_test.dart' show openWithVouchers;

/// As bases abertas respondem só quando [answer] terminar: a primeira acha o
/// produto, as outras não.
void slowLookup(Completer<void> answer) {
  productLookupClient = () => MockClient((request) async {
    await answer.future;
    if (request.url.host == 'world.openfoodfacts.org') {
      return http.Response(
        '{"status":1,"product":{"product_name":"Creme Dental Colgate Total 12",'
        '"quantity":"90g"}}',
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }
    return http.Response('{"status":0}', 404);
  });
  addTearDown(() => productLookupClient = http.Client.new);
}

/// Digita o código no lugar da câmera (como no Windows) e confirma.
Future<void> typeCode(WidgetTester tester, String code) async {
  debugDefaultTargetPlatformOverride = TargetPlatform.windows;
  await tester.tap(find.byTooltip('Ler código de barras').first);
  await tester.pumpAndSettle();
  await tester.enterText(find.byType(EditableText).last, code);
  await tester.tap(find.text('Usar'));
  debugDefaultTargetPlatformOverride = null;
  // Alguns quadros: a busca ainda não respondeu.
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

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

  testWidgets(
    'lista de compras: a janela do produto abre antes da busca terminar',
    (tester) async {
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final answer = Completer<void>();
      slowLookup(answer);
      final repo = await openPhone(tester);
      await tester.tap(find.text('Compras'));
      await tester.pumpAndSettle();

      await typeCode(tester, '7891024134702');
      // A janela já está aberta, avisando que procura o nome.
      expect(find.text('Produto lido'), findsOneWidget);
      expect(
        find.textContaining('Procurando o nome do código 7891024134702'),
        findsOneWidget,
      );

      // A busca responde e o nome entra no campo.
      answer.complete();
      await tester.pumpAndSettle();
      expect(find.textContaining('Achei o nome'), findsOneWidget);
      expect(find.text('Creme Dental Colgate Total 12 90g'), findsOneWidget);

      await tester.tap(find.text('Adicionar'));
      await tester.pumpAndSettle();
      final items = await repo.shoppingItems.watchAll().first;
      expect(items.single.name, 'Creme Dental Colgate Total 12 90g');
      expect(items.single.barcode, '7891024134702');
    },
  );

  testWidgets('lista de compras: o nome digitado durante a busca fica', (
    tester,
  ) async {
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final answer = Completer<void>();
    slowLookup(answer);
    final repo = await openPhone(tester);
    await tester.tap(find.text('Compras'));
    await tester.pumpAndSettle();

    await typeCode(tester, '7891024134702');
    await tester.enterText(field('Ex.: Café Pilão 500g'), 'Colgate');
    answer.complete();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Adicionar'));
    await tester.pumpAndSettle();
    final items = await repo.shoppingItems.watchAll().first;
    expect(items.single.name, 'Colgate');
  });

  testWidgets('gasto no vale: avisa que procura e depois preenche o nome', (
    tester,
  ) async {
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final answer = Completer<void>();
    slowLookup(answer);
    await openWithVouchers(tester);
    await tester.tap(find.text('Vales'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Adicionar gasto'));
    await tester.pumpAndSettle();

    await typeCode(tester, '7891024134702');
    expect(
      find.textContaining('Procurando o nome do código 7891024134702'),
      findsOneWidget,
    );

    answer.complete();
    await tester.pumpAndSettle();
    expect(find.textContaining('Procurando o nome'), findsNothing);
    expect(find.text('Creme Dental Colgate Total 12 90g'), findsOneWidget);
  });
}
