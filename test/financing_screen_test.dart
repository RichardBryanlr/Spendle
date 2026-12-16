import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spendle/app.dart';
import 'package:spendle/core/financing.dart';
import 'package:spendle/core/money.dart';
import 'package:spendle/core/year_month.dart';
import 'package:spendle/data/repositories/spendle_repository.dart';
import 'package:spendle/features/expenses/expense_rows.dart';
import 'package:spendle/ui/theme/spendle_theme.dart';
import 'package:spendle/ui/widgets/spendle_widgets.dart';
import 'package:spendle/state/providers.dart';

Future<SpendleRepository> open(WidgetTester tester) async {
  tester.view.physicalSize = const Size(390, 844) * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  final repo = SpendleRepository.memory();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [repositoryProvider.overrideWithValue(repo)],
      child: const SpendleApp(),
    ),
  );
  await tester.pumpAndSettle();
  return repo;
}

Future<void> openFinancings(WidgetTester tester) async {
  // No app do celular os ajustes ficam na barra de baixo.
  await tester.tap(find.text('Planejar'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Financiamentos'));
  await tester.pumpAndSettle();
}

Finder field(String hintOrText) => find.byWidgetPredicate(
  (w) =>
      w is TextField &&
      (w.decoration?.hintText == hintOrText ||
          w.controller?.text == hintOrText),
);

void main() {
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await initializeDateFormatting('pt_BR');
  });

  testWidgets('cadastrar, amortizar e ver a parcela na fatura', (tester) async {
    final repo = await open(tester);
    final now = YearMonth.now();
    await openFinancings(tester);
    expect(find.textContaining('Nenhum financiamento'), findsOneWidget);

    await tester.tap(find.byTooltip('Novo financiamento'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Apartamento'), 'Carro');
    // O campo de dinheiro recebe os dígitos pela direita.
    await tester.enterText(field(formatCents(0)), '${formatCents(0)}6000000');
    await tester.enterText(field('9,5'), '1');
    await tester.tap(find.text('ao ano'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ao mês').last);
    await tester.pumpAndSettle();
    await tester.enterText(field('360'), '12');
    await tester.pumpAndSettle();
    expect(find.textContaining('1ª parcela: ${formatCents(533093)}'), findsOne);
    await tester.ensureVisible(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    final saved = (await repo.financings.watchAll().first).single;
    expect(saved.name, 'Carro');
    expect(saved.principalCents, 6000000);
    expect(saved.ratePeriod, RatePeriod.month);
    expect(saved.firstMonth, now);
    expect(find.text(formatCents(533093)), findsWidgets);

    await tester.tap(find.text('Amortizar'));
    await tester.pumpAndSettle();
    await tester.enterText(
      field(formatCents(0)).last,
      '${formatCents(0)}1000000',
    );
    await tester.tap(find.text('A parcela'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Juros economizados'), findsOneWidget);
    await tester.tap(find.widgetWithText(InkWell, 'Amortizar').last);
    await tester.pumpAndSettle();

    final amortized = (await repo.financings.watchAll().first).single;
    expect(amortized.extraPayments.single.amountCents, 1000000);
    expect(amortized.extraPayments.single.mode, ExtraPaymentMode.installment);
    expect(amortized.interestSaved, greaterThan(0));
    expect(find.text('Juros economizados'), findsOneWidget);

    // De volta à tela inicial, a parcela aparece nas despesas do mês.
    await tester.tap(find.byTooltip('Voltar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Início'));
    await tester.pumpAndSettle();
    expect(find.text('Carro'), findsOneWidget);
    expect(find.text('parcela 1/12'), findsOneWidget);

    // Numa bolha própria, com a etiqueta "Financiamento".
    final row = find.byType(FinancingRow);
    expect(
      find.descendant(
        of: row,
        matching: find.widgetWithText(RowBadge, 'Financiamento'),
      ),
      findsOneWidget,
    );
    final card = tester.widget<RowCard>(
      find.descendant(of: row, matching: find.byType(RowCard)),
    );
    final c = SpendleColors.of(tester.element(row));
    expect(card.tint, c.strong);

    // Dá para marcar a parcela do mês como paga, como as outras despesas.
    await tester.tap(
      find.descendant(of: row, matching: find.byType(RoundCheck)),
    );
    await tester.pumpAndSettle();
    final paid = (await repo.financings.watchAll().first).single;
    expect(paid.isPaidIn(now), isTrue);
    expect(
      tester
          .widget<RowCard>(
            find.descendant(of: row, matching: find.byType(RowCard)),
          )
          .dimmed,
      isTrue,
    );
  });
}
