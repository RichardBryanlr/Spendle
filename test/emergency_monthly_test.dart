// Sugestão de quanto guardar por mês na reserva de emergência: vem da
// sobra real dos últimos meses e, sem gastos, do salário líquido.
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendle/app.dart';
import 'package:spendle/core/emergency.dart';
import 'package:spendle/core/month_summary.dart';
import 'package:spendle/core/year_month.dart';
import 'package:spendle/data/models/models.dart';
import 'package:spendle/data/repositories/spendle_repository.dart';
import 'package:spendle/features/tutorial/tutorial.dart';
import 'package:spendle/state/providers.dart';

MonthSummary _month(
  YearMonth month, {
  int salary = 500000,
  int oneOff = 0,
  int saved = 0,
}) => MonthSummary.compute(
  month: month,
  settings: UserSettings(id: 'u', salaryCents: salary),
  allExpenses: const [],
  allOneOffs: [
    if (oneOff > 0)
      OneOffExpense(id: 'o', month: month, name: 'Conta', amountCents: oneOff),
  ],
  vouchers: const [],
  allVoucherExpenses: const [],
  emergencySaved: saved,
);

Future<SpendleRepository> _openReserve(
  WidgetTester tester, {
  bool withExpenses = true,
}) async {
  SharedPreferences.setMockInitialValues({
    'tutorial.welcome_seen': true,
    'tutorial.about_you_seen': true,
    'tutorial.tips_seen': [for (final t in SpendleTip.values) t.name],
    'tutorial.intros_seen': [for (final i in TabIntro.values) i.name],
  });
  Tutorial.instance.resetForTest();
  tester.view.physicalSize = const Size(390, 844) * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  final repo = SpendleRepository.memory();
  final now = YearMonth.now();
  await repo.settings.upsert(
    const UserSettings(id: 'local', salaryCents: 400000),
  );
  if (withExpenses) {
    await repo.expenses.upsert(
      Expense(id: 'e', name: 'Aluguel', amountCents: 230000, startMonth: now),
    );
    await repo.oneOffs.upsert(
      OneOffExpense(id: 'o', month: now, name: 'Lanche', amountCents: 15000),
    );
  }
  await tester.pumpWidget(
    ProviderScope(
      overrides: [repositoryProvider.overrideWithValue(repo)],
      child: const SpendleApp(),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Planejar'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Reserva de emergência'));
  await tester.pumpAndSettle();
  return repo;
}

