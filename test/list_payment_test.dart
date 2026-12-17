import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendle/core/money.dart';
import 'package:spendle/core/year_month.dart';
import 'package:spendle/data/models/models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:spendle/data/repositories/spendle_repository.dart';
import 'package:spendle/features/receipts/nfce.dart';
import 'package:spendle/features/receipts/receipt_import.dart';
import 'package:spendle/features/shopping/list_payment.dart';
import 'package:spendle/state/providers.dart';

import 'mobile_shell_test.dart' show field;
import 'usability_test.dart' show openPhone;

/// Item como vem do banco já com a migração 0029 (coluna presente).
ShoppingItem stored(
  String id,
  String name,
  int price, {
  int qty = 1,
  bool checked = false,
  String? launched,
  String market = 'm1',
}) => ShoppingItem.fromMap({
  'id': id,
  'month': YearMonth.now().toKey(),
  'name': name,
  'price_cents': price,
  'quantity': qty,
  'checked': checked,
  'market_id': market,
  'launched_expense_id': launched,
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
    test('só o que tem check e ainda não foi lançado entra no Paguei', () {
      final p = listPaymentOf([
        stored('a', 'Leite', 500, qty: 2, checked: true),
        stored('b', 'Arroz', 2500),
        stored('c', 'Sabão', 1200, checked: true, launched: 'g1'),
        stored('d', 'Café', 1800, checked: true),
      ]);
      expect(p.pending.map((i) => i.id), ['a', 'd']);
      expect(p.pendingCents, 2800);
      expect(p.launchedCents, 1200);
    });

    test('a marca de lançado só vai ao banco com a coluna ou com valor', () {
      final fresh = ShoppingItem(id: 'x', month: YearMonth.now(), name: 'A');
      expect(fresh.toMap().containsKey('launched_expense_id'), isFalse);
      expect(
        fresh.copyWith(launchedExpenseId: 'g').toMap()['launched_expense_id'],
        'g',
      );
      final fromDb = stored('y', 'B', 100);
      expect(fromDb.hasLaunchedColumn, isTrue);
      expect(fromDb.toMap().containsKey('launched_expense_id'), isTrue);
      final launched = fromDb.copyWith(launchedExpenseId: 'g2');
      expect(ShoppingItem.fromMap(launched.toMap()).launchedExpenseId, 'g2');
      // Renomear não perde a marca.
      expect(launched.copyWith(name: 'C').launched, isTrue);
    });

    test('parte sugerida: o que sobra no vale, sem passar do que falta', () {
      const v = Voucher(id: 'v', name: 'VA', amountCents: 60000);
      expect(suggestedPart(30000, voucher: v, free: 20000), 20000);
      expect(suggestedPart(15000, voucher: v, free: 20000), 15000);
      // Vale sem saldo, ou outro pagamento: tudo o que falta.
      expect(suggestedPart(15000, voucher: v), 15000);
      expect(suggestedPart(15000), 15000);
      expect(suggestedPart(0, voucher: v, free: 100), 0);
    });

    test('o que sobra no vale conta só o mês do vale', () {
      const v = Voucher(id: 'v', name: 'VA', amountCents: 60000, reloadDay: 5);
      final expenses = [
        // 03/12 ainda é o mês de novembro do vale (renova dia 5).
        VoucherExpense(
          id: '1',
          month: const YearMonth(2026, 12),
          date: DateTime(2026, 12, 3),
          category: 'Mercado',
          name: 'A',
          amountCents: 10000,
          voucherId: 'v',
        ),
        VoucherExpense(
          id: '2',
          month: const YearMonth(2026, 12),
          date: DateTime(2026, 12, 10),
          category: 'Mercado',
          name: 'B',
          amountCents: 25000,
          voucherId: 'v',
        ),
        VoucherExpense(
          id: '3',
          month: const YearMonth(2026, 12),
          date: DateTime(2026, 12, 11),
          category: 'Mercado',
          name: 'C',
          amountCents: 5000,
          voucherId: 'outro',
        ),
      ];
      expect(voucherLeftCents(v, expenses, DateTime(2026, 12, 17)), 35000);
      expect(voucherLeftCents(v, expenses, DateTime(2026, 12, 4)), 50000);
    });

    test('a lista paga com vale escolhe o vale de Mercado', () {
      const all = Voucher(id: 'a', name: 'Flex', amountCents: 1);
      const food = Voucher(
        id: 'f',
        name: 'VA',
        amountCents: 1,
        uses: ['Mercado'],
      );
      const fuel = Voucher(
        id: 'g',
        name: 'Combustível',
        amountCents: 1,
        uses: ['Gasolina'],
      );
      expect(listVouchers([all, food, fuel]).map((v) => v.id), ['a', 'f']);
      expect(defaultListVoucher([all, food, fuel]), 'f');
      expect(defaultListVoucher([all, fuel]), 'a');
      expect(defaultListVoucher([fuel]), isNull);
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
    const vr = Voucher(id: 'vr', name: 'VR', amountCents: 30000);

    Future<void> openShopping(WidgetTester tester) async {
      await tester.tap(find.text('Compras'));
      await tester.pumpAndSettle();
    }

    testWidgets('sem nada marcado, a lista explica que só anota', (
      tester,
    ) async {
      final repo = await openPhone(tester);
      await repo.markets.upsert(market);
      await repo.shoppingItems.upsert(stored('a', 'Leite', 500));
      await openShopping(tester);
      expect(find.textContaining('A lista só anota'), findsOneWidget);
      expect(find.byKey(const ValueKey('paguei')), findsNothing);
    });

    testWidgets('Paguei lança os marcados no vale e eles ficam No vale', (
      tester,
    ) async {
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
      await openShopping(tester);

      final button = find.text('Paguei ${formatCents(2500)}');
      expect(button, findsOneWidget);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.text('Como vocês pagaram?'), findsOneWidget);
      expect(find.text('2 itens marcados na lista.'), findsOneWidget);
      // O VA serve para Mercado: já vem escolhido.
      expect(find.text('VA'), findsWidgets);
      await tester.tap(find.text('Lançar'));
      await tester.pumpAndSettle();

      final expenses = await repo.voucherExpenses.watchAll().first;
      expect(expenses, hasLength(1));
      final e = expenses.single;
      expect(e.amountCents, 2500);
      expect(e.voucherId, 'va');
      expect(e.category, 'Mercado');
      expect(e.name, 'Assaí');
      final items = {
        for (final i in await repo.shoppingItems.watchAll().first) i.id: i,
      };
      expect(items['a']!.launchedExpenseId, e.id);
      expect(items['b']!.launchedExpenseId, e.id);
      // O que não foi pego não vira gasto.
      expect(items['c']!.launched, isFalse);

      expect(find.text('No vale'), findsNWidgets(2));
      expect(find.byKey(const ValueKey('paguei')), findsNothing);
      expect(
        find.text('${formatCents(2500)} desta lista já foi lançado.'),
        findsOneWidget,
      );
    });

    testWidgets('Outro pagamento vai para Gastos Avulsos', (tester) async {
      final repo = await openPhone(tester);
      await repo.markets.upsert(market);
      await repo.vouchers.upsert(va);
      await repo.shoppingItems.upsert(
        stored('a', 'Chocolate', 900, checked: true),
      );
      await openShopping(tester);
      await tester.tap(find.text('Paguei ${formatCents(900)}'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('lista-pagamento-0')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Outro pagamento').last);
      await tester.pumpAndSettle();
      expect(
        find.text('Vai para Gastos Avulsos com o nome do mercado.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Lançar'));
      await tester.pumpAndSettle();

      expect(await repo.voucherExpenses.watchAll().first, isEmpty);
      final oneOffs = await repo.oneOffs.watchAll().first;
      expect(oneOffs.map((o) => (o.name, o.amountCents)), [('Assaí', 900)]);
      final item = (await repo.shoppingItems.watchAll().first).single;
      expect(item.launchedExpenseId, oneOffs.single.id);
      expect(find.text('Lançado'), findsOneWidget);
    });

    testWidgets('dividir: parte no VA, parte no VR, o resto avulso', (
      tester,
    ) async {
      final repo = await openPhone(tester);
      await repo.markets.upsert(market);
      await repo.vouchers.upsert(va);
      await repo.vouchers.upsert(vr);
      // O VA já gastou R$ 400 este mês: sobram R$ 100.
      await repo.voucherExpenses.upsert(
        VoucherExpense(
          id: 'antes',
          month: YearMonth.now(),
          date: DateTime.now(),
          category: 'Mercado',
          name: 'Antes',
          amountCents: 40000,
          voucherId: 'va',
        ),
      );
      await repo.shoppingItems.upsert(
        stored('a', 'Compra grande', 25000, checked: true),
      );
      await openShopping(tester);
      await tester.tap(find.text('Paguei ${formatCents(25000)}'));
      await tester.pumpAndSettle();

      // Dividir: o VA fica com o que sobra nele (R$ 100); o resto vai para
      // a parte nova (o VR, a próxima forma livre).
      await tester.tap(find.byKey(const ValueKey('lista-dividir')));
      await tester.pumpAndSettle();
      expect(field(formatCents(10000)), findsOneWidget);
      expect(find.text('VR'), findsWidgets);

      // Mais uma parte: o VR fica com R$ 80 e o resto vai para avulso.
      await tester.tap(find.byKey(const ValueKey('lista-dividir')));
      await tester.pumpAndSettle();
      final part = find.descendant(
        of: find.byKey(const ValueKey('lista-parte-1')),
        matching: find.byType(TextField),
      );
      // O campo de dinheiro formata por dígito; aqui basta o valor final.
      tester.widget<TextField>(part).controller!.text = formatCents(8000);
      await tester.pumpAndSettle();
      expect(find.text('Outro pagamento'), findsWidgets);
      await tester.tap(find.text('Lançar'));
      await tester.pumpAndSettle();

      final vouchers = {
        for (final e in await repo.voucherExpenses.watchAll().first)
          if (e.id != 'antes') e.voucherId: e.amountCents,
      };
      expect(vouchers, {'va': 10000, 'vr': 8000});
      final oneOffs = await repo.oneOffs.watchAll().first;
      expect(oneOffs.single.amountCents, 7000);
      expect(
        (await repo.shoppingItems.watchAll().first).single.launched,
        isTrue,
      );
    });

    testWidgets('item lançado não desmarca sem apagar o gasto', (tester) async {
      final repo = await openPhone(tester);
      await repo.markets.upsert(market);
      await repo.vouchers.upsert(va);
      await repo.shoppingItems.upsert(
        stored('a', 'Leite', 500, checked: true, launched: 'g'),
      );
      await openShopping(tester);
      await tester.tap(find.byTooltip('Já lançado'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Esse item já foi lançado'), findsOneWidget);
      expect((await repo.shoppingItems.watchAll().first).single.checked, true);
    });
  });

  testWidgets('a nota fiscal marca como lançados até os itens já marcados', (
    tester,
  ) async {
    final repo = SpendleRepository.memory();
    await repo.markets.upsert(const Market(id: 'm1', name: 'Assaí'));
    // O Leite foi marcado à mão no mercado; o Café ainda não.
    await repo.shoppingItems.upsert(stored('a', 'Leite', 500, checked: true));
    await repo.shoppingItems.upsert(stored('b', 'Café', 1800));
    await repo.shoppingItems.upsert(stored('c', 'Arroz', 2500));
    late WidgetRef ref;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [repositoryProvider.overrideWithValue(repo)],
        child: Consumer(
          builder: (_, r, _) {
            ref = r;
            r.watch(shoppingItemsProvider);
            r.watch(marketsProvider);
            return const SizedBox();
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.runAsync(
      () => applyReceiptToShopping(
        ref,
        Receipt(
          store: 'ASSAI ATACADISTA LTDA',
          date: DateTime.now(),
          totalCents: 2400,
          items: const [
            ReceiptItem(
              name: 'LEITE',
              quantity: 1,
              unitCents: 550,
              totalCents: 550,
            ),
            ReceiptItem(
              name: 'CAFE',
              quantity: 1,
              unitCents: 1850,
              totalCents: 1850,
            ),
          ],
        ),
        updatePrices: false,
        checkList: true,
        launchedExpenseId: 'nota',
      ),
    );
    final items = {
      for (final i in await repo.shoppingItems.watchAll().first) i.id: i,
    };
    expect(items['a']!.launchedExpenseId, 'nota');
    expect(items['a']!.priceCents, 550);
    expect(items['b']!.checked, isTrue);
    expect(items['b']!.launchedExpenseId, 'nota');
    expect(items['c']!.launched, isFalse);
    // Já lançados, não sobram para o Paguei.
    expect(listPaymentOf(items.values).pending, isEmpty);
  });
}
