/// Cálculo dos totais de um mês.
///
/// No protótipo esses números eram lidos de volta dos campos de texto da tela
/// (`findChildren(QLineEdit)`) e recalculados por um timer a cada 250 ms.
/// Aqui eles são uma função pura dos dados, testável e igual em todas as
/// plataformas.
library;

import '../data/models/models.dart';
import 'benefit_payments.dart';
import 'voucher_cycle.dart';
import 'year_month.dart';

/// Parcela de um financiamento num mês.
class FinancingInstallment {
  const FinancingInstallment({
    required this.financing,
    required this.number,
    required this.total,
    required this.amountCents,
    required this.balanceCents,
  });

  final Financing financing;

  /// Número da parcela (1 = primeira) e total de parcelas da tabela.
  final int number;
  final int total;
  final int amountCents;

  /// Saldo devedor depois desta parcela.
  final int balanceCents;

  String get label => '$number/$total';
}

/// Quanto passou do valor de um vale no mês. [voucher] null: gastos sem
/// vale que passaram do que sobrou nos vales.
class VoucherOverflow {
  const VoucherOverflow(this.voucher, this.amountCents);

  final Voucher? voucher;
  final int amountCents;
}

enum BillStatus {
  /// Fatura abaixo de 95% do salário.
  ok,

  /// Fatura em 95% do salário ou mais.
  warning,

  /// Saldo negativo.
  danger,
}

class MonthSummary {
  const MonthSummary({
    required this.month,
    required this.expenses,
    required this.oneOffs,
    required this.voucherExpenses,
    required this.expensesTotal,
    required this.oneOffTotal,
    required this.voucherExpensesTotal,
    required this.voucherBudget,
    required this.voucherOverflow,
    this.voucherOverflows = const [],
    required this.billTotal,
    required this.balance,
    required this.reserveRemaining,
    required this.status,
    required this.extraIncome,
    this.householdShare = 0,
    this.income = 0,
    this.financings = const [],
    this.financingTotal = 0,
    this.benefits = const [],
    this.salaryCut = 0,
    this.emergencySaved = 0,
    this.carryIn = 0,
    this.goalSaved = 0,
    this.reserveIn = 0,
    this.houseExpenses = const [],
    this.houseOneOffs = const [],
  });

