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
  // Férias e 13º ficam no botão "Receita extra do mês" da tela inicial.
  await tester.tap(find.byTooltip('Receita extra do mês'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Ver férias e 13º'));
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
      find.textContaining(
        'Sugestão: guardar ${formatCents(reserve.cents)} para',
      ),
      findsOneWidget,
    );
    await tester.ensureVisible(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    // Depois de salvar, o aviso diz quanto guardar e para quando.
    expect(find.text('Sugestão: quanto guardar para a volta'), findsOneWidget);
    expect(find.text(formatCents(reserve.cents)), findsWidgets);
    await tester.tap(find.text('Entendi'));
    await tester.pumpAndSettle();
    expect(find.text('Sugestão: quanto guardar para a volta'), findsNothing);
    expect(
      find.text('Reserva para a volta em ${now.next.longLabel()}'),
      findsOneWidget,
    );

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
    await tester.enterText(
      field('o app calcula').first,
      '${formatCents(0)}140000',
    );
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

  testWidgets('13º aceita a 2ª parcela que veio de verdade', (tester) async {
    final repo = await open(tester);
    await openBenefits(tester);
    await tester.tap(find.byTooltip('Lançar férias ou 13º'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('13º salário').last);
    await tester.pumpAndSettle();
    await tester.enterText(
      field(formatCents(0)).first,
      '${formatCents(0)}500000',
    );
    await tester.enterText(field('${YearMonth.now().year}'), '2026');
    await tester.pumpAndSettle();
    // Pela conta: 5.000 - 2.500 - INSS 501,50 (IR zero).
    expect(find.textContaining(formatCents(199850)), findsOneWidget);
    await tester.tap(find.text('Mais opções'));
    await tester.pumpAndSettle();
    await tester.enterText(
      field('o app calcula').last,
      '${formatCents(0)}205400',
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining('2ª parcela: ${formatCents(205400)}'),
      findsOneWidget,
    );
    await tester.ensureVisible(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    final saved = (await repo.salaryBenefits.watchAll().first).single;
    expect(saved.secondInstallmentCents, 205400);
    expect(saved.firstInstallmentCents, isNull);
    // O cartão mostra a 2ª parcela recebida e quanto daria pela conta.
    expect(find.textContaining('2ª parcela recebida em'), findsOneWidget);
    expect(
      find.textContaining('Pela conta, seria ${formatCents(199850)}'),
      findsOneWidget,
    );
  });

  testWidgets('férias pelo botão de receita extra, com explicações no (i)', (
    tester,
  ) async {
    final repo = await open(tester);
    await repo.settings.upsert(
      const UserSettings(id: 'local', salaryCents: 270000),
    );
    // Férias e 13º saíram de Ajustes e ficam na receita extra do mês.
    await tester.tap(find.text('Ajustes'));
    await tester.pumpAndSettle();
    expect(find.text('Férias e 13º'), findsNothing);
    await tester.tap(find.text('Início'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Receita extra do mês'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Receitas extras de'), findsOneWidget);
    expect(find.text('13º salário'), findsOneWidget);
    await tester.tap(find.text('Férias'));
    await tester.pumpAndSettle();
    expect(find.text('Lançar férias'), findsOneWidget);

    // Sem textos de ajuda na tela: a explicação abre só no (i).
    expect(find.textContaining('salário base'), findsNothing);
    await tester.tap(find.byTooltip('O que é isso?').first);
    await tester.pumpAndSettle();
    expect(find.text('Salário bruto'), findsOneWidget);
    expect(find.textContaining('salário base'), findsOneWidget);
    await tester.tap(find.text('Entendi'));
    await tester.pumpAndSettle();
    expect(find.textContaining('salário base'), findsNothing);

    // Campos difíceis ficam em "Mais opções", cada um com o seu (i).
    expect(find.text('Dependentes no IR:'), findsNothing);
    expect(find.text('Receber o adiantamento do 13º junto'), findsNothing);
    await tester.tap(find.text('Mais opções'));
    await tester.pumpAndSettle();
    expect(find.text('Dependentes no IR:'), findsOneWidget);
    expect(find.text('Receber o adiantamento do 13º junto'), findsOneWidget);
    expect(find.textContaining('Na dúvida'), findsNothing);
    await tester.tap(find.byTooltip('O que é isso?').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('Na dúvida, deixe desmarcado'), findsOneWidget);
    await tester.tap(find.text('Entendi'));
    await tester.pumpAndSettle();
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
      find.text(
        'Sugestão: guardar ${formatCents(162000)} para ${r.longLabel()}',
      ),
      findsOneWidget,
    );
    await tester.ensureVisible(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('Sugestão: quanto guardar para a volta'), findsOneWidget);
    expect(find.text(formatCents(162000)), findsWidgets);
    // Janeiro ainda não tem contas: a sugestão é o salário dos dias.
    expect(
      find.textContaining('ainda não tem contas no Spendle'),
      findsOneWidget,
    );
    expect(find.textContaining('aparece também em Metas'), findsOneWidget);
    await tester.tap(find.text('Entendi'));
    await tester.pumpAndSettle();

    // Depois de fechar o aviso, a sugestão continua no cartão das férias.
    await openBenefits(tester);
    expect(
      find.text('Reserva para a volta em ${r.longLabel()}'),
      findsOneWidget,
    );
    expect(find.text(formatCents(162000)), findsOneWidget);
    final saved = (await repo.salaryBenefits.watchAll().first).single;
    expect(saved.dependents, 0);
    expect(saved.variableAvgCents, 0);
    expect(saved.soldDays, 0);
    expect(saved.advance13th, isFalse);
  });

  testWidgets('o Salário do início mostra só o salário; o 13º fica embaixo', (
    tester,
  ) async {
    final repo = await open(tester);
    await repo.settings.upsert(
      const UserSettings(id: 'local', salaryCents: 350000),
    );
    final year = YearMonth.now().year;
    await repo.salaryBenefits.upsert(
      SalaryBenefit(
        id: 'b13',
        kind: SalaryBenefitKind.thirteenth,
        monthlyCents: 400000,
        year: year,
      ),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp)),
    );
    final calc = ThirteenthCalc.compute(monthlyCents: 400000, year: year);

    // Em dezembro cai a 2ª parcela: o Salário continua 3.500 e a parcela
    // aparece embaixo dele. O Saldo conta com ela.
    container.read(selectedMonthProvider.notifier).goTo(YearMonth(year, 12));
    await tester.pumpAndSettle();
    expect(find.text(formatCents(350000)), findsOneWidget);
    final note = find.byKey(const ValueKey('nota-ferias-13'));
    expect(note, findsOneWidget);
    expect(
      tester.widget<Text>(note).data,
      '+ ${formatCents(calc.secondCents)} de 13º',
    );
    expect(find.text(formatCents(350000 + calc.secondCents)), findsWidgets);

    // Num mês sem férias nem 13º não aparece nada embaixo.
    container.read(selectedMonthProvider.notifier).goTo(YearMonth(year, 3));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('nota-ferias-13')), findsNothing);
    expect(find.text(formatCents(350000)), findsWidgets);

    // Tocar na linha abre a tela de férias e 13º.
    container.read(selectedMonthProvider.notifier).goTo(YearMonth(year, 12));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nota-ferias-13')));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Lançar férias ou 13º'), findsOneWidget);
  });
}
