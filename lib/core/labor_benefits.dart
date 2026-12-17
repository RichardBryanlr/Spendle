/// Contas das férias e do 13º salário (CLT), com os descontos de INSS e
/// Imposto de Renda que valem para o ano.
///
/// Tudo em centavos e sem interface, para ser testado sozinho. São
/// estimativas: a folha de pagamento da empresa pode juntar o INSS das
/// férias com o salário do mês, arredondar diferente ou ter adicionais que o
/// app não conhece.
///
/// Fontes das tabelas de 2026:
/// * INSS: Portaria Interministerial MPS/MF nº 13, de 9 de janeiro de 2026.
/// * IRRF: tabela progressiva mensal de 2026 publicada pela Receita Federal,
///   dedução por dependente, desconto simplificado mensal e a redução da
///   Lei nº 15.270, de 26 de novembro de 2025 (art. 3º-A da Lei 9.250), que
///   também vale no 13º (§ 3º).
library;

import 'year_month.dart';

/// Uma faixa de tabela progressiva. [upToCents] null = sem limite.
class TaxBracket {
  const TaxBracket(
    this.upToCents,
    this.ratePermille, [
    this.deductionCents = 0,
  ]);

  final int? upToCents;

  /// Alíquota em milésimos (7,5% = 75).
  final int ratePermille;

  /// Parcela a deduzir (só na tabela do IR).
  final int deductionCents;
}

/// Tabelas de INSS e IRRF de um ano.
class PayrollTables {
  const PayrollTables({
    required this.year,
    required this.inss,
    required this.irrf,
    required this.dependentCents,
    required this.simplifiedCents,
    required this.reductionFullUpToCents,
    required this.reductionMaxCents,
    required this.reductionEndCents,
    required this.reductionConstantCents,
    required this.reductionFactor,
  });

  final int year;

  /// Faixas do INSS do empregado. A última faixa termina no teto.
  final List<TaxBracket> inss;

  /// Tabela progressiva mensal do IR.
  final List<TaxBracket> irrf;

  /// Dedução por dependente, por mês.
  final int dependentCents;

  /// Desconto simplificado mensal (usado quando é maior que INSS +
  /// dependentes).
  final int simplifiedCents;

  /// Redução da Lei 15.270: até [reductionFullUpToCents] de renda o imposto
  /// zera (redução de até [reductionMaxCents]); entre esse valor e
  /// [reductionEndCents], redução = [reductionConstantCents] -
  /// [reductionFactor] × renda; acima, nenhuma.
  final int reductionFullUpToCents;
  final int reductionMaxCents;
  final int reductionEndCents;
  final int reductionConstantCents;
  final double reductionFactor;

  /// Teto do salário de contribuição do INSS.
  int get inssCeilingCents => inss.last.upToCents!;

  /// Tabelas conhecidas. Para um ano sem tabela, usa a mais nova
  /// (ver [isExactFor]).
  static const List<PayrollTables> known = [y2026];

  static PayrollTables forYear(int year) {
    final sorted = [...known]..sort((a, b) => a.year.compareTo(b.year));
    return sorted.lastWhere((t) => t.year <= year, orElse: () => sorted.first);
  }

  /// true quando a tabela é a oficial do ano pedido.
  bool isExactFor(int year) => this.year == year;

  static const y2026 = PayrollTables(
    year: 2026,
    inss: [
      TaxBracket(162100, 75),
      TaxBracket(290284, 90),
      TaxBracket(435427, 120),
      TaxBracket(847555, 140),
    ],
    irrf: [
      TaxBracket(242880, 0),
      TaxBracket(282665, 75, 18216),
      TaxBracket(375105, 150, 39416),
      TaxBracket(466468, 225, 67549),
      TaxBracket(null, 275, 90873),
    ],
    dependentCents: 18959,
    simplifiedCents: 60720,
    reductionFullUpToCents: 500000,
    reductionMaxCents: 31289,
    reductionEndCents: 735000,
    reductionConstantCents: 97862,
    reductionFactor: 0.133145,
  );

  /// Contribuição do empregado ao INSS sobre [grossCents] (progressiva, até
  /// o teto). Cada faixa é cortada no centavo, como fazem as folhas de
  /// pagamento.
  int inssOf(int grossCents) {
    if (grossCents <= 0) return 0;
    var lower = 0;
    var total = 0;
    for (final b in inss) {
      final upper = b.upToCents!;
      if (grossCents <= lower) break;
      final slice = (grossCents < upper ? grossCents : upper) - lower;
      total += slice * b.ratePermille ~/ 1000;
      lower = upper;
    }
    return total;
  }

