import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spendle/app.dart';
import 'package:spendle/core/benefit_payments.dart';
import 'package:spendle/core/money.dart';
import 'package:spendle/core/month_summary.dart';
import 'package:spendle/core/return_reserve.dart';
import 'package:spendle/core/year_month.dart';
import 'package:spendle/data/models/models.dart';
import 'package:spendle/data/repositories/spendle_repository.dart';
import 'package:spendle/state/providers.dart';

const dec = YearMonth(2026, 12);
const jan = YearMonth(2027, 1);
const feb = YearMonth(2027, 2);

/// Férias de 22/12/2026 a 20/01/2027 (30 dias), pagas em dezembro.
SalaryBenefit vacation({String? goal}) => SalaryBenefit(
  id: 'ferias',
  kind: SalaryBenefitKind.vacation,
  monthlyCents: 297769,
  startDate: DateTime(2026, 12, 22),
  reserveGoalId: goal,
  hasReserveGoalColumn: true,
);

GoalContribution move(DateTime date, int cents, {String id = 'm'}) =>
    GoalContribution(
      id: id,
      goalId: 'volta',
      userId: 'local',
      amountCents: cents,
      date: date,
    );

OneOffExpense bill(YearMonth m, int cents, [String id = 'a']) =>
    OneOffExpense(id: id, month: m, name: 'Fatura', amountCents: cents);

SpendleData data({
  SalaryBenefit? ferias,
  List<GoalContribution> moves = const [],
  List<OneOffExpense> oneOffs = const [],
}) => SpendleData(
  userId: 'local',
  // Salário líquido de um mês normal.
  settings: const UserSettings(id: 'local', salaryCents: 273177),
  expenses: const [],
  oneOffs: oneOffs,
  vouchers: const [],
  voucherExpenses: const [],
  extras: const [],
  cards: const [],
  households: const [],
  members: const [],
  products: const [],
  salaryBenefits: [?ferias],
  goalContributions: moves,
);

