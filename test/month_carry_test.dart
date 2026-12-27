import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spendle/app.dart';
import 'package:spendle/core/month_carry.dart';
import 'package:spendle/core/month_summary.dart';
import 'package:spendle/core/money.dart';
import 'package:spendle/core/year_month.dart';
import 'package:spendle/data/models/models.dart';
import 'package:spendle/data/repositories/spendle_repository.dart';
import 'package:spendle/features/insights/insights_screen.dart';
import 'package:spendle/state/providers.dart';

const dec = YearMonth(2026, 12);
const jan = YearMonth(2027, 1);
const feb = YearMonth(2027, 2);

SpendleData data({
  int salary = 500000,
  List<Expense> expenses = const [],
  List<OneOffExpense> oneOffs = const [],
  List<ExtraIncome> extras = const [],
  List<GoalContribution> goals = const [],
}) => SpendleData(
  userId: 'local',
  settings: UserSettings(id: 'local', salaryCents: salary),
  expenses: expenses,
  oneOffs: oneOffs,
  vouchers: const [],
  voucherExpenses: const [],
  extras: extras,
  cards: const [],
  households: const [],
  members: const [],
  products: const [],
  goalContributions: goals,
);

GoalContribution goalMove(
  DateTime date,
  int cents, {
  String id = 'g',
  String user = 'local',
}) => GoalContribution(
  id: id,
  goalId: 'volta',
  userId: user,
  amountCents: cents,
  date: date,
);

OneOffExpense oneOff(YearMonth m, int cents, [String id = 'a']) =>
    OneOffExpense(id: id, month: m, name: 'Mercado', amountCents: cents);