  /// Imposto de Renda retido sobre um rendimento tributado sozinho (13º,
  /// férias) ou sobre o salário do mês.
  ///
  /// [taxableCents] é o rendimento bruto tributável; [inssCents] o INSS
  /// descontado dele. Usa o que for maior: INSS + dependentes ou o desconto
  /// simplificado. Aplica a redução da Lei 15.270 sobre o bruto.
  IncomeTax incomeTaxOf({
    required int taxableCents,
    int inssCents = 0,
    int dependents = 0,
  }) {
    if (taxableCents <= 0) {
      return const IncomeTax(baseCents: 0, tableCents: 0, reductionCents: 0);
    }
    final legal = inssCents + dependents * dependentCents;
    final deductions = legal > simplifiedCents ? legal : simplifiedCents;
    final base = taxableCents - deductions;
    var table = 0;
    if (base > 0) {
      final b = irrf.firstWhere(
        (b) => b.upToCents == null || base <= b.upToCents!,
      );
      table = ((base * b.ratePermille) / 1000).round() - b.deductionCents;
      if (table < 0) table = 0;
    }
    int reduction;
    if (taxableCents <= reductionFullUpToCents) {
      // "redução de até R$ 312,89, de modo que o imposto devido seja zero"
      reduction = table < reductionMaxCents ? table : reductionMaxCents;
    } else if (taxableCents <= reductionEndCents) {
      reduction =
          reductionConstantCents - (taxableCents * reductionFactor).round();
      if (reduction < 0) reduction = 0;
    } else {
      reduction = 0;
    }
    if (reduction > table) reduction = table;
    return IncomeTax(
      baseCents: base < 0 ? 0 : base,
      tableCents: table,
      reductionCents: reduction,
    );
  }
}

/// Resultado do IR: base de cálculo, imposto pela tabela, redução da Lei
/// 15.270 e o que sobra para pagar.
class IncomeTax {
  const IncomeTax({
    required this.baseCents,
    required this.tableCents,
    required this.reductionCents,
  });

  final int baseCents;
  final int tableCents;
  final int reductionCents;

  int get dueCents => tableCents - reductionCents;
}

/// Data em que um período de férias é pago: até 2 dias antes do início
/// (CLT, art. 145).
DateTime vacationPaymentDate(DateTime start) =>
    DateTime(start.year, start.month, start.day - 2);

/// A partir de quando a pessoa admitida em [admission] pode tirar as
/// primeiras férias (fim do primeiro período aquisitivo de 12 meses).
DateTime firstVacationRight(DateTime admission) =>
    DateTime(admission.year + 1, admission.month, admission.day);

/// Meses que contam para o 13º de [year] para quem entrou em [admission]
/// (e saiu em [leaving], se saiu): conta o mês em que trabalhou 15 dias ou
/// mais.
int monthsFor13th(DateTime admission, int year, {DateTime? leaving}) {
  var count = 0;
  for (var m = 1; m <= 12; m++) {
    final first = DateTime(year, m, 1);
    final last = DateTime(year, m + 1, 0);
    final from = admission.isAfter(first) ? admission : first;
    final to = leaving != null && leaving.isBefore(last) ? leaving : last;
    if (to.isBefore(from)) continue;
    final days =
        DateTime(
          to.year,
          to.month,
          to.day,
        ).difference(DateTime(from.year, from.month, from.day)).inDays +
        1;
    if (days >= 15) count++;
  }
  return count;
}

/// Dias de descanso de cada mês nas férias que começam em [start] (no
/// máximo 30 por mês). O salário desses meses vem menor, porque esses dias
/// são pagos junto das férias.
Map<YearMonth, int> vacationDaysByMonth(DateTime start, int days) {
  final result = <YearMonth, int>{};
  final first = DateTime(start.year, start.month, start.day);
  for (var i = 0; i < days; i++) {
    final day = DateTime(first.year, first.month, first.day + i);
    final m = YearMonth.fromDate(day);
    final n = (result[m] ?? 0) + 1;
    result[m] = n > 30 ? 30 : n;
  }
  return result;
}

/// Conta das férias de um período.
class VacationCalc {
  VacationCalc._({
    required this.year,
    required this.tables,
    required this.start,
    required this.days,
    required this.paymentDate,
    required this.vacationCents,
    required this.thirdCents,
    required this.soldCents,
    required this.soldThirdCents,
    required this.inssCents,
    required this.tax,
    required this.advance13thCents,
  });

