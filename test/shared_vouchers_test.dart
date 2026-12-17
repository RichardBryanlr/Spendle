import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendle/core/month_summary.dart';
import 'package:spendle/core/voucher_cycle.dart';
import 'package:spendle/core/year_month.dart';
import 'package:spendle/data/models/models.dart';
import 'package:spendle/data/repositories/spendle_repository.dart';
import 'package:spendle/features/expenses/expense_rows.dart';
import 'package:spendle/features/tutorial/tutorial.dart';
import 'package:spendle/state/providers.dart';
import 'package:spendle/ui/theme/spendle_theme.dart';
import 'package:spendle/ui/widgets/spendle_widgets.dart';

import 'package:spendle/core/money.dart';

import 'companies_test.dart' show profileButton;
import 'mobile_shell_test.dart' show field;
import 'usability_test.dart' show openPhone;

final now = YearMonth.now();

const casa = Household(id: 'h1', name: 'Casa Silva', inviteCode: 'ABC123');
const vrPessoal = Voucher(id: 'v1', name: 'VR pessoal', amountCents: 50000);
const vaCasa = Voucher(
  id: 'v2',
  name: 'VA da casa',
  amountCents: 60000,
  householdId: 'h1',
);

VoucherExpense gasto(
  String id,
  String name,
  int cents, {
  String? voucherId,
  String? householdId,
  String? userId,
}) => VoucherExpense(
  id: id,
  month: now,
  date: now.dateAt(1),
  category: 'Mercado',
  name: name,
  amountCents: cents,
  voucherId: voucherId,
  householdId: householdId,
  userId: userId,
);

SpendleData sample() => SpendleData(
  userId: 'mae',
  settings: const UserSettings(id: 'mae'),
  expenses: const [],
  oneOffs: const [],
  vouchers: const [vrPessoal, vaCasa],
  voucherExpenses: [
    gasto('e1', 'Padaria', 20000, voucherId: 'v1'),
    gasto(
      'e2',
      'Feira',
      70000,
      voucherId: 'v2',
      householdId: 'h1',
      userId: 'filho',
    ),
  ],
  extras: const [],
  cards: const [],
  households: const [casa],
  members: const [
    HouseholdMember(
      id: 'm1',
      householdId: 'h1',
      userId: 'mae',
      displayName: 'Mãe',
    ),
    HouseholdMember(
      id: 'm2',
      householdId: 'h1',
      userId: 'filho',
      displayName: 'Ana',
    ),
  ],
  products: const [],
);

