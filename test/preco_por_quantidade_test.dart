// Preço por quantidade (atacarejo): o item guarda o preço normal e as
// faixas, a lista usa a faixa quando a quantidade chega nela e mostra
// quanto falta; a etiqueta traz os dois preços e, quando as bases não
// conhecem o código, o nome.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendle/core/money.dart';
import 'package:spendle/core/year_month.dart';
import 'package:spendle/data/models/models.dart';
import 'package:spendle/data/repositories/supabase_table_repository.dart';
import 'package:spendle/features/shopping/price_tag.dart';
import 'package:spendle/features/shopping/price_tag_camera.dart';
import 'package:spendle/features/shopping/product_name_dialog.dart';
import 'package:spendle/ui/theme/spendle_theme.dart';

import 'usability_test.dart' show openPhone;

const tres = PriceTier(minQuantity: 3, unitCents: 349);
const caixa = PriceTier(minQuantity: 24, unitCents: 339);

ShoppingItem creme({int qty = 1, List<PriceTier> tiers = const [tres]}) =>
    ShoppingItem.fromMap({
      'id': 'a',
      'month': YearMonth.now().toKey(),
      'name': 'Creme de leite Italac 200g',
      'price_cents': 359,
      'quantity': qty,
      'checked': false,
      'market_id': 'm1',
      'household_id': null,
      'launched_expense_id': null,
      'bought_on': null,
      'in_list': true,
      'price_tiers': [for (final t in tiers) t.toMap()],
    });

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
      'tutorial.tips_seen': ['shoppingList'],
    }),
  );

  group('regras', () {
    test('a faixa vale quando a quantidade chega nela', () {
      expect(creme(qty: 1).unitCents, 359);
      expect(creme(qty: 2).totalCents, 718);
      expect(creme(qty: 3).unitCents, 349);
      expect(creme(qty: 3).totalCents, 1047);
      expect(creme(qty: 3).tierApplied, isTrue);
      final caixas = creme(qty: 24, tiers: [tres, caixa]);
      expect(caixas.unitCents, 339);
    });

    test('a próxima faixa diz quanto falta', () {
      expect(creme(qty: 1).nextTier, tres);
      expect(creme(qty: 3).nextTier, isNull);
      expect(creme(qty: 5, tiers: [tres, caixa]).nextTier, caixa);
      expect(creme(tiers: const []).nextTier, isNull);
    });

    test('faixas vão e voltam do banco; sem coluna e sem faixas, não vão', () {
      final item = creme(tiers: [caixa, tres]);
      expect(item.hasPriceTiersColumn, isTrue);
      expect(item.priceTiers, [tres, caixa]);
      expect(ShoppingItem.fromMap(item.toMap()).priceTiers, [tres, caixa]);
      final old = ShoppingItem(id: 'x', month: YearMonth.now(), name: 'A');
      expect(old.toMap().containsKey('price_tiers'), isFalse);
      expect(old.copyWith(priceTiers: [tres]).toMap()['price_tiers'], [
        tres.toMap(),
      ]);
      // Banco sem a migração 0034: grava sem a coluna em vez de dar erro.
      expect(SupabaseTableRepository.optionalColumns, contains('price_tiers'));
    });

    test('faixa que não baixa o preço fica de fora', () {
      expect(
        cleanPriceTiers([
          const PriceTier(minQuantity: 6, unitCents: 349),
          tres,
          const PriceTier(minQuantity: 1, unitCents: 100),
          const PriceTier(minQuantity: 12, unitCents: 360),
        ], normalCents: 359),
        [tres],
      );
      expect(parsePriceTiers('lixo'), isEmpty);
    });
  });

  group('na tela', () {
    const market = Market(id: 'm1', name: 'Assaí');

    Future<void> openShopping(WidgetTester tester) async {
      await tester.tap(find.text('Compras'));
      await tester.pumpAndSettle();
    }

    testWidgets('mostra quanto falta e usa o preço da faixa', (tester) async {
      final repo = await openPhone(tester);
      await repo.markets.upsert(market);
      await repo.shoppingItems.upsert(creme());
      await openShopping(tester);
      expect(find.text('+2: ${formatCents(349)}'), findsOneWidget);
      expect(
        find.byTooltip('Leve mais 2 e pague ${formatCents(349)} cada'),
        findsOneWidget,
      );

      // Um toque no selo leva a quantidade até a faixa.
      await tester.tap(find.byKey(const ValueKey('tier-chip')));
      await tester.pumpAndSettle();
      final item = (await repo.shoppingItems.watchAll().first).single;
      expect(item.quantity, 3);
      expect(item.totalCents, 1047);
      expect(find.text('${formatCents(349)} cada'), findsOneWidget);
      expect(
        find.byTooltip(
          'Preço por quantidade: ${formatCents(349)} cada '
          '(normal ${formatCents(359)})',
        ),
        findsOneWidget,
      );
    });

    testWidgets('o painel de preço cadastra a faixa à mão', (tester) async {
      final repo = await openPhone(tester);
      await repo.markets.upsert(market);
      await repo.shoppingItems.upsert(creme(tiers: const []));
      await openShopping(tester);

      await tester.tap(find.byKey(const ValueKey('price-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('add-tier')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('tier-qty')), '3');
      tester
          .widget<TextField>(find.byKey(const ValueKey('tier-price')))
          .controller!
          .text = formatCents(
        349,
      );
      await tester.tap(find.text('Salvar'));
      await tester.pumpAndSettle();

      final item = (await repo.shoppingItems.watchAll().first).single;
      expect(item.priceCents, 359);
      expect(item.priceTiers, [tres]);
    });
  });

  group('etiqueta', () {
    testWidgets('a câmera mostra o preço por quantidade lido', (tester) async {
      final scanner = GlobalKey<PriceTagScannerState>();
      await tester.pumpWidget(
        MaterialApp(home: PriceTagScanner(key: scanner, startCamera: false)),
      );
      for (var k = 0; k < 3; k++) {
        scanner.currentState!.debugRead(
          const PriceTag(priceCents: 359, tiers: [tres]),
        );
      }
      await tester.pump();
      expect(find.text(formatCents(359)), findsOneWidget);
      expect(
        find.text('A partir de 3: ${formatCents(349)} cada'),
        findsOneWidget,
      );
    });

    testWidgets('sem nome nas bases, o nome vem da etiqueta sozinho', (
      tester,
    ) async {
      final lookup = Completer<String?>();
      var reads = 0;
      ProductNameResult? result;
      await tester.pumpWidget(
        MaterialApp(
          theme: SpendleColors.all.first.toThemeData(),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () async =>
                      result = await showProductNameDialogWithTag(
                        context,
                        code: '7898080640222',
                        lookup: lookup.future,
                        readTag: (_) async {
                          reads++;
                          return const PriceTag(
                            priceCents: 359,
                            name: 'Cr Leite Italac Tp200g',
                            tiers: [tres],
                          );
                        },
                      ),
                  child: const Text('Ler'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Ler'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(reads, 0);
      lookup.complete(null);
      await tester.pumpAndSettle();
      expect(reads, 1);
      expect(find.text('Cr Leite Italac Tp200g'), findsOneWidget);
      expect(find.textContaining('Peguei o nome da etiqueta'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Creme de leite Italac');
      await tester.tap(find.text('Adicionar'));
      await tester.pumpAndSettle();
      expect(result!.name, 'Creme de leite Italac');
      expect(result!.tag!.tiers, [tres]);
    });

    testWidgets('com o nome achado, a câmera não abre', (tester) async {
      var reads = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: SpendleColors.all.first.toThemeData(),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => showProductNameDialogWithTag(
                    context,
                    code: '7891000100103',
                    lookup: Future.value('Leite Ninho'),
                    readTag: (_) async {
                      reads++;
                      return null;
                    },
                  ),
                  child: const Text('Ler'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Ler'));
      await tester.pumpAndSettle();
      expect(reads, 0);
      expect(find.text('Leite Ninho'), findsOneWidget);
    });
  });
}