  /// Calcula as férias.
  ///
  /// [monthlyCents] é o salário bruto; [variableAvgCents] a média de horas
  /// extras, comissões e adicionais que entram nas férias. [days] são os
  /// dias de descanso e [soldDays] os vendidos (abono pecuniário, até 1/3 do
  /// período). [advance13th] = metade do salário como adiantamento do 13º,
  /// pago junto (quando pedido).
  factory VacationCalc.compute({
    required int monthlyCents,
    int variableAvgCents = 0,
    required DateTime start,
    int days = 30,
    int soldDays = 0,
    int dependents = 0,
    bool advance13th = false,
  }) {
    final base = monthlyCents + variableAvgCents;
    final paid = vacationPaymentDate(start);
    final tables = PayrollTables.forYear(paid.year);
    final vacation = (base * days / 30).round();
    final third = (vacation / 3).round();
    final sold = (base * soldDays / 30).round();
    final soldThird = (sold / 3).round();
    // Abono pecuniário e seu 1/3 não pagam INSS nem IR.
    final inss = tables.inssOf(vacation + third);
    final tax = tables.incomeTaxOf(
      taxableCents: vacation + third,
      inssCents: inss,
      dependents: dependents,
    );
    return VacationCalc._(
      year: paid.year,
      tables: tables,
      start: start,
      days: days,
      paymentDate: paid,
      vacationCents: vacation,
      thirdCents: third,
      soldCents: sold,
      soldThirdCents: soldThird,
      inssCents: inss,
      tax: tax,
      advance13thCents: advance13th ? (monthlyCents / 2).round() : 0,
    );
  }

  final int year;
  final PayrollTables tables;
  final DateTime start;

  /// Dias de descanso (sem os vendidos).
  final int days;
  final DateTime paymentDate;
  final int vacationCents;

  /// 1/3 constitucional sobre os dias de descanso.
  final int thirdCents;

  /// Abono pecuniário (dias vendidos) e o 1/3 sobre ele.
  final int soldCents;
  final int soldThirdCents;
  final int inssCents;
  final IncomeTax tax;

  /// Adiantamento do 13º pago junto (sem desconto; o desconto vem na 2ª
  /// parcela).
  final int advance13thCents;

  YearMonth get paymentMonth => YearMonth.fromDate(paymentDate);

  /// Dias de salário de cada mês que já vieram nas férias.
  Map<YearMonth, int> get daysByMonth => vacationDaysByMonth(start, days);

  int get grossCents => vacationCents + thirdCents + soldCents + soldThirdCents;

  int get irrfCents => tax.dueCents;

  /// O que cai na conta: férias + 1/3 + abono - INSS - IR + adiantamento.
  int get netCents => grossCents - inssCents - irrfCents + advance13thCents;

  /// Líquido só dos dias de descanso (sem o 1/3, o abono e o adiantamento):
  /// o INSS e o IR são divididos entre férias e 1/3 na proporção de cada um.
  int get restDaysNetCents {
    final taxed = vacationCents + thirdCents;
    if (taxed <= 0) return 0;
    final taxes = inssCents + irrfCents;
    final v = vacationCents - (taxes * vacationCents / taxed).round();
    return v < 0 ? 0 : v;
  }

  /// Quanto guardar das férias para os meses depois do pagamento.
  ///
  /// As férias são pagas antes e já trazem os dias de descanso dos meses
  /// seguintes; por isso o salário desses meses vem menor. Guardando a parte
  /// das férias que é desses meses, cada um fica parecido com um mês normal.
  ///
  /// [netSalaryCents] é o salário líquido de um mês normal (o que o app usa
  /// para tirar os dias do salário); sem ele, usa o líquido dos próprios dias
  /// de férias.
  VacationReserve reserve({int netSalaryCents = 0}) {
    final paid = paymentMonth;
    final byMonth = <YearMonth, int>{};
    final daysAfter = <YearMonth, int>{};
    final perRestDay = days <= 0 ? 0.0 : restDaysNetCents / days;
    for (final MapEntry(key: m, value: d) in daysByMonth.entries) {
      if (!m.isAfter(paid)) continue;
      daysAfter[m] = d;
      byMonth[m] = netSalaryCents > 0
          ? (netSalaryCents * d / 30).round()
          : (perRestDay * d).round();
    }
    var total = byMonth.values.fold(0, (s, v) => s + v);
    // Nunca mais do que as férias pagaram (sem o adiantamento do 13º).
    final received = netCents - advance13thCents;
    if (total > received) total = received < 0 ? 0 : received;
    return VacationReserve(
      cents: total,
      byMonth: byMonth,
      daysByMonth: daysAfter,
    );
  }
}