/// Telefone com uma casa e um vale pessoal e um da casa.
Future<SpendleRepository> openWithHouse(WidgetTester tester) async {
  final repo = await openPhone(tester);
  await repo.households.upsert(casa);
  await repo.members.upsert(
    const HouseholdMember(
      id: 'm1',
      householdId: 'h1',
      userId: 'local',
      displayName: 'Mãe',
    ),
  );
  await repo.members.upsert(
    const HouseholdMember(
      id: 'm2',
      householdId: 'h1',
      userId: 'filho',
      displayName: 'Ana',
    ),
  );
  await repo.vouchers.upsert(vrPessoal);
  await repo.vouchers.upsert(vaCasa);
  await repo.voucherExpenses.upsert(
    gasto('e1', 'Padaria', 20000, voucherId: 'v1'),
  );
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

  group('regras dos vales da casa', () {
    test('o saldo pessoal não conta os vales nem os gastos da casa', () {
      final p = sample().personalSummary(now);
      expect(p.voucherBudget, 50000);
      expect(p.voucherExpenses.map((e) => e.name), ['Padaria']);
      // Só o que passou do vale da casa, enquanto ninguém marcou que pagou.
      expect(p.voucherOverflows.single.voucher?.id, 'v2');
      expect(p.voucherOverflow, 10000);
    });

    test('a casa vê só os vales e os gastos dela', () {
      final s = sample().voucherSummary(now, householdId: 'h1');
      expect(s.voucherBudget, 60000);
      expect(s.voucherExpenses.map((e) => e.name), ['Feira']);
      expect(s.voucherRemaining, -10000);
      expect(s.voucherOverflow, 10000);
      // Os gastos da casa não viram despesa de ninguém.
      expect(s.expensesTotal, 0);
      expect(sample().voucherSummary(now).voucherBudget, 50000);
    });

    test('mostra quem lançou pelo nome usado na casa', () {
      final d = sample();
      expect(d.memberName('h1', 'filho'), 'Ana');
      // Sem dono conhecido (modo demonstração): quem está usando o app.
      expect(d.memberName('h1', null), 'Mãe');
      expect(d.memberName('h1', 'outra'), isNull);
    });

    test('household_id só vai para o banco quando o vale é de uma casa', () {
      expect(vrPessoal.toMap().containsKey('household_id'), isFalse);
      expect(vaCasa.toMap()['household_id'], 'h1');
      expect(Voucher.fromMap(vaCasa.toMap()).householdId, 'h1');
      final pessoal = gasto('x', 'Pão', 100);
      expect(pessoal.toMap().containsKey('household_id'), isFalse);
      final daCasa = gasto('y', 'Pão', 100, householdId: 'h1');
      // Editar o gasto não tira ele da casa.
      final editado = daCasa.copyWith(name: 'Pães', amountCents: 300);
      expect(editado.householdId, 'h1');
      expect(editado.toMap()['household_id'], 'h1');
      expect(vaCasa.copyWith(name: 'VA').householdId, 'h1');
    });
  });

  group('quem pagou o que passou do vale da casa', () {
    SpendleData withPayer(String? payer, {String me = 'mae'}) {
      final d = sample();
      return SpendleData(
        userId: me,
        settings: d.settings,
        expenses: d.expenses,
        oneOffs: d.oneOffs,
        vouchers: [vrPessoal, vaCasa.withPayer(now, payer)],
        voucherExpenses: d.voucherExpenses,
        extras: d.extras,
        cards: d.cards,
        households: d.households,
        members: d.members,
        products: d.products,
      );
    }

    test('ninguém sabe quem pagou: aparece para os dois e entra na fatura', () {
      for (final me in ['mae', 'filho']) {
        final p = withPayer(null, me: me).personalSummary(now);
        expect(p.voucherOverflows.single.amountCents, 10000, reason: me);
        expect(p.billTotal, 10000, reason: me);
      }
    });

    test('quem pagou fica com o valor; some da lista da outra pessoa', () {
      final mae = withPayer('mae', me: 'mae').personalSummary(now);
      expect(mae.voucherOverflows.single.voucher!.payerIn(now), 'mae');
      // Pagou no mercado, mas o Pago é ela quem marca (na fatura).
      expect(mae.voucherOverflows.single.voucher!.isPaidIn(now), isFalse);
      expect(mae.billTotal, 10000);
      final filho = withPayer('mae', me: 'filho').personalSummary(now);
      expect(filho.voucherOverflows, isEmpty);
      expect(filho.billTotal, 0);
    });

    test('trocar quem pagou tira o Pago, e cada mês tem o seu', () {
      final pago = vaCasa.withPayer(now, 'mae').togglePaid(now);
      expect(pago.payerIn(now), 'mae');
      expect(pago.isPaidIn(now), isTrue);
      expect(pago.payerIn(now.next), isNull);
      final outro = pago.withPayer(now, 'filho');
      expect(outro.payerIn(now), 'filho');
      expect(outro.isPaidIn(now), isFalse);
      expect(pago.withPayer(now, null).payerIn(now), isNull);
      // A mesma pessoa de novo não muda nada.
      expect(pago.withPayer(now, 'mae').isPaidIn(now), isTrue);
    });

    test('overflow_payer só vai para o banco depois da migração 0028', () {
      expect(vaCasa.toMap().containsKey('overflow_payer'), isFalse);
      final m = vaCasa.withPayer(now, 'mae').toMap();
      expect(m['overflow_payer'], {now.toKey(): 'mae'});
      expect(Voucher.fromMap(m).payerIn(now), 'mae');
      final comColuna = Voucher.fromMap({
        ...vaCasa.toMap(),
        'overflow_payer': {},
      });
      expect(comColuna.toMap()['overflow_payer'], isEmpty);
      // Voltar para "ainda não sei" também precisa chegar ao banco.
      expect(
        Voucher.fromMap(m).withPayer(now, null).toMap()['overflow_payer'],
        isEmpty,
      );
    });
  });

  group('o que passou de cada vale', () {
    MonthSummary of(List<Voucher> vs, List<VoucherExpense> es) =>
        MonthSummary.compute(
          month: now,
          settings: const UserSettings(id: 'u'),
          allExpenses: const [],
          allOneOffs: const [],
          vouchers: vs,
          allVoucherExpenses: es,
        );
    const va = Voucher(id: 'va', name: 'VA', amountCents: 50000);
    const vr = Voucher(id: 'vr', name: 'VR', amountCents: 30000);

    test('cada vale conta sozinho: a sobra de um não cobre o outro', () {
      final s = of(
        [va, vr],
        [
          gasto('a', 'Feira', 54200, voucherId: 'va'),
          gasto('b', 'X', 1000, voucherId: 'vr'),
        ],
      );
      expect(s.voucherOverflows.single.voucher?.id, 'va');
      expect(s.voucherOverflows.single.amountCents, 4200);
      expect(s.voucherOverflow, 4200);
      // Entra na fatura uma vez só, sem virar gasto avulso.
      expect(s.billTotal, 4200);
      expect(s.oneOffs, isEmpty);
    });

    test('some quando os gastos voltam a caber no vale', () {
      final s = of([va], [gasto('a', 'Feira', 50000, voucherId: 'va')]);
      expect(s.voucherOverflows, isEmpty);
      expect(s.voucherOverflow, 0);
    });

    test('gastos sem vale usam o que sobrou e o resto vira uma linha', () {
      final s = of(
        [va],
        [gasto('a', 'Feira', 40000, voucherId: 'va'), gasto('b', 'Bar', 15000)],
      );
      expect(s.voucherOverflows.single.voucher, isNull);
      expect(s.voucherOverflows.single.amountCents, 5000);
      expect(s.billTotal, 5000);
    });
  });

  group('dia em que o vale cai', () {
    const dez = YearMonth(2026, 12);
    test('o mês do vale vai do dia em que cai até a véspera', () {
      expect(
        voucherCycleMonth(DateTime(2026, 12, 3), 5),
        const YearMonth(2026, 11),
      );
      expect(voucherCycleMonth(DateTime(2026, 12, 5), 5), dez);
      expect(voucherCycleMonth(DateTime(2027, 1, 4, 23, 30), 5), dez);
      expect(voucherCycleMonth(DateTime(2026, 12, 3), 1), dez);
      expect(voucherCycleStart(dez, 5), DateTime(2026, 12, 5));
      expect(voucherCycleEnd(dez, 5), DateTime(2027, 1, 4));
      // Dia 31 em fevereiro vira o último dia do mês.
      expect(
        voucherCycleStart(const YearMonth(2027, 2), 31),
        DateTime(2027, 2, 28),
      );
      expect(
        voucherCycleMonth(DateTime(2027, 2, 28), 31),
        const YearMonth(2027, 2),
      );
      expect(
        voucherCycleMonth(DateTime(2027, 3, 30), 31),
        const YearMonth(2027, 2),
      );
    });

    test('cada gasto entra no mês do vale usado', () {
      const va = Voucher(
        id: 'va',
        name: 'VA',
        amountCents: 10000,
        reloadDay: 5,
      );
      VoucherExpense on(String id, DateTime d, {String? v}) => VoucherExpense(
        id: id,
        month: YearMonth.fromDate(d),
        date: d,
        category: 'Mercado',
        name: id,
        amountCents: 3000,
        voucherId: v,
      );
      MonthSummary of(YearMonth m) => MonthSummary.compute(
        month: m,
        settings: const UserSettings(id: 'u'),
        allExpenses: const [],
        allOneOffs: const [],
        vouchers: const [va],
        allVoucherExpenses: [
          on('antes', DateTime(2026, 12, 3), v: 'va'),
          on('depois', DateTime(2026, 12, 20), v: 'va'),
          on('janeiro', DateTime(2027, 1, 2), v: 'va'),
          on('sem vale', DateTime(2026, 12, 3)),
        ],
      );
      expect(of(dez).voucherExpenses.map((e) => e.name), [
        'depois',
        'janeiro',
        'sem vale',
      ]);
      expect(
        of(const YearMonth(2026, 11)).voucherExpenses.single.name,
        'antes',
      );
    });

    test('o dia só vai para o banco depois da migração ou se mudou', () {
      const padrao = Voucher(id: 'a', name: 'VR', amountCents: 0);
      expect(padrao.toMap().containsKey('reload_day'), isFalse);
      expect(padrao.copyWith(reloadDay: 5).toMap()['reload_day'], 5);
      final doBanco = Voucher.fromMap({...padrao.toMap(), 'reload_day': 5});
      expect(doBanco.reloadDay, 5);
      // Voltar para o dia 1 também precisa chegar ao banco.
      expect(doBanco.copyWith(reloadDay: 1).toMap()['reload_day'], 1);

      // Pago do excedente: antes da migração 0017 o vale salva sem a coluna.
      expect(padrao.toMap().containsKey('paid_months'), isFalse);
      const m = YearMonth(2026, 12);
      expect(padrao.togglePaid(m).toMap()['paid_months'], ['2026-12']);
      expect(padrao.togglePaid(m).togglePaid(m).isPaidIn(m), isFalse);
      final comColuna = Voucher.fromMap({...padrao.toMap(), 'paid_months': []});
      expect(comColuna.toMap()['paid_months'], isEmpty);
      expect(comColuna.copyWith(name: 'VA').toMap()['paid_months'], isEmpty);
    });
  });

  group('tela dos vales', () {
    testWidgets('a casa não é um perfil: os vales dela aparecem no pessoal', (
      tester,
    ) async {
      await openWithHouse(tester);
      await tester.tap(profileButton);
      await tester.pumpAndSettle();
      expect(find.text('Pessoal'), findsWidgets);
      expect(find.text('Casa Silva'), findsNothing);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Vales'));
      await tester.pumpAndSettle();
      expect(find.text('Gastos Gerais Relacionados a Vales'), findsOneWidget);
      expect(find.text('Padaria'), findsOneWidget);
      await tester.tap(find.byTooltip('Gerenciar vales'));
      await tester.pumpAndSettle();
      expect(find.text('VR pessoal'), findsOneWidget);
      expect(find.text('VA da casa'), findsOneWidget);
    });

    testWidgets('o gasto que outra pessoa da casa lança aparece na hora', (
      tester,
    ) async {
      final repo = await openWithHouse(tester);
      await tester.tap(find.text('Vales'));
      await tester.pumpAndSettle();
      expect(find.text('Feira'), findsNothing);

      // Ana, no celular dela, lança um gasto no vale da casa.
      await repo.voucherExpenses.upsert(
        gasto(
          'e2',
          'Feira',
          70000,
          voucherId: 'v2',
          householdId: 'h1',
          userId: 'filho',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Feira'), findsOneWidget);
      expect(find.byTooltip('Lançado por Ana'), findsOneWidget);
    });

    testWidgets('vale novo no pessoal continua pessoal', (tester) async {
      final repo = await openWithHouse(tester);
      await tester.tap(find.text('Vales'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Gerenciar vales'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Novo vale'));
      await tester.pumpAndSettle();
      await tester.enterText(field('Ex.: Vale-refeição'), 'VR');
      await tester.tap(find.text('Criar vale'));
      await tester.pumpAndSettle();
      final all = await repo.vouchers.watchAll().first;
      final novo = all.where((v) => v.id != 'v1' && v.id != 'v2').single;
      expect(novo.householdId, isNull);
    });

    testWidgets(
      'gasto num vale da casa fica na casa, e num pessoal, no pessoal',
      (tester) async {
        final repo = await openWithHouse(tester);
        await tester.tap(find.text('Vales'));
        await tester.pumpAndSettle();
        Future<void> add(String name, String voucher) async {
          await tester.tap(find.byTooltip('Adicionar gasto'));
          await tester.pumpAndSettle();
          await tester.enterText(field('Nome'), name);
          await tester.enterText(
            field(formatCents(0)),
            '${formatCents(0)}4550',
          );
          await tester.enterText(field('Tipo *'), 'Mercado');
          await tester.tap(find.text('Vales').first);
          await tester.pumpAndSettle();
          expect(find.text('Sem vale'), findsWidgets);
          await tester.tap(find.text(voucher).last);
          await tester.pumpAndSettle();
          await tester.tap(find.text('Adicionar'));
          await tester.pumpAndSettle();
        }

        await add('Feira', 'VA da casa');
        await add('Lanche', 'VR pessoal');
        final all = await repo.voucherExpenses.watchAll().first;
        final feira = all.singleWhere((e) => e.name == 'Feira');
        expect(feira.voucherId, 'v2');
        expect(feira.householdId, 'h1');
        final lanche = all.singleWhere((e) => e.name == 'Lanche');
        expect(lanche.voucherId, 'v1');
        expect(lanche.householdId, isNull);
      },
    );

    testWidgets('o que passou do vale aparece nos avulsos, numa bolha própria, '
        'e some depois', (tester) async {
      final repo = await openWithHouse(tester);
      // VR pessoal: R\$ 500,00, com R\$ 200,00 já gastos na padaria.
      await repo.voucherExpenses.upsert(
        gasto('e9', 'Feira grande', 54200, voucherId: 'v1'),
      );
      await tester.pumpAndSettle();
      // Nas despesas mensais não aparece: fica só nos avulsos.
      expect(find.text('Excedeu o VR pessoal'), findsNothing);
      await tester.tap(find.text('Gastos Avulsos'));
      await tester.pumpAndSettle();
      expect(find.text('Excedeu o VR pessoal'), findsOneWidget);
      expect(find.text(formatCents(24200)), findsWidgets);
      final row = find.ancestor(
        of: find.text('Excedeu o VR pessoal'),
        matching: find.byType(VoucherOverflowRow),
      );
      expect(
        find.descendant(
          of: row,
          matching: find.widgetWithText(RowBadge, 'Vale'),
        ),
        findsOneWidget,
      );
      final card = tester.widget<RowCard>(
        find.descendant(of: row, matching: find.byType(RowCard)),
      );
      expect(card.tint, SpendleColors.warning);
      expect(await repo.oneOffs.watchAll().first, isEmpty);

      // O círculo marca como pago no mês, e a bolha fica apagada.
      for (final t in SpendleTip.values) {
        await Tutorial.instance.markSeen(t);
      }
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(of: row, matching: find.byType(RoundCheck)),
      );
      await tester.pumpAndSettle();
      final vr = (await repo.vouchers.watchAll().first).firstWhere(
        (v) => v.id == 'v1',
      );
      expect(vr.isPaidIn(YearMonth.now()), isTrue);
      expect(vr.toMap()['paid_months'], [YearMonth.now().toKey()]);
      expect(
        tester
            .widget<RowCard>(
              find.descendant(of: row, matching: find.byType(RowCard)),
            )
            .dimmed,
        isTrue,
      );

      await repo.voucherExpenses.upsert(
        gasto('e9', 'Feira grande', 30000, voucherId: 'v1'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Excedeu o VR pessoal'), findsNothing);
    });

    testWidgets('o que passou do vale da casa: escolher quem pagou, marcar '
        'Pago, e some da lista de quem não pagou', (tester) async {
      final repo = await openWithHouse(tester);
      for (final t in SpendleTip.values) {
        await Tutorial.instance.markSeen(t);
      }
      // Ana lança uma feira que passa R\$ 100,00 do VA da casa.
      await repo.voucherExpenses.upsert(
        gasto(
          'e2',
          'Feira',
          70000,
          voucherId: 'v2',
          householdId: 'h1',
          userId: 'filho',
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Gastos Avulsos'));
      await tester.pumpAndSettle();
      Finder row() => find.ancestor(
        of: find.text('Excedeu o VA da casa'),
        matching: find.byType(VoucherOverflowRow),
      );
      Future<Voucher> va() async => (await repo.vouchers.watchAll().first)
          .firstWhere((v) => v.id == 'v2');
      expect(row(), findsOneWidget);
      expect(
        find.descendant(
          of: row(),
          matching: find.widgetWithText(
            RowBadge,
            'Vale · Casa Silva · quem pagou?',
          ),
        ),
        findsOneWidget,
      );

      // Tocar na linha pergunta quem pagou no mercado.
      await tester.tap(find.text('Excedeu o VA da casa'));
      await tester.pumpAndSettle();
      expect(
        find.text('Quem pagou o que passou do VA da casa?'),
        findsOneWidget,
      );
      expect(find.text('Ana'), findsOneWidget);
      await tester.tap(find.text('Eu'));
      await tester.pumpAndSettle();
      expect((await va()).payerIn(now), 'local');
      expect((await va()).isPaidIn(now), isFalse);
      expect(
        find.descendant(
          of: row(),
          matching: find.widgetWithText(RowBadge, 'Vale · Casa Silva'),
        ),
        findsOneWidget,
      );

      // Paguei a fatura: o círculo Pago.
      await tester.tap(
        find.descendant(of: row(), matching: find.byType(RoundCheck)),
      );
      await tester.pumpAndSettle();
      expect((await va()).isPaidIn(now), isTrue);
      expect(
        tester
            .widget<RowCard>(
              find.descendant(of: row(), matching: find.byType(RowCard)),
            )
            .dimmed,
        isTrue,
      );

      // Na verdade foi a Ana: some daqui.
      await tester.tap(find.text('Excedeu o VA da casa'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ana'));
      await tester.pumpAndSettle();
      expect((await va()).payerIn(now), 'filho');
      expect(find.text('Excedeu o VA da casa'), findsNothing);
    });

    testWidgets('marcar Pago sem saber quem pagou: foi quem marcou', (
      tester,
    ) async {
      final repo = await openWithHouse(tester);
      for (final t in SpendleTip.values) {
        await Tutorial.instance.markSeen(t);
      }
      await repo.voucherExpenses.upsert(
        gasto('e2', 'Feira', 70000, voucherId: 'v2', householdId: 'h1'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Gastos Avulsos'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.ancestor(
            of: find.text('Excedeu o VA da casa'),
            matching: find.byType(VoucherOverflowRow),
          ),
          matching: find.byType(RoundCheck),
        ),
      );
      await tester.pumpAndSettle();
      final va = (await repo.vouchers.watchAll().first).firstWhere(
        (v) => v.id == 'v2',
      );
      expect(va.payerIn(now), 'local');
      expect(va.isPaidIn(now), isTrue);
    });
  });
}