void main() {
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await initializeDateFormatting('pt_BR');
  });
  tearDown(Tutorial.instance.resetForTest);

  final now = YearMonth(2026, 12);

  group('quanto guardar por mês', () {
    test('sem gastos, sugere 10% do salário líquido', () {
      final s = suggestMonthlySave(
        months: [_month(now), _month(now.previous)],
        netSalaryCents: 500000,
        savedCents: 0,
        targetCents: 0,
      );
      expect(s.basis, MonthlySaveBasis.salary);
      expect(s.cents, 50000);
      expect(s.monthsToGoal, isNull);
    });

    test('com gastos, sugere metade da sobra média dos meses', () {
      // Sobras: 2.000, 1.000 e 3.000 → média 2.000 → metade 1.000.
      final s = suggestMonthlySave(
        months: [
          _month(now, oneOff: 300000),
          _month(now.previous, oneOff: 400000),
          _month(now.addMonths(-2), oneOff: 200000),
        ],
        netSalaryCents: 500000,
        savedCents: 0,
        targetCents: 1200000,
      );
      expect(s.basis, MonthlySaveBasis.leftover);
      expect(s.leftoverCents, 200000);
      expect(s.monthsUsed, 3);
      expect(s.cents, 100000);
      expect(s.monthsToGoal, 12);
    });

    test('meses sem gastos ficam fora da média', () {
      final s = suggestMonthlySave(
        months: [_month(now, oneOff: 300000), _month(now.previous)],
        netSalaryCents: 500000,
        savedCents: 0,
        targetCents: 0,
      );
      expect(s.monthsUsed, 1);
      expect(s.leftoverCents, 200000);
      expect(s.cents, 100000);
    });

    test('só os 3 meses mais novos contam', () {
      final s = suggestMonthlySave(
        months: [
          _month(now, oneOff: 300000),
          _month(now.previous, oneOff: 300000),
          _month(now.addMonths(-2), oneOff: 300000),
          _month(now.addMonths(-3), oneOff: 499000),
        ],
        netSalaryCents: 500000,
        savedCents: 0,
        targetCents: 0,
      );
      expect(s.monthsUsed, 3);
      expect(s.leftoverCents, 200000);
    });

    test('o que já foi para a reserva não diminui a sobra', () {
      final s = suggestMonthlySave(
        months: [_month(now, oneOff: 300000, saved: 150000)],
        netSalaryCents: 500000,
        savedCents: 150000,
        targetCents: 0,
      );
      expect(s.leftoverCents, 200000);
      expect(s.cents, 100000);
    });

    test('sem sobra, não sugere valor', () {
      final s = suggestMonthlySave(
        months: [_month(now, oneOff: 600000)],
        netSalaryCents: 500000,
        savedCents: 0,
        targetCents: 1000000,
      );
      expect(s.basis, MonthlySaveBasis.noLeftover);
      expect(s.cents, 0);
      expect(s.leftoverCents, -100000);
    });

    test('não passa do que falta e para quando chega na meta', () {
      final almost = suggestMonthlySave(
        months: [_month(now, oneOff: 300000)],
        netSalaryCents: 500000,
        savedCents: 950000,
        targetCents: 1000000,
      );
      expect(almost.cents, 50000);
      expect(almost.monthsToGoal, 1);

      final done = suggestMonthlySave(
        months: [_month(now, oneOff: 300000)],
        netSalaryCents: 500000,
        savedCents: 1000000,
        targetCents: 1000000,
      );
      expect(done.basis, MonthlySaveBasis.done);
      expect(done.cents, 0);
    });

    test('sem meta definida, usa a meta sugerida para o ritmo', () {
      final s = suggestMonthlySave(
        months: [_month(now)],
        netSalaryCents: 500000,
        savedCents: 0,
        targetCents: 0,
        fallbackTargetCents: 1380000,
      );
      expect(s.cents, 50000);
      expect(s.monthsToGoal, 28);
    });

    test('sem gastos e sem salário, não há o que sugerir', () {
      final s = suggestMonthlySave(
        months: [_month(now, salary: 0)],
        netSalaryCents: 0,
        savedCents: 0,
        targetCents: 0,
      );
      expect(s.basis, MonthlySaveBasis.none);
      expect(s.cents, 0);
    });

    test('arredonda para baixo num valor fácil de guardar', () {
      // Sobra 1.555,55 → metade 777,77 → 770,00.
      final s = suggestMonthlySave(
        months: [_month(now, salary: 400000, oneOff: 244445)],
        netSalaryCents: 400000,
        savedCents: 0,
        targetCents: 0,
      );
      expect(s.cents, 77000);
      // Abaixo de R$ 100: reais inteiros (sobra 155,55 → 77,77 → 77,00).
      final small = suggestMonthlySave(
        months: [_month(now, salary: 400000, oneOff: 384445)],
        netSalaryCents: 400000,
        savedCents: 0,
        targetCents: 0,
      );
      expect(small.cents, 7700);
    });
  });

  testWidgets('a tela sugere quanto guardar com a sobra do mês', (
    tester,
  ) async {
    final repo = await _openReserve(tester);
    final box = find.byKey(const ValueKey('reserva-sugestao-mensal'));
    expect(box, findsOneWidget);
    expect(
      find.descendant(of: box, matching: find.text('Sugestão por mês')),
      findsOneWidget,
    );
    // 4.000 - 2.300 - 150 = 1.550 de sobra → metade, arredondada: 770.
    expect(
      find.descendant(of: box, matching: find.textContaining('770,00')),
      findsOneWidget,
    );
    // O porquê fica no (i) da sugestão.
    expect(find.textContaining('1.550,00'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('reserva-sugestao-duvida')));
    await tester.pumpAndSettle();
    expect(find.textContaining('1.550,00'), findsOneWidget);
    await tester.tap(find.text('Entendi'));
    await tester.pumpAndSettle();
    // 13.800 / 770 → 18 meses até a meta sugerida.
    expect(
      find.text('Nesse ritmo, você junta a meta sugerida em 18 meses.'),
      findsOneWidget,
    );
    // Só sugere: nada foi salvo.
    expect(await repo.emergencyFunds.watchAll().first, isEmpty);
    expect(await repo.emergencyMoves.watchAll().first, isEmpty);
  });

  testWidgets('sem gastos, a tela usa o salário líquido', (tester) async {
    await _openReserve(tester, withExpenses: false);
    final box = find.byKey(const ValueKey('reserva-sugestao-mensal'));
    expect(box, findsOneWidget);
    expect(
      find.descendant(of: box, matching: find.textContaining('400,00')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('reserva-sugestao-duvida')));
    await tester.pumpAndSettle();
    expect(find.textContaining('10% do seu salário líquido'), findsOneWidget);
  });

  testWidgets('a explicação da reserva fica no botão de dúvida', (
    tester,
  ) async {
    await _openReserve(tester);
    const rule = 'O costume é guardar de 3 a 6 meses';
    expect(find.textContaining(rule), findsNothing);
    expect(find.textContaining('nada é guardado sozinho'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('reserva-duvida')));
    await tester.pumpAndSettle();
    expect(find.textContaining(rule), findsOneWidget);
    expect(find.textContaining('nada é guardado sozinho'), findsOneWidget);
  });

  testWidgets('a sugestão muda ao lançar um gasto', (tester) async {
    final repo = await _openReserve(tester, withExpenses: false);
    final box = find.byKey(const ValueKey('reserva-sugestao-mensal'));
    expect(
      find.descendant(of: box, matching: find.textContaining('400,00')),
      findsOneWidget,
    );
    await repo.oneOffs.upsert(
      OneOffExpense(
        id: 'n',
        month: YearMonth.now(),
        name: 'Mercado',
        amountCents: 200000,
      ),
    );
    await tester.pumpAndSettle();
    // 4.000 - 2.000 = 2.000 de sobra → 1.000 por mês.
    expect(
      find.descendant(of: box, matching: find.textContaining('1.000,00')),
      findsOneWidget,
    );
  });
}
