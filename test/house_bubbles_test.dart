import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendle/core/money.dart';
import 'package:spendle/core/year_month.dart';
import 'package:spendle/data/models/models.dart';
import 'package:spendle/data/repositories/spendle_repository.dart';
import 'package:spendle/features/expenses/expense_rows.dart';
import 'package:spendle/features/shopping/market_bar.dart';
import 'package:spendle/state/providers.dart';
import 'package:spendle/ui/theme/spendle_theme.dart';
import 'package:spendle/ui/widgets/spendle_widgets.dart';

import 'mobile_shell_test.dart' show field;
import 'usability_test.dart' show openPhone;

final now = YearMonth.now();

const semDivisao = Household(
  id: 'h1',
  name: 'Apê',
  inviteCode: 'ABC123',
  splitMode: SplitMode.none,
);

const membros = [
  HouseholdMember(
    id: 'm1',
    householdId: 'h1',
    userId: 'local',
    displayName: 'Richard',
  ),
  HouseholdMember(
    id: 'm2',
    householdId: 'h1',
    userId: 'mae',
    displayName: 'Mãe',
  ),
];

SpendleData dados({SplitMode mode = SplitMode.none}) => SpendleData(
  userId: 'local',
  settings: const UserSettings(id: 'local', salaryCents: 500000),
  expenses: [
    Expense(id: 'p', name: 'Academia', amountCents: 10000, startMonth: now),
    Expense(
      id: 'a',
      name: 'Aluguel do apê',
      amountCents: 200000,
      startMonth: now,
      householdId: 'h1',
      createdBy: 'local',
    ),
    Expense(
      id: 'l',
      name: 'Luz',
      amountCents: 17000,
      startMonth: now,
      householdId: 'h1',
      createdBy: 'mae',
    ),
  ],
  oneOffs: const [],
  vouchers: const [],
  voucherExpenses: const [],
  extras: const [],
  cards: const [],
  households: [
    Household(id: 'h1', name: 'Apê', inviteCode: 'ABC123', splitMode: mode),
  ],
  members: membros,
  products: const [],
);

Future<SpendleRepository> openWithHouse(WidgetTester tester) async {
  final repo = await openPhone(tester);
  await repo.households.upsert(semDivisao);
  for (final m in membros) {
    await repo.members.upsert(m);
  }
  await tester.pumpAndSettle();
  return repo;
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

  group('regras das bolhas da casa', () {
    test('casa sem divisão: na lista pessoal só o que a pessoa lançou', () {
      final s = dados().personalSummary(now);
      expect(s.expenses.map((e) => e.name), ['Academia']);
      expect(s.houseExpenses.map((e) => e.name), ['Aluguel do apê']);
      // A bolha só mostra: o que a pessoa paga na casa já está na parte dela.
      expect(s.expensesTotal, 10000);
      expect(s.householdShare, 200000);
      expect(s.balance, 500000 - 10000 - 200000);
    });

    test('casa com divisão: todas as contas da casa aparecem', () {
      final d = dados(mode: SplitMode.equal);
      final s = d.personalSummary(now);
      expect(s.houseExpenses.map((e) => e.name), ['Aluguel do apê', 'Luz']);
      expect(s.householdShare, (200000 + 17000) ~/ 2);
      expect(d.houseBadge('h1', 'local'), 'Apê');
      expect(d.houseBadge('h1', 'mae'), 'Apê · Mãe');
    });

    test(
      'item sem mercado de uma casa vai para o primeiro mercado da casa',
      () {
        const pessoal = Market(id: 'p1', name: 'Atacadão');
        const daCasa = Market(id: 'c1', name: 'Feira', householdId: 'h1');
        final item = ShoppingItem(
          id: 'i',
          month: now,
          name: 'Leite',
          householdId: 'h1',
        );
        expect(effectiveMarketId(item, [pessoal, daCasa]), 'c1');
      },
    );
  });

  group('tela inicial', () {
    testWidgets('a conta da casa aparece numa bolha azul na lista pessoal', (
      tester,
    ) async {
      final repo = await openWithHouse(tester);
      await repo.expenses.upsert(
        Expense(
          id: 'a',
          name: 'Aluguel do apê',
          amountCents: 200000,
          startMonth: now,
          householdId: 'h1',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Internet'), findsOneWidget);
      final row = find.ancestor(
        of: find.text('Aluguel do apê'),
        matching: find.byType(ExpenseRow),
      );
      expect(row, findsOneWidget);
      expect(
        find.descendant(
          of: row,
          matching: find.widgetWithText(RowBadge, 'Apê'),
        ),
        findsOneWidget,
      );
      final card = tester.widget<RowCard>(
        find.descendant(of: row, matching: find.byType(RowCard)),
      );
      expect(card.tint, householdTint(SpendleColors.all.first));
    });

    testWidgets('no gasto novo dá para escolher a casa em "Onde fica"', (
      tester,
    ) async {
      final repo = await openWithHouse(tester);
      await tester.tap(find.byTooltip('Adicionar despesa'));
      await tester.pumpAndSettle();
      await tester.enterText(field('Ex.: Internet'), 'Condomínio');
      await tester.enterText(field(formatCents(0)), '${formatCents(0)}45000');
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('onde-fica')));
      await tester.tap(find.byKey(const ValueKey('onde-fica')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apê').last);
      await tester.pumpAndSettle();
      expect(
        find.text('Quem divide a casa também vê este gasto.'),
        findsOneWidget,
      );
      await tester.ensureVisible(find.text('Adicionar').last);
      await tester.tap(find.text('Adicionar').last);
      await tester.pumpAndSettle();
      final all = await repo.expenses.watchAll().first;
      final cond = all.singleWhere((e) => e.name == 'Condomínio');
      expect(cond.householdId, 'h1');
      expect(cond.cardId, isNull);
      expect(find.widgetWithText(RowBadge, 'Apê'), findsOneWidget);
    });
  });

  group('lista de compras', () {
    testWidgets('o mercado da casa fica na barra do pessoal e o item vai '
        'para a casa', (tester) async {
      final repo = await openWithHouse(tester);
      await repo.markets.upsert(const Market(id: 'p1', name: 'Atacadão'));
      await repo.markets.upsert(
        const Market(id: 'c1', name: 'Feira', householdId: 'h1'),
      );
      await repo.shoppingItems.upsert(
        ShoppingItem(
          id: 'i1',
          month: now,
          name: 'Banana',
          householdId: 'h1',
          marketId: 'c1',
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Compras'));
      await tester.pumpAndSettle();
      expect(find.text('Atacadão'), findsOneWidget);
      expect(find.text('Banana'), findsNothing);

      // A lista de mercados mostra o da casa, com a casinha.
      await tester.tap(find.byType(MarketCard));
      await tester.pumpAndSettle();
      expect(find.text('Feira'), findsOneWidget);
      expect(find.byTooltip('Lista da casa'), findsOneWidget);
      await tester.tap(find.text('Feira'));
      await tester.pumpAndSettle();
      expect(find.text('Banana'), findsOneWidget);
      await tester.tap(find.byTooltip('Adicionar item'));
      await tester.pumpAndSettle();
      await tester.enterText(field('Ex.: Arroz'), 'Café');
      await tester.tap(find.text('Adicionar'));
      await tester.pumpAndSettle();
      final cafe = (await repo.shoppingItems.watchAll().first).singleWhere(
        (i) => i.name == 'Café',
      );
      expect(cafe.householdId, 'h1');
      expect(cafe.marketId, 'c1');
    });
  });
}
