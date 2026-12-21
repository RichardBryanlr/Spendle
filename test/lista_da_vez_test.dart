// Lista da vez (migração 0033): o Paguei tira da lista o que foi comprado e
// deixa no histórico; o histórico põe de volta com um toque; o aviso de item
// lançado aparece uma vez só; e o preço por kg compara tamanhos.
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendle/core/money.dart';
import 'package:spendle/core/year_month.dart';
import 'package:spendle/data/models/models.dart';
import 'package:spendle/features/shopping/shopping_history.dart';
import 'package:spendle/features/shopping/size_compare.dart';
import 'package:spendle/features/shopping/unit_price.dart';
import 'package:spendle/features/scanner/product_code.dart';

import 'usability_test.dart' show openPhone;

/// Item como vem do banco já com as migrações 0030, 0032 e 0033.
ShoppingItem stored(
  String id,
  String name,
  int price, {
  int qty = 1,
  bool checked = false,
  String? launched,
  bool inList = true,
  YearMonth? month,
  String? household,
}) => ShoppingItem.fromMap({
  'id': id,
  'month': (month ?? YearMonth.now()).toKey(),
  'name': name,
  'price_cents': price,
  'quantity': qty,
  'checked': checked,
  'market_id': 'm1',
  'household_id': household,
  'launched_expense_id': launched,
  'bought_on': null,
  'in_list': inList,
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
    test('in_list só vai ao banco com a coluna (0033) ou fora da lista', () {
      final old = ShoppingItem(id: 'x', month: YearMonth.now(), name: 'A');
      expect(old.inList, isTrue);
      expect(old.toMap().containsKey('in_list'), isFalse);
      expect(old.copyWith(inList: false).toMap()['in_list'], isFalse);
      final fromDb = stored('a', 'Leite', 500);
      expect(fromDb.hasInListColumn, isTrue);
      expect(fromDb.toMap()['in_list'], isTrue);
      final out = fromDb.copyWith(inList: false);
      expect(ShoppingItem.fromMap(out.toMap()).inList, isFalse);
      expect(out.copyWith(name: 'Leite 1L').inList, isFalse);
    });

    test('histórico: junta pelo nome, mais comprados primeiro', () {
      final before = YearMonth.now().previous;
      final items = [
        stored('a', 'Leite', 500, checked: true, month: before, inList: false),
        stored('b', 'leite ', 520, checked: true, inList: false),
        stored('c', 'Café', 1800, checked: true, inList: false),
        stored('d', 'Arroz', 2500),
        stored('e', 'Sabão', 900),
        // Outra casa: fica de fora.
        stored('f', 'Cerveja', 900, household: 'h1', checked: true),
      ];
      final history = shoppingHistory(
        items,
        householdId: null,
        companyId: null,
        current: [items[3]],
      );
      // O Arroz está na lista da vez: não aparece no histórico.
      expect(history.map((e) => (e.name, e.times)), [
        ('leite', 2),
        ('Café', 1),
        ('Sabão', 0),
      ]);
      expect(searchHistory(history, 'CAFE').single.name, 'Café');
      expect(searchHistory(history, 'pão'), isEmpty);
      expect(searchHistory(history, ''), hasLength(3));
    });

    test('etiqueta da balança: o produto e o valor do pacote no código', () {
      final a = scaleLabelOf('2032850012030')!;
      expect(a.productCode, '2032850');
      expect(a.totalCents, 1203);
      final b = scaleLabelOf('2 032850 01168 2')!;
      expect(b.productCode, a.productCode);
      expect(b.totalCents, 1168);
      // Dígito trocado, produto comum ou código curto: não é da balança.
      expect(scaleLabelOf('2032850012031'), isNull);
      expect(scaleLabelOf('7891000432679'), isNull);
      expect(scaleLabelOf('20328500'), isNull);
    });

    test('tamanho da embalagem pelo nome', () {
      PackSize s(String name) => packSizeOf(name)!;
      expect(s('Nescau 990g').amount, 990);
      expect(s('NESCAU 2,01KG').amount, closeTo(2010, 0.01));
      expect(s('Leite 12x1L').amount, 12000);
      expect(s('Leite 12x1L').kind, PackKind.volume);
      expect(s('Coca-Cola 600 ml').amount, 600);
      expect(s('Pão 6 un').kind, PackKind.count);
      expect(s('Arroz 5 kg').text, '5 kg');
      expect(packSizeOf('Morango Congelado Fazenda Santa Catarina'), isNull);
      expect(packSizeOf('Vitamina B12'), isNull);
    });

    test('Nescau: o de 2,01 kg sai mais em conta por kg', () {
      final small = packSizeOf('Nescau 990g')!;
      final big = packSizeOf('Nescau 2,01kg')!;
      expect(unitPriceCents(2149, small), 2171);
      // A etiqueta da prateleira mostra R$ 16,37 por kg.
      expect(unitPriceCents(3290, big), 1637);
      final r = compareSizes(small, 2149, big, 3290)!;
      expect(r.bCheaper, isTrue);
      expect(r.percent, closeTo(24.6, 0.1));
      expect(
        sizeComparisonText(a: small, aCents: 2149, b: big, bCents: 3290),
        'A de 2,01kg sai 24,6% mais em conta: '
        '${formatCents(1637)} o kg, contra ${formatCents(2171)} o kg da de 990g.',
      );
      // Peso com volume não compara.
      expect(compareSizes(small, 2149, packSizeOf('1L')!, 500), isNull);
      expect(renameWithSize('Nescau 990g', '2,01kg'), 'Nescau 2,01kg');
      expect(renameWithSize('Nescau', '2,01kg'), 'Nescau 2,01kg');
      expect(unitPriceText('Nescau 990g', 2149), '${formatCents(2171)} o kg');
      expect(unitPriceText('Morango', 2149), isNull);
    });
  });

  group('na tela', () {
    const market = Market(id: 'm1', name: 'Assaí');
    const va = Voucher(
      id: 'va',
      name: 'VA',
      amountCents: 50000,
      uses: ['Mercado'],
    );

    Future<void> openShopping(WidgetTester tester) async {
      await tester.tap(find.text('Compras'));
      await tester.pumpAndSettle();
    }

    testWidgets(
      'Paguei tira da lista o que foi comprado e o histórico devolve',
      (tester) async {
        final repo = await openPhone(tester);
        await repo.markets.upsert(market);
        await repo.vouchers.upsert(va);
        await repo.shoppingItems.upsert(
          stored('a', 'Leite', 500, qty: 2, checked: true),
        );
        await repo.shoppingItems.upsert(
          stored('b', 'Sabão', 1500, checked: true),
        );
        await repo.shoppingItems.upsert(stored('c', 'Arroz', 2500));
        // Lançado antes pela nota fiscal: não entra de novo no gasto.
        await repo.shoppingItems.upsert(
          stored('d', 'Café', 1800, checked: true, launched: 'nota'),
        );
        await openShopping(tester);

        await tester.tap(find.text('Paguei ${formatCents(2500)}'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Lançar'));
        await tester.pumpAndSettle();

        final e = (await repo.voucherExpenses.watchAll().first).single;
        expect(e.amountCents, 2500);
        final items = {
          for (final i in await repo.shoppingItems.watchAll().first) i.id: i,
        };
        // O que foi comprado sai da lista e fica no histórico, ligado ao gasto
        // e com o check (as idas ao mercado do #95 contam com ele).
        expect(items['a']!.inList, isFalse);
        expect(items['a']!.checked, isTrue);
        expect(items['a']!.launchedExpenseId, e.id);
        expect(items['b']!.inList, isFalse);
        expect(items['d']!.inList, isFalse);
        expect(items['d']!.launchedExpenseId, 'nota');
        // O que não foi pego continua na lista da vez.
        expect(items['c']!.inList, isTrue);
        expect(items['c']!.checked, isFalse);

        expect(find.text('Leite'), findsNothing);
        expect(find.text('Arroz'), findsOneWidget);
        expect(find.textContaining('A lista só anota'), findsOneWidget);

        // Próxima ida ao mercado: o Leite volta do histórico com um toque,
        // com o último preço.
        await tester.tap(find.byKey(const ValueKey('historico')));
        await tester.pumpAndSettle();
        expect(find.text('Sabão'), findsOneWidget);
        expect(find.text('Café'), findsOneWidget);
        await tester.enterText(
          find.byKey(const ValueKey('historico-busca')),
          'lei',
        );
        await tester.pumpAndSettle();
        expect(find.text('Sabão'), findsNothing);
        await tester.tap(find.text('Leite'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Pronto'));
        await tester.pumpAndSettle();

        final back = (await repo.shoppingItems.watchAll().first)
            .where((i) => i.name == 'Leite' && i.inList)
            .single;
        expect(back.priceCents, 500);
        expect(back.checked, isFalse);
        expect(back.marketId, 'm1');
        expect(find.text('Leite'), findsOneWidget);
      },
    );

    testWidgets('o lançado pela nota sai da lista com um toque', (
      tester,
    ) async {
      final repo = await openPhone(tester);
      await repo.markets.upsert(market);
      await repo.shoppingItems.upsert(
        stored('a', 'Leite', 500, checked: true, launched: 'nota'),
      );
      await repo.shoppingItems.upsert(stored('b', 'Arroz', 2500));
      await openShopping(tester);
      expect(find.byKey(const ValueKey('paguei')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('lista-para-historico')));
      await tester.pumpAndSettle();
      final items = {
        for (final i in await repo.shoppingItems.watchAll().first) i.id: i,
      };
      expect(items['a']!.inList, isFalse);
      expect(items['b']!.inList, isTrue);
      expect(find.text('Leite'), findsNothing);
    });

    testWidgets('tocar várias vezes no item lançado mostra o aviso uma vez', (
      tester,
    ) async {
      final repo = await openPhone(tester);
      await repo.markets.upsert(market);
      await repo.shoppingItems.upsert(
        stored('a', 'Leite', 500, checked: true, launched: 'g'),
      );
      await openShopping(tester);
      for (var k = 0; k < 4; k++) {
        await tester.tap(find.byTooltip('Já lançado'));
        await tester.pump(const Duration(milliseconds: 300));
      }
      await tester.pumpAndSettle();
      expect(find.textContaining('Esse item já foi lançado'), findsOneWidget);
      // Depois que some, não volta: antes cada toque deixava outro na fila.
      for (var k = 0; k < 3; k++) {
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
      }
      expect(find.textContaining('Esse item já foi lançado'), findsNothing);
      // Um toque novo, depois que o aviso sumiu, mostra de novo.
      await tester.tap(find.byTooltip('Já lançado'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Esse item já foi lançado'), findsOneWidget);
    });

    testWidgets('comparar tamanhos troca o item pelo que sai mais em conta', (
      tester,
    ) async {
      final repo = await openPhone(tester);
      await repo.markets.upsert(market);
      await repo.shoppingItems.upsert(stored('a', 'Nescau 990g', 2149));
      await openShopping(tester);

      await tester.tap(find.byKey(const ValueKey('price-button')));
      await tester.pumpAndSettle();
      expect(find.text('${formatCents(2171)} o kg'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('compare-sizes-button')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('size-b')), '2,01kg');
      final price = find.descendant(
        of: find.byKey(const ValueKey('size-b-price')),
        matching: find.byType(TextField),
      );
      tester.widget<TextField>(price).controller!.text = formatCents(3290);
      await tester.enterText(find.byKey(const ValueKey('size-b')), '2,01kg');
      await tester.pumpAndSettle();
      expect(find.textContaining('24,6% mais em conta'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('size-swap')));
      await tester.pumpAndSettle();

      final item = (await repo.shoppingItems.watchAll().first).single;
      expect(item.name, 'Nescau 2,01kg');
      expect(item.priceCents, 3290);
    });
  });
}