void main() {
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await initializeDateFormatting('pt_BR');
  });

  test('a sobra entra no Saldo, mas não na renda', () {
    final s = MonthSummary.compute(
      month: jan,
      settings: const UserSettings(id: 'local', salaryCents: 300000),
      allExpenses: const [],
      allOneOffs: const [],
      vouchers: const [],
      allVoucherExpenses: const [],
      carryIn: 40000,
    );
    expect(s.income, 300000);
    expect(s.carryIn, 40000);
    expect(s.balance, 340000);
    expect(s.monthBalance, 300000);
  });

  test('o que sobra em dezembro entra em janeiro, e segue encadeado', () {
    final d = data(
      expenses: const [
        Expense(id: 'luz', name: 'Luz', amountCents: 20000, startMonth: dec),
      ],
      oneOffs: [oneOff(dec, 100000), oneOff(jan, 600000, 'b')],
    );
    final december = d.personalSummary(dec);
    expect(december.carryIn, 0);
    expect(december.balance, 500000 - 20000 - 100000);

    final january = d.personalSummary(jan);
    expect(january.carryIn, 380000);
    // 5.000 - 200 - 6.000 + 3.800 que sobrou de dezembro.
    expect(january.balance, 500000 - 20000 - 600000 + 380000);
    expect(january.monthBalance, -120000);

    // Janeiro ainda fechou no azul com a sobra de dezembro: passa adiante.
    final february = d.personalSummary(feb);
    expect(february.carryIn, 260000);
    expect(february.balance, 500000 - 20000 + 260000);
  });

  test('um mês no vermelho não leva o que faltou para o seguinte', () {
    final d = data(oneOffs: [oneOff(dec, 650000)]);
    expect(d.personalSummary(dec).balance, -150000);
    expect(d.personalSummary(jan).carryIn, 0);
    expect(d.personalSummary(jan).balance, 500000);
    expect(carryOf(-150000), 0);
    expect(carryOf(-150000, negative: true), -150000);
    expect(carryOf(25000), 25000);
  });

  test('a sobra começa no primeiro mês com algo lançado com data', () {
    // Parcela de uma compra de março: até dezembro só havia salário e a
    // parcela, sem uso do app. Esses meses não criam sobra.
    final d = data(
      expenses: const [
        Expense(
          id: 'tv',
          name: 'TV',
          amountCents: 30000,
          startMonth: YearMonth(2026, 3),
          installments: 12,
        ),
      ],
      oneOffs: [oneOff(dec, 100000)],
    );
    expect(d.carryStart, dec);
    expect(d.personalSummary(const YearMonth(2026, 11)).carryIn, 0);
    expect(d.personalSummary(dec).carryIn, 0);
    expect(d.personalSummary(jan).carryIn, 500000 - 30000 - 100000);

    // Sem nada lançado com data, nenhum mês recebe sobra.
    final empty = data(
      expenses: const [
        Expense(id: 'luz', name: 'Luz', amountCents: 20000, startMonth: dec),
      ],
    );
    expect(empty.carryStart, isNull);
    expect(empty.personalSummary(jan).carryIn, 0);
  });

  test('uma receita extra também marca o começo e entra na sobra', () {
    final d = data(
      extras: const [ExtraIncome(id: 'x', month: dec, amountCents: 20000)],
    );
    expect(d.carryStart, dec);
    expect(d.personalSummary(jan).carryIn, 520000);
  });

  test('um mês distante não refaz a conta de cada mês de novo', () {
    final d = data(oneOffs: [oneOff(dec, 100000)]);
    final far = d.personalSummary(const YearMonth(2031, 12));
    // 5 anos de 5.000 depois de dezembro, mais os 4.000 de dezembro.
    expect(far.carryIn, 400000 + 500000 * 59);
    expect(identical(d.personalSummary(jan), d.personalSummary(jan)), isTrue);
  });

  testWidgets('a sobra aparece embaixo do Salário e no Saldo', (tester) async {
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
    final now = YearMonth.now();
    await repo.settings.upsert(
      const UserSettings(id: 'local', salaryCents: 350000),
    );
    await repo.oneOffs.upsert(oneOff(now, 50000));
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp)),
    );

    // No mês do gasto nada veio de antes.
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('nota-sobra')), findsNothing);

    // No mês seguinte entram os 3.000 que sobraram, numa linha à parte: o
    // Salário continua 3.500 e o Saldo conta com a sobra.
    container.read(selectedMonthProvider.notifier).goTo(now.next);
    await tester.pumpAndSettle();
    final note = find.byKey(const ValueKey('nota-sobra'));
    expect(note, findsOneWidget);
    final name = now.longLabel().split(' ').first;
    expect(
      tester.widget<Text>(note).data,
      '+ ${formatCents(300000)} que sobrou de $name',
    );
    expect(find.text(formatCents(350000)), findsWidgets);
    expect(find.text(formatCents(650000)), findsWidgets);

    // Tocar na linha volta para o mês de onde veio a sobra.
    await tester.tap(note);
    await tester.pumpAndSettle();
    expect(container.read(selectedMonthProvider), now);
  });

  testWidgets('no gráfico, a barra dos gastos fica dentro do quadro', (
    tester,
  ) async {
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
    final now = YearMonth.now();
    await repo.settings.upsert(
      const UserSettings(id: 'local', salaryCents: 100000),
    );
    // Este mês gasta o triplo da renda; o anterior, metade.
    await repo.oneOffs.upsert(oneOff(now, 300000));
    await repo.oneOffs.upsert(oneOff(now.previous, 50000, 'b'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(InsightStrip).first);
    await tester.pumpAndSettle();

    for (var i = 0; i < 6; i++) {
      final box = tester.getRect(find.byKey(ValueKey('barra-quadro-$i')));
      final bar = tester.getRect(find.byKey(ValueKey('barra-gastos-$i')));
      // Folga em volta da barra: ela não encosta no quadro.
      expect(bar.top, greaterThanOrEqualTo(box.top + 3.9), reason: '$i');
      expect(bar.bottom, lessThanOrEqualTo(box.bottom - 3.9), reason: '$i');
      expect(bar.left, greaterThan(box.left), reason: '$i');
      expect(bar.right, lessThan(box.right), reason: '$i');
    }
    // No mês que passou da renda, uma linha marca até onde a renda chega:
    // um terço da altura da barra.
    final bar = tester.getRect(find.byKey(const ValueKey('barra-gastos-5')));
    final line = tester.getRect(find.byKey(const ValueKey('linha-renda-5')));
    expect(bar.bottom - line.bottom, closeTo(bar.height / 3, 0.5));
    expect(find.byKey(const ValueKey('linha-renda-4')), findsNothing);
  });

  test('guardar numa meta sai do Saldo e retirar dela volta', () {
    // Como a Volta ao trabalho: guarda em dezembro e usa em janeiro.
    final d = data(
      oneOffs: [oneOff(dec, 100000)],
      goals: [
        goalMove(DateTime(2026, 12, 22), 124000),
        goalMove(DateTime(2027, 1, 10), -124000, id: 'g2'),
        // O que outra pessoa guardou na mesma meta não sai do seu Saldo.
        goalMove(DateTime(2026, 12, 20), 90000, id: 'g3', user: 'outra'),
      ],
    );
    final december = d.personalSummary(dec);
    expect(december.goalSaved, 124000);
    expect(december.balance, 500000 - 100000 - 124000);

    final january = d.personalSummary(jan);
    expect(january.goalSaved, -124000);
    expect(january.carryIn, 276000);
    expect(january.balance, 500000 + 124000 + 276000);
  });

  test('um valor guardado numa meta também marca o começo da sobra', () {
    final d = data(goals: [goalMove(DateTime(2026, 12, 5), 30000)]);
    expect(d.carryStart, dec);
    expect(d.personalSummary(jan).carryIn, 470000);
    // Só o que a própria pessoa guardou conta.
    final other = data(
      goals: [goalMove(DateTime(2026, 12, 5), 30000, user: 'outra')],
    );
    expect(other.carryStart, isNull);
  });

  testWidgets('o Saldo da tela conta o que foi guardado nas metas', (
    tester,
  ) async {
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
    final now = YearMonth.now();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp)),
    );
    final me = container.read(userIdProvider);
    await repo.settings.upsert(
      const UserSettings(id: 'local', salaryCents: 350000),
    );
    await repo.goalContributions.upsert(
      goalMove(now.dateAt(2), 50000, user: me),
    );
    await tester.pumpAndSettle();
    final s = container.read(monthSummaryProvider).value!;
    expect(s.goalSaved, 50000);
    expect(s.balance, 300000);
    expect(find.text(formatCents(300000)), findsWidgets);
  });
}