void main() {
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await initializeDateFormatting('pt_BR');
  });

  testWidgets('criar a reserva nas férias, ver nas Metas e entrar na volta', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final repo = SpendleRepository.memory();
    final now = YearMonth.now();
    await repo.settings.upsert(
      const UserSettings(id: 'local', salaryCents: 300000),
    );
    // Férias do dia 22 deste mês, 30 dias: a volta é no mês seguinte.
    await repo.salaryBenefits.upsert(
      SalaryBenefit(
        id: 'ferias',
        kind: SalaryBenefitKind.vacation,
        monthlyCents: 330000,
        startDate: now.dateAt(22),
      ),
    );
    // A fatura do mês da volta é maior que os dias de salário dele.
    await repo.oneOffs.upsert(bill(now.next, 250000));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [repositoryProvider.overrideWithValue(repo)],
        child: const SpendleApp(),
      ),
    );
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp)),
    );
    final d = container.read(spendleDataProvider).value!;
    final r = d.returnReserveOf(d.salaryBenefits.single)!;
    expect(r.month, now.next);
    expect(r.fromSalary, isFalse);
    expect(r.neededCents, 250000 - d.personalSummary(now.next).income);

    // Cartão das férias: sugestão e o botão de criar a reserva.
    await tester.tap(find.byTooltip('Receita extra do mês'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ver férias e 13º'));
    await tester.pumpAndSettle();
    expect(
      find.text('Reserva para a volta em ${now.next.longLabel()}'),
      findsOneWidget,
    );
    expect(find.text(formatCents(r.neededCents)), findsWidgets);
    await tester.ensureVisible(find.text('Criar a reserva'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Criar a reserva'));
    await tester.pumpAndSettle();
    final goal = (await repo.goals.watchAll().first).single;
    expect(goal.name, 'Volta das férias');
    expect(goal.targetCents, r.neededCents);
    expect(goal.targetMonth, now);
    final linked = (await repo.salaryBenefits.watchAll().first).single;
    expect(linked.reserveGoalId, goal.id);
    expect(find.text('Falta guardar'), findsOneWidget);

    // Guarda tudo neste mês: o cartão diz que está tudo guardado.
    await repo.goalContributions.upsert(
      GoalContribution(
        id: 'deposito',
        goalId: goal.id,
        userId: container.read(spendleDataProvider).value!.userId,
        amountCents: r.neededCents,
        date: now.dateAt(1),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('reserva-tudo-guardado')), findsOneWidget);

    // A mesma meta aparece em Metas, marcada como a reserva.
    await tester.tap(find.byTooltip('Voltar').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Planejar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Metas'));
    await tester.pumpAndSettle();
    expect(find.text('Volta das férias'), findsOneWidget);
    expect(
      find.text(
        'Reserva da volta das férias · entra em ${now.next.longLabel()}',
      ),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('Voltar').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Início'));
    await tester.pumpAndSettle();

    // No mês da volta, a reserva entra no Saldo numa linha embaixo do
    // Salário.
    container.read(selectedMonthProvider.notifier).goTo(now.next);
    await tester.pumpAndSettle();
    final note = find.byKey(const ValueKey('nota-reserva-ferias'));
    expect(note, findsOneWidget);
    expect(
      tester.widget<Text>(note).data,
      '+ ${formatCents(r.neededCents)} da reserva das férias',
    );
    final back = container.read(monthSummaryProvider).value!;
    expect(back.reserveIn, r.neededCents);
    expect(back.ownBalance + back.reserveIn, 0);
  });

  test('a reserva entra no mês da volta: o primeiro depois do pagamento', () {
    final calc = vacationCalcOf(vacation())!;
    expect(calc.paymentMonth, dec);
    expect(reserveReleaseMonth(calc), jan);
    // Férias que começam e terminam no mês do pagamento não pedem reserva.
    final inside = vacationCalcOf(
      SalaryBenefit(
        id: 'x',
        kind: SalaryBenefitKind.vacation,
        monthlyCents: 297769,
        startDate: DateTime(2027, 7, 5),
        days: 15,
      ),
    )!;
    expect(reserveReleaseMonth(inside), isNull);
  });

  test('o guardado em dezembro sai de dezembro e entra sozinho em janeiro', () {
    final d = data(
      ferias: vacation(goal: 'volta'),
      moves: [move(DateTime(2026, 12, 20), 124000)],
      oneOffs: [bill(jan, 259886)],
    );
    final december = d.personalSummary(dec);
    final january = d.personalSummary(jan);
    expect(december.goalSaved, 124000);
    expect(december.reserveIn, 0);
    expect(january.goalSaved, 0);
    expect(january.reserveIn, 124000);
    // Janeiro: 10 dias de salário, a fatura, a sobra de dezembro e a reserva.
    expect(january.income, 91059);
    expect(january.balance, 91059 - 259886 + january.carryIn + 124000);
    expect(january.ownBalance, 91059 - 259886);
    // A reserva não é renda nova: a renda de janeiro continua a mesma.
    expect(
      january.income,
      data(ferias: vacation()).personalSummary(jan).income,
    );
    // Fevereiro não recebe a reserva de novo.
    expect(d.personalSummary(feb).reserveIn, 0);
  });

  test('retirar da reserva em janeiro não conta duas vezes', () {
    final d = data(
      ferias: vacation(goal: 'volta'),
      moves: [
        move(DateTime(2026, 12, 20), 124000),
        move(DateTime(2027, 1, 22), -124000, id: 'retirada'),
      ],
    );
    final january = d.personalSummary(jan);
    expect(january.goalSaved, 0);
    expect(january.reserveIn, 124000);
  });

  test('retirar antes da volta diminui o que entra em janeiro', () {
    final d = data(
      ferias: vacation(goal: 'volta'),
      moves: [
        move(DateTime(2026, 12, 20), 124000),
        move(DateTime(2026, 12, 28), -24000, id: 'retirada'),
      ],
    );
    expect(d.personalSummary(dec).goalSaved, 100000);
    expect(d.personalSummary(jan).reserveIn, 100000);
  });

  test('meta que não é reserva segue como antes: só a retirada volta', () {
    final d = data(
      ferias: vacation(),
      moves: [
        move(DateTime(2026, 12, 20), 124000),
        move(DateTime(2027, 1, 22), -124000, id: 'retirada'),
      ],
    );
    final january = d.personalSummary(jan);
    expect(january.reserveIn, 0);
    expect(january.goalSaved, -124000);
  });

  test('só os valores da própria pessoa entram na reserva', () {
    final d = data(
      ferias: vacation(goal: 'volta'),
      moves: [
        move(DateTime(2026, 12, 20), 124000),
        GoalContribution(
          id: 'outra',
          goalId: 'volta',
          userId: 'namorada',
          amountCents: 50000,
          date: DateTime(2026, 12, 21),
        ),
      ],
    );
    expect(d.personalSummary(jan).reserveIn, 124000);
  });

  test('a sugestão é o que janeiro não cobre sozinho', () {
    const goal = Goal(
      id: 'volta',
      name: 'Volta ao trabalho',
      targetCents: 124000,
    );
    final d = data(
      ferias: vacation(goal: 'volta'),
      moves: [move(DateTime(2026, 12, 20), 124000)],
      oneOffs: [bill(jan, 259886)],
    );
    final r = d.returnReserveOf(d.salaryBenefits.single, goals: [goal])!;
    expect(r.month, jan);
    expect(r.fromSalary, isFalse);
    expect(r.incomeCents, 91059);
    expect(r.spentCents, 259886);
    expect(r.neededCents, 259886 - 91059);
    expect(r.savedCents, 124000);
    expect(r.remainingCents, 259886 - 91059 - 124000);
    expect(r.done, isFalse);
    expect(r.goal, goal);

    // Com o que falta guardado, está tudo certo.
    final full = data(
      ferias: vacation(goal: 'volta'),
      moves: [move(DateTime(2026, 12, 20), 259886 - 91059)],
      oneOffs: [bill(jan, 259886)],
    );
    final done = full.returnReserveOf(
      full.salaryBenefits.single,
      goals: [goal],
    )!;
    expect(done.done, isTrue);
    expect(done.remainingCents, 0);
    expect(full.personalSummary(jan).ownBalance + done.savedCents, 0);
  });

  test('sem contas de janeiro, a sugestão é o salário dos dias das férias', () {
    final d = data(ferias: vacation());
    final r = d.returnReserveOf(d.salaryBenefits.single)!;
    expect(r.fromSalary, isTrue);
    expect(r.neededCents, (273177 * 20 / 30).round());
    expect(r.hasGoal, isFalse);
    expect(r.done, isFalse);
  });

  test('férias ainda não salvas também têm sugestão (formulário)', () {
    final d = data(oneOffs: [bill(jan, 200000)]);
    final r = d.returnReserveOf(vacation())!;
    expect(r.neededCents, 200000 - 91059);
  });

  test('a reserva conta para o aviso da fatura do mês da volta', () {
    final s = MonthSummary.compute(
      month: jan,
      settings: const UserSettings(id: 'local', salaryCents: 100000),
      allExpenses: const [],
      allOneOffs: [bill(jan, 150000)],
      vouchers: const [],
      allVoucherExpenses: const [],
      reserveIn: 100000,
    );
    expect(s.balance, 50000);
    expect(s.status, BillStatus.ok);
  });

  test('a ligação com a meta vai e volta do banco', () {
    final linked = SalaryBenefit.fromMap({
      'id': 'f',
      'kind': 'vacation',
      'start_date': '2026-12-22',
      'reserve_goal_id': 'volta',
    });
    expect(linked.reserveGoalId, 'volta');
    expect(linked.hasReserveGoalColumn, isTrue);
    expect(linked.toMap()['reserve_goal_id'], 'volta');
    final cleared = linked.copyWith(clearReserveGoal: true);
    expect(cleared.reserveGoalId, isNull);
    expect(cleared.toMap().containsKey('reserve_goal_id'), isTrue);
    // Sem a migração 0036, a coluna não vai na gravação.
    final old = SalaryBenefit.fromMap({'id': 'f', 'kind': 'vacation'});
    expect(old.hasReserveGoalColumn, isFalse);
    expect(old.toMap().containsKey('reserve_goal_id'), isFalse);
  });
}