  factory MonthSummary.compute({
    required YearMonth month,
    required UserSettings settings,
    required List<Expense> allExpenses,
    required List<OneOffExpense> allOneOffs,
    required List<Voucher> vouchers,
    required List<VoucherExpense> allVoucherExpenses,
    List<ExtraIncome> allExtraIncomes = const [],
    int householdShare = 0,
    int? incomeOverride,
    List<Financing> allFinancings = const [],
    List<BenefitPayment> benefitPayments = const [],
    int emergencySaved = 0,
    int carryIn = 0,
    int goalSaved = 0,
    int reserveIn = 0,
    List<Expense> allHouseExpenses = const [],
    List<OneOffExpense> allHouseOneOffs = const [],
    List<VoucherOverflow> houseVoucherOverflows = const [],
  }) {
    final expenses = allExpenses.where((e) => e.appearsIn(month)).toList();
    final oneOffs = allOneOffs.where((e) => e.month == month).toList();
    // Cada gasto entra no mês do vale usado: um vale que cai no dia 5 tem
    // o mês de 5 até a véspera do dia 5 seguinte. Sem vale: mês do calendário.
    final reloadDays = {for (final v in vouchers) v.id: v.reloadDay};
    final voucherExpenses = allVoucherExpenses
        .where(
          (e) =>
              voucherCycleMonth(e.date, reloadDays[e.voucherId] ?? 1) == month,
        )
        .toList();

    final expensesTotal = _sum(expenses.map((e) => e.amountIn(month)));
    final oneOffTotal = _sum(oneOffs.map((e) => e.amountCents));
    final voucherExpensesTotal = _sum(
      voucherExpenses.map((e) => e.amountCents),
    );
    final voucherBudget = _sum(vouchers.map((v) => v.amountCents));

    final financings = <FinancingInstallment>[];
    for (final f in allFinancings) {
      final plan = f.plan;
      final row = plan.rowFor(month);
      if (row == null) continue;
      financings.add(
        FinancingInstallment(
          financing: f,
          number: row.number,
          total: plan.installmentCount,
          amountCents: row.paymentCents,
          balanceCents: row.balanceCents,
        ),
      );
    }
    final financingTotal = _sum(financings.map((f) => f.amountCents));

    // O que passar do valor de cada vale vai para a fatura (regra do
    // backlog). Cada vale é um cartão à parte: a sobra de um não cobre o
    // que passou de outro. Gastos sem vale (ou de um vale apagado) usam o
    // que sobrou dos vales e só o resto vai para a fatura.
    final overflows = <VoucherOverflow>[];
    var leftover = 0;
    for (final v in vouchers) {
      final spent = _sum(
        voucherExpenses
            .where((e) => e.voucherId == v.id)
            .map((e) => e.amountCents),
      );
      if (spent > v.amountCents) {
        overflows.add(VoucherOverflow(v, spent - v.amountCents));
      } else {
        leftover += v.amountCents - spent;
      }
    }
    final ids = {for (final v in vouchers) v.id};
    final loose = _sum(
      voucherExpenses
          .where((e) => !ids.contains(e.voucherId))
          .map((e) => e.amountCents),
    );
    if (loose > leftover) {
      overflows.add(VoucherOverflow(null, loose - leftover));
    }
    // O que passou dos vales das casas e cabe a esta pessoa (ninguém marcou
    // que pagou, ou foi ela): entra na fatura como o dos vales pessoais.
    overflows.addAll(houseVoucherOverflows);
    final overflow = _sum(overflows.map((o) => o.amountCents));

    final extra = allExtraIncomes
        .where((e) => e.month == month)
        .fold<int>(0, (a, e) => a + e.amountCents);

    // Férias e 13º que caem neste mês entram na renda.
    final benefits = benefitPayments.where((p) => p.month == month).toList();
    final benefitTotal = _sum(benefits.map((p) => p.cents));
    // Dias de descanso pagos nas férias saem do salário do mês (estimativa
    // proporcional ao salário líquido informado).
    final cutDays = salaryDaysCutIn(benefits, month);
    final salaryCut = (settings.salaryCents * cutDays / 30).round();

    final billTotal = expensesTotal + oneOffTotal + overflow + financingTotal;
    final income =
        incomeOverride ??
        settings.salaryCents - salaryCut + extra + benefitTotal;
    // O que foi para a reserva de emergência no mês sai do Saldo (e o que
    // foi usado dela volta), e o mesmo vale para as metas. O que sobrou do
    // mês anterior entra no Saldo, mas não na renda: a renda continua sendo
    // o que o mês recebe. A reserva da volta das férias também: ela veio
    // nas férias (renda do mês do pagamento) e entra no Saldo da volta.
    final balance =
        income -
        billTotal -
        householdShare -
        emergencySaved -
        goalSaved +
        carryIn +
        reserveIn;

    // A reserva das férias conta para o aviso da fatura: ela foi guardada
    // justamente para as contas do mês da volta.
    final available = income + reserveIn;
    final BillStatus status;
    if (balance < 0) {
      status = BillStatus.danger;
    } else if (available > 0 && billTotal * 100 >= available * 95) {
      status = BillStatus.warning;
    } else {
      status = BillStatus.ok;
    }

    return MonthSummary(
      month: month,
      expenses: expenses,
      oneOffs: oneOffs,
      voucherExpenses: voucherExpenses,
      expensesTotal: expensesTotal,
      oneOffTotal: oneOffTotal,
      voucherExpensesTotal: voucherExpensesTotal,
      voucherBudget: voucherBudget,
      voucherOverflow: overflow,
      voucherOverflows: overflows,
      billTotal: billTotal,
      balance: balance,
      // Sem reserva preenchida não há o que descontar: a Reserva Livre fica
      // em zero, e não negativa com o total dos avulsos.
      reserveRemaining: settings.reserveCents > 0
          ? settings.reserveCents - oneOffTotal
          : 0,
      status: status,
      extraIncome: extra,
      householdShare: householdShare,
      income: income,
      financings: financings,
      financingTotal: financingTotal,
      benefits: benefits,
      salaryCut: incomeOverride == null ? salaryCut : 0,
      emergencySaved: emergencySaved,
      carryIn: carryIn,
      goalSaved: goalSaved,
      reserveIn: reserveIn,
      houseExpenses: allHouseExpenses.where((e) => e.appearsIn(month)).toList(),
      houseOneOffs: allHouseOneOffs.where((e) => e.month == month).toList(),
    );
  }

