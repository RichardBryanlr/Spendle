import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spendle/app.dart';
import 'package:spendle/core/labor_benefits.dart';
import 'package:spendle/core/money.dart';
import 'package:spendle/core/year_month.dart';
import 'package:spendle/data/models/models.dart';
import 'package:spendle/data/repositories/spendle_repository.dart';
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

Future<void> openBenefits(WidgetTester tester) async {
  await tester.tap(find.text('Ajustes'));
  await tester.pumpAndSettle();
  final item = find.text('Férias e 13º');
  await tester.scrollUntilVisible(
    item,
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.tap(item);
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

  testWidgets('lançar férias mostra o líquido e soma na renda do mês', (
    tester,
  ) async {
    final repo = await open(tester);
    final now = YearMonth.now();
    // Férias que começam no dia 10 do mês aberto: pagas no dia 8.
    final start = now.dateAt(10);
    await openBenefits(tester);
    expect(find.text('Nenhuma férias ou 13º'), findsOneWidget);

    await tester.tap(find.byTooltip('Lançar férias ou 13º'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Férias').last);
    await tester.pumpAndSettle();
    await tester.enterText(
      field(formatCents(0)).first,
      '${formatCents(0)}300000',
    );
    final d =
        '${start.day.toString().padLeft(2, '0')}'
        '${start.month.toString().padLeft(2, '0')}${start.year}';
    await tester.enterText(field('dd/mm/aaaa'), d);
    await tester.pumpAndSettle();
    expect(find.textContaining(formatCents(363142)), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    final saved = (await repo.salaryBenefits.watchAll().first).single;
    expect(saved.kind, SalaryBenefitKind.vacation);
    expect(saved.monthlyCents, 300000);
    expect(saved.days, 30);
    expect(saved.startDate, start);

    // Cartão com a conta e o total do mês no rodapé.
    expect(find.text('1/3 das férias'), findsOneWidget);
    expect(find.text(formatCents(363142)), findsWidgets);

    // Na tela inicial, o salário do mês já inclui as férias, menos os dias
    // de descanso deste mês (que vieram adiantados nas férias).
    final cutDays = vacationDaysByMonth(start, 30)[now]!;
    final cut = (200000 * cutDays / 30).round();
    await repo.settings.upsert(
      const UserSettings(id: 'local', salaryCents: 200000),
    );
    await tester.tap(find.byTooltip('Voltar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Início'));
    await tester.pumpAndSettle();
    // Sem despesas, o saldo do mês mostra o mesmo valor.
    expect(find.text(formatCents(200000 - cut + 363142)), findsWidgets);
  });

  testWidgets('13º sugere os meses pela data de admissão', (tester) async {
    final repo = await open(tester);
    await openBenefits(tester);
    await tester.tap(find.byTooltip('Lançar férias ou 13º'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('13º salário').last);
    await tester.pumpAndSettle();
    await tester.enterText(
      field(formatCents(0)).first,
      '${formatCents(0)}360000',
    );
    await tester.enterText(field('${YearMonth.now().year}'), '2026');
    await tester.enterText(field('dd/mm/aaaa'), '20032026');
    await tester.pumpAndSettle();
    expect(field('9'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    final saved = (await repo.salaryBenefits.watchAll().first).single;
    expect(saved.months, 9);
    expect(saved.year, 2026);
    expect(saved.admissionDate, DateTime(2026, 3, 20));
    expect(find.text('13º salário de 2026'), findsOneWidget);
  });

  testWidgets('13º aceita a 1ª parcela que veio de verdade', (tester) async {
    final repo = await open(tester);
    await openBenefits(tester);
    await tester.tap(find.byTooltip('Lançar férias ou 13º'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('13º salário').last);
    await tester.pumpAndSettle();
    await tester.enterText(
      field(formatCents(0)).first,
      '${formatCents(0)}300000',
    );
    await tester.enterText(field('${YearMonth.now().year}'), '2026');
    await tester.enterText(field('o app calcula'), '${formatCents(0)}140000');
    await tester.pumpAndSettle();
    // 3.000 - 1.400 - INSS 248,58
    expect(find.textContaining(formatCents(135142)), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    final saved = (await repo.salaryBenefits.watchAll().first).single;
    expect(saved.firstInstallmentCents, 140000);
  });
}
