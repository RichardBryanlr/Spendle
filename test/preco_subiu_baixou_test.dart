// Escanear de novo um produto mostra se o preço subiu ou baixou, e tirar um
// item da lista não apaga o que ele ensinou (nome, preço, mês).
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendle/core/money.dart';
import 'package:spendle/core/year_month.dart';
import 'package:spendle/data/models/models.dart';
import 'package:spendle/data/repositories/spendle_repository.dart';
import 'package:spendle/features/shopping/price_insights.dart';
import 'package:spendle/features/shopping/shopping_history.dart';
import 'package:spendle/features/shopping/shopping_list_screen.dart';

import 'lista_da_vez_test.dart' show stored;
import 'usability_test.dart' show openPhone;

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

  group('comparação do preço', () {
    test('a ida já paga no mesmo mês conta como última compra', () {
      final antes = stored(
        'a',
        'Sabão em pó',
        2790,
        checked: true,
        launched: 'g',
        inList: false,
      );
      final agora = stored('b', 'Sabão em pó', 1998);
      final change = changeSinceLastTime([antes, agora], agora)!;
      expect(change.up, isFalse);
      expect(change.diffCents, -792);
    });

    test('item só tirado da lista, sem compra, não é última compra', () {
      final tirado = stored('a', 'Sabão em pó', 2790, inList: false);
      final agora = stored('b', 'Sabão em pó', 1998);
      expect(changeSinceLastTime([tirado, agora], agora), isNull);
    });

    test('sem outra linha, compara com o preço guardado no produto', () {
      final product = Product(
        id: 'p',
        name: 'Sabão em pó',
        lastPriceCents: 1998,
        prevPriceCents: 2790,
      );
      // O preço novo já foi guardado: compara com o de antes dele.
      final same = productPriceChange(product, 1998)!;
      expect(same.beforeCents, 2790);
      expect(same.up, isFalse);
      // Preço novo ainda não guardado: compara com o último.
      final up = productPriceChange(product, 2190)!;
      expect(up.beforeCents, 1998);
      expect(up.up, isTrue);
      expect(productPriceChange(null, 1998), isNull);
      expect(productPriceChange(product, 0), isNull);
    });

    test('o aviso diz o preço, quanto mudou e o porcentual', () {
      final down = priceChangeFrom(2790, 1998);
      expect(
        priceComparedText('Sabão', down, 1998),
        'Sabão: ${formatCents(1998)}, baixou ${formatCents(792)} '
        '(28,4%) desde a última compra',
      );
      final up = priceChangeFrom(1998, 2190);
      expect(
        priceComparedText('Sabão', up, 2190),
        contains('subiu ${formatCents(192)}'),
      );
      expect(
        priceComparedText('Sabão', priceChangeFrom(1998, 1998), 1998),
        'Sabão: ${formatCents(1998)}, o mesmo preço da última compra',
      );
      expect(
        priceComparedText('Sabão', null, 1998),
        'Sabão por ${formatCents(1998)}',
      );
    });
  });

  group('excluir da lista', () {
    test('guarda nome, preço e mês fora da lista', () async {
      final repo = SpendleRepository.memory();
      final item = stored('a', 'Sabão em pó', 1998, checked: true);
      await repo.shoppingItems.upsert(item);
      await removeFromList(repo, item);
      final kept = (await repo.shoppingItems.watchAll().first).single;
      expect(kept.inList, isFalse);
      // Não foi pago: perde o check e não conta como compra.
      expect(kept.checked, isFalse);
      expect(kept.name, 'Sabão em pó');
      expect(kept.priceCents, 1998);
      expect(kept.month, item.month);
    });

    test('o já lançado continua como compra do gasto dele', () async {
      final repo = SpendleRepository.memory();
      final item = stored('a', 'Leite', 500, checked: true, launched: 'g');
      await repo.shoppingItems.upsert(item);
      await removeFromList(repo, item);
      final kept = (await repo.shoppingItems.watchAll().first).single;
      expect(kept.inList, isFalse);
      expect(kept.checked, isTrue);
      expect(kept.launchedExpenseId, 'g');
    });

    test('sem a coluna da migração 0033, apaga como antes', () async {
      final repo = SpendleRepository.memory();
      final item = ShoppingItem(
        id: 'a',
        month: YearMonth.now(),
        name: 'Leite',
        priceCents: 500,
      );
      await repo.shoppingItems.upsert(item);
      await removeFromList(repo, item);
      expect(await repo.shoppingItems.watchAll().first, isEmpty);
    });

    testWidgets('o botão Excluir tira da lista e deixa no histórico', (
      tester,
    ) async {
      final repo = await openPhone(tester);
      await repo.markets.upsert(const Market(id: 'm1', name: 'Assaí'));
      await repo.shoppingItems.upsert(stored('a', 'Sabão em pó', 1998));
      await tester.tap(find.text('Compras'));
      await tester.pumpAndSettle();
      expect(find.text('Sabão em pó'), findsOneWidget);

      await tester.tap(find.byTooltip('Excluir').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Excluir').last);
      await tester.pumpAndSettle();

      expect(find.text('Sabão em pó'), findsNothing);
      final all = await repo.shoppingItems.watchAll().first;
      expect(all.single.inList, isFalse);
      expect(all.single.priceCents, 1998);
      final history = shoppingHistory(all, householdId: null, companyId: null);
      expect(history.single.name, 'Sabão em pó');
    });
  });
}
