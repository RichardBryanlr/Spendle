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
    // Os dias do mês seguinte já vêm nas férias: sugere quanto guardar.
    final reserve = VacationCalc.compute(
      monthlyCents: 300000,
      start: start,
    ).reserve();
    expect(reserve.needed, isTrue);
    expect(
      find.textContaining('Guarde ${formatCents(reserve.cents)} para'),
      findsOneWidget,
    );
    await tester.ensureVisible(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    // Depois de salvar, o aviso diz quanto guardar e para quando.
    expect(find.text('Quanto guardar para a volta'), findsOneWidget);
    expect(find.text(formatCents(reserve.cents)), findsWidgets);
    await tester.tap(find.text('Entendi'));
    await tester.pumpAndSettle();
    expect(find.text('Quanto guardar para a volta'), findsNothing);
    expect(find.text('Guarde para ${now.next.longLabel()}'), findsOneWidget);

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
    // Admissão fica em "Mais opções", fechado por padrão.
    expect(field('dd/mm/aaaa'), findsNothing);
    await tester.tap(find.text('Mais opções'));
    await tester.pumpAndSettle();
    await tester.enterText(field('dd/mm/aaaa'), '20032026');
    await tester.pumpAndSettle();
    expect(field('9'), findsOneWidget);
    await tester.ensureVisible(find.text('OK'));
    await tester.pumpAndSettle();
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
    await tester.tap(find.text('Mais opções'));
    await tester.pumpAndSettle();
    await tester.enterText(field('o app calcula'), '${formatCents(0)}140000');
    await tester.pumpAndSettle();
    // 3.000 - 1.400 - INSS 248,58
    expect(find.textContaining(formatCents(135142)), findsOneWidget);
    await tester.ensureVisible(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    final saved = (await repo.salaryBenefits.watchAll().first).single;
    expect(saved.firstInstallmentCents, 140000);
  });

  testWidgets('férias simples: só salário e data; o resto em Mais opções', (
    tester,
  ) async {
    final repo = await open(tester);
    await repo.settings.upsert(
      const UserSettings(id: 'local', salaryCents: 270000),
    );
    await openBenefits(tester);
    await tester.tap(find.byTooltip('Lançar férias ou 13º'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Férias').last);
    await tester.pumpAndSettle();
    // Campos difíceis ficam escondidos, com uma explicação do que tem lá.
    expect(find.text('Dependentes no Imposto de Renda:'), findsNothing);
    expect(
      find.text('Pedi a 1ª parcela do 13º junto com as férias'),
      findsNothing,
    );
    expect(find.textContaining('pode pular'), findsOneWidget);
    expect(find.textContaining('salário base'), findsOneWidget);
    await tester.tap(find.text('Mais opções'));
    await tester.pumpAndSettle();
    expect(find.text('Dependentes no Imposto de Renda:'), findsOneWidget);
    expect(find.textContaining('Na dúvida, deixe 0'), findsOneWidget);
    expect(find.textContaining('Na dúvida, deixe desmarcado'), findsOneWidget);
    await tester.tap(find.text('Menos opções'));
    await tester.pumpAndSettle();

    // Férias de fim de ano: 20/12 a 18/01. Janeiro vem com 18 dias a menos,
    // então guarda 18/30 do salário líquido de Ajustes.
    await tester.enterText(
      field(formatCents(0)).first,
      '${formatCents(0)}300000',
    );
    await tester.enterText(field('dd/mm/aaaa'), '20122026');
    await tester.pumpAndSettle();
    final r = const YearMonth(2027, 1);
    expect(
      find.text('Guarde ${formatCents(162000)} para ${r.longLabel()}'),
      findsOneWidget,
    );
    await tester.ensureVisible(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('Quanto guardar para a volta'), findsOneWidget);
    expect(find.text(formatCents(162000)), findsWidgets);
    expect(find.textContaining('18 dias desse mês'), findsOneWidget);
    await tester.tap(find.text('Entendi'));
    await tester.pumpAndSettle();
    final saved = (await repo.salaryBenefits.watchAll().first).single;
    expect(saved.dependents, 0);
    expect(saved.variableAvgCents, 0);
    expect(saved.soldDays, 0);
    expect(saved.advance13th, isFalse);
  });
}
