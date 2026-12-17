import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendle/app.dart';
import 'package:spendle/core/financing.dart';
import 'package:spendle/core/year_month.dart';
import 'package:spendle/data/models/models.dart';
import 'package:spendle/data/repositories/spendle_repository.dart';
import 'package:spendle/features/expenses/expense_rows.dart';
import 'package:spendle/state/providers.dart';
import 'package:spendle/ui/widgets/spendle_widgets.dart';

/// Despesa, parcela de financiamento e excedente do vale no mesmo mês.
Future<void> openWithRows(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  final repo = SpendleRepository.memory();
  final m = YearMonth.now();
  await repo.expenses.upsert(
    Expense(id: 'a', name: 'Aluguel', amountCents: 180000, startMonth: m),
  );
  await repo.oneOffs.upsert(
    OneOffExpense(id: 'o', month: m, name: 'Farmácia', amountCents: 6420),
  );
  await repo.financings.upsert(
    Financing(
      id: 'f',
      name: 'Apartamento',
      principalCents: 32000000,
      ratePercent: 1,
      ratePeriod: RatePeriod.month,
      firstMonth: m.addMonths(-13),
      termMonths: 360,
    ),
  );
  await repo.vouchers.upsert(
    const Voucher(id: 'vr', name: 'VR', amountCents: 60000),
  );
  await repo.voucherExpenses.upsert(
    VoucherExpense(
      id: 'g',
      month: m,
      date: DateTime.now(),
      category: 'Mercado',
      name: 'Feira',
      amountCents: 72350,
      voucherId: 'vr',
    ),
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [repositoryProvider.overrideWithValue(repo)],
      child: const SpendleApp(),
    ),
  );
  await tester.pumpAndSettle();
}

double centerX(WidgetTester tester, Finder row, Finder what) =>
    tester.getCenter(find.descendant(of: row, matching: what).first).dx;

double right(WidgetTester tester, Finder row) => tester
    .getRect(find.descendant(of: row, matching: find.byType(RowCard)))
    .right;

/// Retângulo do valor de uma linha.
Rect amount(WidgetTester tester, Finder row) => tester.getRect(
  find.descendant(of: row, matching: find.textContaining(r'R$')).first,
);

void expectSameAmountColumn(WidgetTester tester, Finder a, Finder b) {
  expect(amount(tester, b).left, closeTo(amount(tester, a).left, 0.5));
  expect(amount(tester, b).width, closeTo(amount(tester, a).width, 0.5));
  expect(right(tester, b), right(tester, a));
}

/// Parcela nas despesas mensais, nas colunas da despesa comum.
void expectFinancingAligned(WidgetTester tester) {
  final expense = find.byType(ExpenseRow);
  final financing = find.byType(FinancingRow);
  expect(expense, findsOneWidget);
  expect(financing, findsOneWidget);
  expect(find.byType(VoucherOverflowRow), findsNothing);
  expect(
    centerX(tester, financing, find.byType(RoundCheck)),
    centerX(tester, expense, find.byType(RoundCheck)),
  );
  expectSameAmountColumn(tester, expense, financing);
}

/// Excedente do vale nos avulsos, nas colunas do gasto avulso: o círculo no
/// lugar do círculo e o botão do cartão no lugar da lixeira.
Future<void> expectOverflowAligned(
  WidgetTester tester, {
  required bool mobile,
}) async {
  await tester.tap(find.text('Gastos Avulsos'));
  await tester.pumpAndSettle();
  final oneOff = find.byType(OneOffRow);
  final overflow = find.byType(VoucherOverflowRow);
  expect(oneOff, findsOneWidget);
  expect(overflow, findsOneWidget);
  expectSameAmountColumn(tester, oneOff, overflow);
  expect(
    centerX(tester, overflow, find.byType(RoundCheck)),
    centerX(tester, oneOff, find.byType(RoundCheck)),
  );
  if (mobile) return;
  expect(
    centerX(tester, overflow, find.byTooltip('Gastos com vales')),
    centerX(tester, oneOff, find.byTooltip('Excluir')),
  );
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
      'tutorial.tips_seen': [
        'swipeTabs',
        'monthSwipe',
        'longPress',
        'expenses',
        'cards',
        'installments',
        'financing',
        'vouchers',
        'shoppingList',
        'receipts',
        'oneOffs',
        'calendar',
        'goals',
        'insights',
        'benefits',
        'companies',
        'households',
      ],
    }),
  );

  testWidgets('no computador as bolhas ficam nas colunas das outras linhas', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    await openWithRows(tester, const Size(560, 900));
    expectFinancingAligned(tester);
    await expectOverflowAligned(tester, mobile: false);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets(
    'no app do celular as bolhas ficam nas colunas das outras linhas',
    (tester) async {
      await openWithRows(tester, const Size(390, 900));
      expectFinancingAligned(tester);
      await expectOverflowAligned(tester, mobile: true);
    },
  );
}