  /// Despesas mensais das casas que aparecem na lista pessoal, como bolhas.
  /// Só para mostrar: não entram em [billTotal] (o que a pessoa paga nas
  /// casas já está em [householdShare]).
  final List<Expense> houseExpenses;

  /// Gastos avulsos das casas que aparecem na lista pessoal (ver
  /// [houseExpenses]).
  final List<OneOffExpense> houseOneOffs;

  final YearMonth month;
  final List<Expense> expenses;
  final List<OneOffExpense> oneOffs;
  final List<VoucherExpense> voucherExpenses;

  /// Parcelas de financiamento que caem neste mês.
  final List<FinancingInstallment> financings;

  final int expensesTotal;
  final int oneOffTotal;
  final int voucherExpensesTotal;
  final int voucherBudget;
  final int voucherOverflow;

  /// O que passou de cada vale no mês (a soma é [voucherOverflow]). Aparece
  /// como linha só de leitura nos gastos avulsos; não é um gasto salvo. No
  /// pessoal entram também os vales das casas que ainda não têm quem pagou
  /// ou que a própria pessoa pagou.
  final List<VoucherOverflow> voucherOverflows;

  /// Soma das parcelas de financiamento do mês.
  final int financingTotal;

  /// Despesas mensais + avulsos + excedente dos vales + financiamentos.
  final int billTotal;

  /// Salário + receita extra - fatura - parte nas casas - o que foi para a
  /// reserva de emergência no mês + o que sobrou do mês anterior.
  final int balance;

  /// O que sobrou do mês anterior e entra neste (ver `month_carry.dart`).
  /// Negativo quando o mês anterior fechou no vermelho e o que faltou passa
  /// adiante. Já somado ao [balance]; fora da [income].
  final int carryIn;

  /// O que a pessoa guardou nas metas no mês, menos o que retirou delas
  /// (negativo quando retirou mais). Já descontado do [balance].
  final int goalSaved;

  /// Reserva da volta das férias que entra neste mês: o que a pessoa
  /// guardou na meta ligada às férias antes da volta (ver
  /// `return_reserve.dart`). Já somada ao [balance]; fora da [income].
  final int reserveIn;

  /// O Saldo só deste mês, sem o que veio do anterior.
  int get monthBalance => balance - carryIn;

  /// O que o mês cobre sozinho: o Saldo sem o que veio do anterior e sem a
  /// reserva das férias. Negativo é quanto o mês precisa de reserva.
  int get ownBalance => balance - carryIn - reserveIn;

  /// Quanto o usuário paga nas casas compartilhadas neste mês.
  final int householdShare;

  /// Renda considerada (salário + extra, ou renda da casa).
  final int income;

  /// Tudo o que saiu no mês: fatura + parte nas casas.
  int get spentTotal => billTotal + householdShare;

  /// Reserva - avulsos. Zero quando a reserva não foi preenchida.
  final int reserveRemaining;
  final BillStatus status;

  /// Receita extra do mês (somada ao salário no saldo).
  final int extraIncome;

  /// Férias e parcelas do 13º que caem no mês (líquidas).
  final List<BenefitPayment> benefits;

  /// Soma de [benefits] (somada ao salário no saldo).
  int get benefitIncome => _sum(benefits.map((p) => p.cents));

  /// Quanto o salário do mês vem menor porque dias dele já vieram nas
  /// férias (descontado da renda).
  final int salaryCut;

  /// O que entrou na reserva de emergência no mês, menos o que saiu dela
  /// (negativo quando usou mais do que guardou). Já descontado do [balance].
  final int emergencySaved;

  /// Saldo dos vales no mês (pode ser negativo).
  int get voucherRemaining => voucherBudget - voucherExpensesTotal;

  /// Gastos com vale agrupados por tipo, com total de cada grupo.
  Map<String, int> get voucherTotalsByCategory {
    final result = <String, int>{};
    for (final e in voucherExpenses) {
      result.update(
        e.category,
        (v) => v + e.amountCents,
        ifAbsent: () => e.amountCents,
      );
    }
    return result;
  }

  static int _sum(Iterable<int> values) => values.fold(0, (a, b) => a + b);
}
