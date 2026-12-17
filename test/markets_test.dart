import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendle/core/market_colors.dart';
import 'package:spendle/core/money.dart';
import 'package:spendle/core/year_month.dart';
import 'package:spendle/data/models/models.dart';
import 'package:spendle/features/cards/card_editor.dart' show ColorDot;
import 'package:spendle/features/receipts/receipt_import.dart';
import 'package:spendle/features/shopping/market_bar.dart';
import 'package:spendle/features/shopping/product_memory.dart';
import 'package:spendle/state/providers.dart';
import 'package:spendle/ui/widgets/spendle_widgets.dart'
    show ItemRow, doneOpacity;

import 'companies_test.dart' show pickProfile;
import 'mobile_shell_test.dart' show field;
import 'usability_test.dart' show openPhone;

void main() {
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await initializeDateFormatting('pt_BR');
  });
  // Sem a apresentação do começo por cima da tela.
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

  final now = YearMonth.now();
  const atacadao = Market(id: 'm1', name: 'Atacadão', position: 0);
  const carrefour = Market(id: 'm2', name: 'Carrefour', position: 1);

  group('regras dos mercados', () {
    test('redes conhecidas já vêm com as cores delas', () {
      expect(knownColorsFor('Assaí Atacadista')?.color, 0xFF15428E);
      expect(knownColorsFor('ASSAI')?.accent, 0xFFF6A800);
      expect(knownColorsFor('Atacadão')?.color, 0xFF009846);
      expect(knownColorsFor('Carrefour Bairro')?.accent, 0xFFE30613);
      expect(knownColorsFor("Sam's Club")?.color, 0xFF0067A0);
      expect(knownColorsFor('Sams Club')?.color, 0xFF0067A0);
      // Só a palavra inteira: "Samsung" não é o Sams.
      expect(knownColorsFor('Samsung'), isNull);
      expect(knownColorsFor('Mercadinho da esquina'), isNull);
      // Os outros ganham uma combinação pronta pela posição.
      expect(
        suggestedMarketColors('Cestto', 1).color,
        classicMarketColors[1].color,
      );
    });

    test('as cores escolhidas valem mais que as da rede e vão em hex', () {
      const m = Market(
        id: 'x',
        name: 'Assaí',
        color: 0xFF112233,
        accentColor: 0xFFAABBCC,
      );
      expect(marketColorsOf(m).color, 0xFF112233);
      expect(m.toMap()['color'], '112233');
      expect(m.toMap()['accent_color'], 'AABBCC');
      final back = Market.fromMap({...m.toMap(), 'id': 'x'});
      expect(back.color, 0xFF112233);
      expect(back.accentColor, 0xFFAABBCC);
      // Sem cor escolhida, nada vai para o banco e valem as da rede.
      const plain = Market(id: 'y', name: 'Assaí');
      expect(plain.toMap().containsKey('color'), isFalse);
      expect(marketColorsOf(plain).color, 0xFF15428E);
    });
    test('cada espaço tem os seus mercados, na ordem da barra', () {
      const casa = Market(id: 'm3', name: 'Feira', householdId: 'h1');
      final list = marketsOfSpace([carrefour, casa, atacadao], null);
      expect(list.map((m) => m.id), ['m1', 'm2']);
      expect(marketsOfSpace([carrefour, casa], 'h1').single.id, 'm3');
    });

    test('empresas têm mercados próprios, separados do pessoal', () {
      const padaria = Market(id: 'm4', name: 'Makro', companyId: 'pj');
      const casa = Market(id: 'm3', name: 'Feira', householdId: 'h1');
      final all = [carrefour, casa, atacadao, padaria];
      expect(marketsOfSpace(all, null).map((m) => m.id), ['m1', 'm2']);
      expect(marketsOfSpace(all, null, companyId: 'pj').single.id, 'm4');
      expect(marketsOfSpace(all, 'h1', companyId: 'pj').single.id, 'm3');
      expect(marketSpaceKey(null, null), '');
      expect(marketSpaceKey(null, 'pj'), 'pj');
      expect(marketSpaceKey('h1', null), 'h1');
      // company_id só vai para o banco quando o mercado é de uma empresa.
      expect(atacadao.toMap().containsKey('company_id'), isFalse);
      expect(Market.fromMap(padaria.toMap()).companyId, 'pj');
    });

    test('item sem mercado aparece no primeiro mercado do espaço', () {
      final loose = ShoppingItem(id: 'i', month: now, name: 'Leite');
      expect(effectiveMarketId(loose, [atacadao, carrefour]), 'm1');
      expect(effectiveMarketId(loose, const []), isNull);
      final orphan = ShoppingItem(
        id: 'j',
        month: now,
        name: 'Pão',
        marketId: 'apagado',
      );
      expect(effectiveMarketId(orphan, [atacadao, carrefour]), 'm1');
      final inCarrefour = ShoppingItem(
        id: 'k',
        month: now,
        name: 'Café',
        marketId: 'm2',
      );
      expect(effectiveMarketId(inCarrefour, [atacadao, carrefour]), 'm2');
    });

    test('market_id só vai para o banco quando há mercado', () {
      final loose = ShoppingItem(id: 'i', month: now, name: 'Leite');
      expect(loose.toMap().containsKey('market_id'), isFalse);
      final item = loose.copyWith(marketId: 'm1');
      expect(item.toMap()['market_id'], 'm1');
      expect(ShoppingItem.fromMap(item.toMap()).marketId, 'm1');
      expect(Market.fromMap(carrefour.toMap()).name, 'Carrefour');
    });

    test('preço sugerido: o último pago neste mercado, senão o geral', () {
      final items = [
        ShoppingItem(
          id: 'a',
          month: now.previous.previous,
          name: 'Arroz 5kg',
          priceCents: 1900,
          marketId: 'm2',
        ),
        ShoppingItem(
          id: 'b',
          month: now.previous,
          name: 'arroz 5KG',
          priceCents: 2490,
          marketId: 'm2',
        ),
        ShoppingItem(
          id: 'c',
          month: now.previous,
          name: 'Arroz 5kg',
          priceCents: 2090,
          marketId: 'm1',
        ),
      ];
      const products = [
        Product(id: 'p', name: 'Arroz 5kg', lastPriceCents: 2200),
        Product(id: 'q', name: 'Feijão', lastPriceCents: 800),
      ];
      int price(String? market, String name) =>
          suggestedPrice(items, products, marketId: market, name: name);
      expect(price('m2', 'Arroz 5kg'), 2490);
      expect(price('m1', 'Arroz 5kg'), 2090);
      expect(price(null, 'Arroz 5kg'), 2200);
      expect(price('m1', 'Feijão'), 800);
      expect(price('m1', 'Sabão'), 0);
    });

    test('nota fiscal acha o mercado pelo nome da loja', () {
      expect(
        marketForStore([atacadao, carrefour], 'ATACADAO S.A. LOJA 12')?.id,
        'm1',
      );
      expect(marketForStore([atacadao, carrefour], 'PADARIA BOM PAO'), isNull);
    });
  });

  Future<void> openShopping(WidgetTester tester) async {
    await tester.tap(find.text('Compras'));
    await tester.pumpAndSettle();
  }

  /// Abre a lista de mercados tocando no cartão do mercado aberto.
  Future<void> openMarkets(WidgetTester tester) async {
    await tester.tap(find.byType(MarketCard));
    await tester.pumpAndSettle();
  }

  /// Troca de mercado pela lista que o cartão abre.
  Future<void> pickMarket(WidgetTester tester, String name) async {
    await openMarkets(tester);
    // O cartão mostra só o mercado aberto; o nome está na lista.
    await tester.tap(find.text(name).last);
    await tester.pumpAndSettle();
  }

  Future<void> newMarket(WidgetTester tester, String name) async {
    if (find.byType(MarketCard).evaluate().isEmpty) {
      await tester.tap(find.byTooltip('Novo mercado'));
    } else {
      await openMarkets(tester);
      await tester.tap(find.text('Novo mercado'));
    }
    await tester.pumpAndSettle();
    await tester.enterText(field('Ex.: Atacadão'), name);
    await tester.pump();
    await tester.tap(find.text('Adicionar'));
    await tester.pumpAndSettle();
  }

  testWidgets('o primeiro mercado fica com a lista que já existia', (
    tester,
  ) async {
    final repo = await openPhone(tester);
    await repo.shoppingItems.upsert(
      ShoppingItem(id: 'old', month: now, name: 'Leite'),
    );
    await openShopping(tester);
    expect(find.text('Cadastrar mercado'), findsOneWidget);
    expect(find.text('Leite'), findsOneWidget);

    await newMarket(tester, 'Atacadão');
    final markets = await repo.markets.watchAll().first;
    expect(markets.single.name, 'Atacadão');
    final items = await repo.shoppingItems.watchAll().first;
    expect(items.single.marketId, markets.single.id);
    expect(find.text('Leite'), findsOneWidget);
    expect(find.text('Cadastrar mercado'), findsNothing);
  });

  testWidgets('item marcado fica apagado, mas o círculo continua normal', (
    tester,
  ) async {
    final repo = await openPhone(tester);
    await repo.markets.upsert(atacadao);
    await repo.shoppingItems.upsert(
      ShoppingItem(id: 'a1', month: now, name: 'Leite', marketId: 'm1'),
    );
    await repo.shoppingItems.upsert(
      ShoppingItem(
        id: 'a2',
        month: now,
        name: 'Arroz',
        marketId: 'm1',
        checked: true,
      ),
    );
    await openShopping(tester);
    double opacityAbove(Finder f) => tester
        .widgetList<Opacity>(
          find.ancestor(of: f, matching: find.byType(Opacity)),
        )
        .fold(1.0, (o, w) => o * w.opacity);

    expect(opacityAbove(find.text('Arroz')), doneOpacity);
    expect(opacityAbove(find.text('Leite')), 1.0);
    // O círculo do item marcado não é apagado: dá para desmarcar.
    for (final e in find.byTooltip('Já peguei').evaluate()) {
      expect(opacityAbove(find.byWidget(e.widget)), 1.0);
    }

    // Marcar o Leite apaga ele também.
    await tester.tap(
      find.descendant(
        of: find.ancestor(
          of: find.text('Leite'),
          matching: find.byType(ItemRow),
        ),
        matching: find.byTooltip('Já peguei'),
      ),
    );
    await tester.pumpAndSettle();
    expect(opacityAbove(find.text('Leite')), doneOpacity);
  });

  testWidgets('cada mercado tem a sua lista e o + anota no mercado aberto', (
    tester,
  ) async {
    final repo = await openPhone(tester);
    await repo.markets.upsert(atacadao);
    await repo.shoppingItems.upsert(
      ShoppingItem(
        id: 'a1',
        month: now,
        name: 'Leite',
        priceCents: 499,
        marketId: 'm1',
      ),
    );
    // Arroz já comprado no Carrefour no mês passado.
    await repo.shoppingItems.upsert(
      ShoppingItem(
        id: 'old',
        month: now.previous,
        name: 'Arroz',
        priceCents: 2590,
        marketId: 'm2',
      ),
    );
    await repo.markets.upsert(carrefour);
    await openShopping(tester);
    expect(find.text('Leite'), findsOneWidget);

    await pickMarket(tester, 'Carrefour');
    expect(find.text('Leite'), findsNothing);
    expect(find.text('Nada anotado para Carrefour'), findsOneWidget);

    await tester.tap(find.byTooltip('Adicionar item'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Ex.: Arroz'), 'Arroz');
    await tester.pumpAndSettle();
    // Preço lembrado deste mercado.
    expect(field(formatCents(2590)), findsOneWidget);
    await tester.enterText(field('1'), '3');
    await tester.tap(find.text('Adicionar'));
    await tester.pumpAndSettle();

    final added = (await repo.shoppingItems.watchAll().first).firstWhere(
      (i) => i.month == now && i.name == 'Arroz',
    );
    expect(added.marketId, 'm2');
    expect(added.quantity, 3);
    expect(added.priceCents, 2590);
    expect(find.text('Arroz'), findsOneWidget);

    await pickMarket(tester, 'Atacadão');
    expect(find.text('Arroz'), findsNothing);
    expect(find.text('Leite'), findsOneWidget);
  });

  testWidgets('renomear e excluir pelo menu do mercado aberto', (tester) async {
    final repo = await openPhone(tester);
    await repo.markets.upsert(atacadao);
    await repo.markets.upsert(carrefour);
    await repo.shoppingItems.upsert(
      ShoppingItem(id: 'a1', month: now, name: 'Leite', marketId: 'm1'),
    );
    await repo.shoppingItems.upsert(
      ShoppingItem(id: 'c1', month: now, name: 'Café', marketId: 'm2'),
    );
    await openShopping(tester);

    // Tocar no cartão do mercado aberto mostra a lista e as ações.
    await openMarkets(tester);
    await tester.tap(find.text('Editar mercado'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Atacadão'), 'Assaí');
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();
    expect(find.text('Assaí'), findsOneWidget);

    await tester.longPress(find.text('Assaí'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Excluir mercado'));
    await tester.pumpAndSettle();
    expect(
      find.text('Excluir o mercado "Assaí" e a lista dele em todos os meses?'),
      findsOneWidget,
    );
    await tester.tap(find.text('Excluir'));
    await tester.pumpAndSettle();

    expect((await repo.markets.watchAll().first).single.id, 'm2');
    expect((await repo.shoppingItems.watchAll().first).single.id, 'c1');
    // Sobrou o Carrefour, que abre sozinho.
    expect(find.text('Café'), findsOneWidget);
  });

  testWidgets('mercado novo com nome de rede já nasce nas cores dela', (
    tester,
  ) async {
    final repo = await openPhone(tester);
    await openShopping(tester);
    await newMarket(tester, 'Assaí');
    final assai = (await repo.markets.watchAll().first).single;
    expect(assai.color, 0xFF15428E);
    expect(assai.accentColor, 0xFFF6A800);
  });

  testWidgets('editar troca as cores do mercado', (tester) async {
    final repo = await openPhone(tester);
    await repo.markets.upsert(atacadao);
    await openShopping(tester);
    await openMarkets(tester);
    await tester.tap(find.text('Editar mercado'));
    await tester.pumpAndSettle();
    // A primeira bolinha de cada grupo: principal e destaque.
    final dots = find.byType(ColorDot);
    await tester.tap(dots.at(0));
    await tester.pump();
    await tester.tap(dots.at(marketColorChoices.length));
    await tester.pump();
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();
    final saved = (await repo.markets.watchAll().first).single;
    expect(saved.name, 'Atacadão');
    expect(saved.color, marketColorChoices.first);
    expect(saved.accentColor, marketAccentChoices.first);
  });

  testWidgets('deslizar o cartão troca de mercado', (tester) async {
    final repo = await openPhone(tester);
    await repo.markets.upsert(atacadao);
    await repo.markets.upsert(carrefour);
    await repo.shoppingItems.upsert(
      ShoppingItem(id: 'a1', month: now, name: 'Leite', marketId: 'm1'),
    );
    await repo.shoppingItems.upsert(
      ShoppingItem(id: 'c1', month: now, name: 'Café', marketId: 'm2'),
    );
    await openShopping(tester);
    expect(find.text('Leite'), findsOneWidget);

    await tester.fling(find.byType(MarketCard), const Offset(-200, 0), 800);
    await tester.pumpAndSettle();
    expect(find.text('Café'), findsOneWidget);
    expect(find.text('Leite'), findsNothing);

    await tester.fling(find.byType(MarketCard), const Offset(200, 0), 800);
    await tester.pumpAndSettle();
    expect(find.text('Leite'), findsOneWidget);
  });

  testWidgets('o mercado escolhido fica guardado no aparelho', (tester) async {
    final repo = await openPhone(tester);
    await repo.markets.upsert(atacadao);
    await repo.markets.upsert(carrefour);
    await openShopping(tester);
    await pickMarket(tester, 'Carrefour');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('shopping.market.'), 'm2');
  });

  testWidgets('sem a tabela de mercados a lista funciona como antes', (
    tester,
  ) async {
    final repo = await openPhone(tester);
    await repo.shoppingItems.upsert(
      ShoppingItem(id: 'x', month: now, name: 'Pão'),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp).first),
    );
    container.read(marketsUnavailableProvider.notifier).set(true);
    await openShopping(tester);
    expect(find.text('Pão'), findsOneWidget);
    expect(find.byTooltip('Novo mercado'), findsNothing);
  });

  testWidgets('cada empresa tem os seus mercados e a sua lista', (
    tester,
  ) async {
    final repo = await openPhone(tester);
    await repo.companies.upsert(const Company(id: 'pj', name: 'Loja'));
    await repo.markets.upsert(atacadao);
    await repo.shoppingItems.upsert(
      ShoppingItem(id: 'p1', month: now, name: 'Leite', marketId: 'm1'),
    );
    await repo.shoppingItems.upsert(
      ShoppingItem(id: 'e1', month: now, name: 'Farinha', companyId: 'pj'),
    );
    await tester.pumpAndSettle();
    await pickProfile(tester, 'Loja');
    await openShopping(tester);

    // A empresa não vê o mercado nem a lista do pessoal.
    expect(find.text('Atacadão'), findsNothing);
    expect(find.text('Leite'), findsNothing);
    expect(find.text('Cadastrar mercado'), findsOneWidget);
    expect(find.text('Farinha'), findsOneWidget);

    await newMarket(tester, 'Makro');
    final makro = (await repo.markets.watchAll().first).firstWhere(
      (m) => m.name == 'Makro',
    );
    expect(makro.companyId, 'pj');
    expect(makro.householdId, isNull);
    final items = await repo.shoppingItems.watchAll().first;
    expect(items.firstWhere((i) => i.id == 'e1').marketId, makro.id);
    expect(items.firstWhere((i) => i.id == 'p1').marketId, 'm1');
    expect(find.text('Farinha'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('shopping.market.pj'), makro.id);
  });
}