/// Sugestão de quanto guardar das férias (ver [VacationCalc.reserve]).
class VacationReserve {
  const VacationReserve({
    required this.cents,
    required this.byMonth,
    required this.daysByMonth,
  });

  /// Total a guardar.
  final int cents;

  /// Quanto de [cents] é de cada mês depois do pagamento.
  final Map<YearMonth, int> byMonth;

  /// Dias de descanso de cada um desses meses (o salário vem com esses dias
  /// a menos).
  final Map<YearMonth, int> daysByMonth;

  /// false quando as férias caem todas no mês do pagamento: nada a guardar.
  bool get needed => cents > 0;

  /// Meses que pedem a reserva, em ordem.
  List<YearMonth> get months => byMonth.keys.toList()..sort();

  /// Dias a menos no salário, somando os meses.
  int get days => daysByMonth.values.fold(0, (s, d) => s + d);
}

/// Conta do 13º de um ano.
class ThirteenthCalc {
  ThirteenthCalc._({
    required this.year,
    required this.tables,
    required this.months,
    required this.grossCents,
    required this.firstCents,
    required this.firstMonth,
    required this.firstWithVacation,
    required this.inssCents,
    required this.tax,
    required this.secondPaidCents,
  });

  /// [months] = meses que contam (1 a 12). [advancePaidCents] = adiantamento
  /// já pago junto com as férias em [advanceMonth]; sem ele, a 1ª parcela é
  /// [firstPaidCents] (o valor recebido, se informado) ou metade do 13º, e
  /// cai em novembro (paga até 30/11). [secondPaidCents] é a 2ª parcela que
  /// a pessoa realmente recebeu (do holerite); com ela, a 2ª parcela usa esse
  /// valor em vez da conta.
  factory ThirteenthCalc.compute({
    required int monthlyCents,
    int variableAvgCents = 0,
    required int year,
    int months = 12,
    int dependents = 0,
    int? advancePaidCents,
    YearMonth? advanceMonth,
    int? firstPaidCents,
    int? secondPaidCents,
  }) {
    final m = months < 0 ? 0 : (months > 12 ? 12 : months);
    final tables = PayrollTables.forYear(year);
    final gross = ((monthlyCents + variableAvgCents) * m / 12).round();
    final withVacation = advancePaidCents != null;
    // A 1ª parcela legal é metade do salário do mês anterior, então pode
    // diferir da metade do 13º quando o salário mudou; [firstPaidCents] é o
    // valor que a pessoa realmente recebeu.
    var first = advancePaidCents ?? firstPaidCents ?? (gross / 2).round();
    if (first > gross) first = gross;
    // INSS e IR do 13º são calculados sobre o valor cheio, em separado do
    // salário, e descontados na 2ª parcela.
    final inss = tables.inssOf(gross);
    final tax = tables.incomeTaxOf(
      taxableCents: gross,
      inssCents: inss,
      dependents: dependents,
    );
    return ThirteenthCalc._(
      year: year,
      tables: tables,
      months: m,
      grossCents: gross,
      firstCents: first,
      firstMonth: withVacation && advanceMonth != null
          ? advanceMonth
          : YearMonth(year, 11),
      firstWithVacation: withVacation,
      inssCents: inss,
      tax: tax,
      secondPaidCents: secondPaidCents != null && secondPaidCents > 0
          ? secondPaidCents
          : null,
    );
  }

  final int year;
  final PayrollTables tables;
  final int months;
  final int grossCents;

  /// 1ª parcela (adiantamento, sem desconto).
  final int firstCents;
  final YearMonth firstMonth;

  /// A 1ª parcela veio junto das férias.
  final bool firstWithVacation;
  final int inssCents;
  final IncomeTax tax;

  int get irrfCents => tax.dueCents;

  /// 2ª parcela informada pela pessoa (o que caiu de verdade), ou null.
  final int? secondPaidCents;

  /// A 2ª parcela é a que a pessoa informou, não a da conta.
  bool get secondInformed => secondPaidCents != null;

  /// 2ª parcela pela conta: o resto do 13º menos INSS e IR.
  int get calculatedSecondCents {
    final v = grossCents - firstCents - inssCents - irrfCents;
    return v < 0 ? 0 : v;
  }

  /// 2ª parcela (paga até 20/12): a informada ou, sem ela, a da conta.
  int get secondCents => secondPaidCents ?? calculatedSecondCents;

  YearMonth get secondMonth => YearMonth(year, 12);

  int get netCents => firstCents + secondCents;
}
