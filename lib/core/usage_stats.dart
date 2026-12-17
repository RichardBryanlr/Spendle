/// Estatísticas de uso: um resumo do mês em faixas, sem nomes nem valores
/// exatos, para ajustar as contas do Spendle com o que acontece de verdade.
///
/// Cada grupo do resumo existe para calibrar uma regra do app:
/// - Salário: as tabelas de INSS e IR que o app usa no 13º e nas férias
///   (o líquido que a pessoa informa perto do que o app calcula pelo bruto).
/// - O mês: o aviso de mês apertado (95% do salário) e o peso de cada tipo
///   de gasto, que as sugestões usam.
/// - Reserva de emergência: a sugestão de guardar metade da sobra ou 10% do
///   salário e a meta de 6 meses de contas.
/// - Sugestões: quando cada uma aparece, com que força, e se a pessoa
///   dispensa ou silencia.
/// - Vales: a conta dos vales e o que passa do valor.
/// - Financiamentos: Price e SAC, juros, prazo e amortizar antes.
/// - 13º e férias: a 1ª parcela do 13º e a conta das férias.
///
/// Hoje o resumo só é calculado neste aparelho e mostrado em Ajustes >
/// Ajudar a melhorar o Spendle. Nada é enviado. Quando o envio existir, ele
/// vai mandar exatamente o [MonthStats.toJson] daqui, e só de quem ligou a
/// chave.
///
/// Regras do resumo:
/// - Valores viram faixas ([incomeBand], [percentBand], [weightBand],
///   [countBand], [diffBand]).
/// - Nenhum nome de gasto, loja, cartão, casa, meta, financiamento ou
///   pessoa entra. Os nomes só são lidos aqui para separar delivery e
///   assinaturas, com as mesmas listas de palavras das sugestões.
/// - Sem conta, e-mail ou data exata: só o mês.
///
/// É uma função pura, testável, sem acesso ao banco.
library;

import 'dart:math' as math;

import '../data/models/models.dart';
import 'emergency.dart';
import 'financing.dart';
import 'i18n.dart';
import 'labor_benefits.dart';
import 'month_summary.dart';
import 'suggestions.dart';
import 'year_month.dart';

/// Muda quando o que vai no resumo mudar, para os números de versões
/// diferentes não se misturarem.
const monthStatsVersion = 2;

/// Faixas de renda do mês, em reais inteiros: (código, até quanto).
/// A última não tem teto.
const incomeBands = <(String, int?)>[
  ('ate_2mil', 2000),
  ('2mil_4mil', 4000),
  ('4mil_7mil', 7000),
  ('7mil_12mil', 12000),
  ('12mil_20mil', 20000),
  ('mais_20mil', null),
];

/// Código da faixa de renda. 'sem_renda' quando não há renda no mês.
String incomeBand(int cents) {
  if (cents <= 0) return 'sem_renda';
  for (final (code, top) in incomeBands) {
    if (top == null || cents <= top * 100) return code;
  }
  return incomeBands.last.$1;
}

/// Início da faixa de [part] sobre [whole], em pontos percentuais de [step]
/// em [step]: 0 a 4,9% vira 0, 30 a 34,9% vira 30. Fica entre [min] e
/// [max]. Null quando não há [whole] para comparar.
int? percentBand(
  int part,
  int whole, {
  int step = 5,
  int min = 0,
  int max = 100,
}) {
  if (whole <= 0) return null;
  final pct = part * 100 / whole;
  final band = (pct / step).floor() * step;
  return band.clamp(min, max);
}

/// Faixa de [part] sobre [whole] como texto: 'nada' quando [part] é zero,
/// '30-35' para 30 a 34,9% (passo [step]) e '100+' a partir de [max]. Null
/// quando não há [whole] para comparar.
String? weightBand(int part, int whole, {int step = 5, int max = 100}) {
  if (whole <= 0) return null;
  if (part <= 0) return 'nada';
  final start = percentBand(part, whole, step: step, max: max)!;
  return start >= max ? '$max+' : '$start-${start + step}';
}

/// Faixas de quantidade: 0, 1 a 5, 6 a 10, 11 a 20, 21 ou mais. Devolve o
/// começo da faixa.
const countBands = [0, 1, 6, 11, 21];

int countBand(int n) => countBands.lastWhere((start) => n >= start);

/// Quanto um valor que a pessoa informou fica perto do que o app calcula:
/// 'igual' (até 2% de diferença), 'menor_2_10', 'menor_10+', 'maior_2_10'
/// ou 'maior_10+'. Null quando falta um dos dois.
String? diffBand({required int informedCents, required int computedCents}) {
  if (informedCents <= 0 || computedCents <= 0) return null;
  final diff = (informedCents - computedCents) / computedCents;
  if (diff.abs() <= 0.02) return 'igual';
  final side = diff < 0 ? 'menor' : 'maior';
  return diff.abs() <= 0.10 ? '${side}_2_10' : '${side}_10+';
}

/// Situação do mês, como na tela inicial.
String _statusCode(BillStatus s) => switch (s) {
  BillStatus.ok => 'tranquilo',
  BillStatus.warning => 'apertado',
  BillStatus.danger => 'negativo',
};

/// Quanto a pessoa guardou na reserva perto do que o app sugeriu.
enum ReserveFit {
  /// O app não tinha o que sugerir (sem sobra e sem salário).
  noSuggestion('sem_sugestao'),

  /// Não guardou nada (ou usou a reserva).
  none('nao_guardou'),

  /// Guardou menos da metade da sugestão.
  below('abaixo'),

  /// Guardou de metade a uma vez e meia a sugestão.
  near('perto'),

  /// Guardou mais de uma vez e meia a sugestão.
  above('acima');

  const ReserveFit(this.code);

  final String code;
}

ReserveFit reserveFit({required int suggestedCents, required int savedCents}) {
  if (suggestedCents <= 0) return ReserveFit.noSuggestion;
  if (savedCents <= 0) return ReserveFit.none;
  final ratio = savedCents / suggestedCents;
  if (ratio < 0.5) return ReserveFit.below;
  if (ratio <= 1.5) return ReserveFit.near;
  return ReserveFit.above;
}

String _basisCode(MonthlySaveBasis b) => switch (b) {
  MonthlySaveBasis.leftover => 'sobra',
  MonthlySaveBasis.salary => 'salario',
  MonthlySaveBasis.noLeftover => 'sem_sobra',
  MonthlySaveBasis.done => 'meta_cumprida',
  MonthlySaveBasis.none => 'sem_base',
};

/// Meses de contas que [cents] paga, em faixas: 'nada', 'menos_1', '1_3',
/// '3_6', '6_12' ou '12_mais'. Null quando não há contas para comparar.
String? monthsBand(int cents, int monthlyCostsCents) {
  if (monthlyCostsCents <= 0) return null;
  if (cents <= 0) return 'nada';
  final months = cents / monthlyCostsCents;
  if (months < 1) return 'menos_1';
  if (months < 3) return '1_3';
  if (months < 6) return '3_6';
  if (months < 12) return '6_12';
  return '12_mais';
}

/// Faixas de juros ao ano (taxa equivalente), em %: (código, até quanto).
const rateBands = <(String, double?)>[
  ('ate_8', 8),
  ('8_10', 10),
  ('10_12', 12),
  ('12_16', 16),
  ('16_25', 25),
  ('25_40', 40),
  ('mais_40', null),
];

/// Código da faixa de juros ao ano de um financiamento.
String rateBand(double percent, RatePeriod period) {
  final yearly = (math.pow(1 + monthlyRate(percent, period), 12) - 1) * 100;
  for (final (code, top) in rateBands) {
    if (top == null || yearly <= top + 1e-9) return code;
  }
  return rateBands.last.$1;
}

/// Faixas de prazo, em anos: (código, até quantos meses).
const termBands = <(String, int?)>[
  ('ate_2', 24),
  ('2_5', 60),
  ('5_10', 120),
  ('10_20', 240),
  ('20_35', 420),
  ('mais_35', null),
];

String termBand(int months) {
  for (final (code, top) in termBands) {
    if (top == null || months <= top) return code;
  }
  return termBands.last.$1;
}

/// Um financiamento que teve parcela no mês, sem nome nem valores.
class FinancingStats {
  const FinancingStats({
    required this.system,
    required this.rate,
    required this.term,
    required this.extra,
    required this.weight,
  });

  /// 'price' ou 'sac'.
  final String system;

  /// [rateBand] e [termBand].
  final String rate;
  final String term;

  /// Amortizações extras até o mês: 'nenhuma', 'prazo', 'parcela' ou
  /// 'os_dois' (o modo que a pessoa escolheu).
  final String extra;

  /// A parcela do mês sobre a renda ([weightBand]).
  final String? weight;

  Map<String, Object?> toJson() => {
    'sistema': system,
    'juros_ao_ano': rate,
    'prazo_anos': term,
    'amortizacao_extra': extra,
    'parcela_na_renda': weight,
  };
}

/// Como um tipo de sugestão foi no mês.
class SuggestionStats {
  const SuggestionStats({
    required this.shown,
    required this.dismissed,
    required this.muted,
  });

  /// Com que força o app geraria a sugestão no fim do mês: 'nao', 'fraca',
  /// 'media' ou 'forte' (antes do filtro do nível).
  final String shown;

  /// Quantas desse tipo a pessoa dispensou no mês.
  final int dismissed;

  /// O tipo está silenciado nos Ajustes.
  final bool muted;

  Map<String, Object?> toJson() => {
    'gerada': shown,
    'dispensadas': dismissed,
    'silenciada': muted,
  };
}

String _strengthCode(SuggestionStrength? s) => switch (s) {
  null => 'nao',
  SuggestionStrength.weak => 'fraca',
  SuggestionStrength.medium => 'media',
  SuggestionStrength.strong => 'forte',
};

/// O resumo de um mês. Todos os números são faixas.
class MonthStats {
  const MonthStats({
    required this.month,
    required this.currency,
    required this.income,
    required this.netVsGross,
    required this.spent,
    required this.leftover,
    required this.status,
    required this.fixed,
    required this.installments,
    required this.financing,
    required this.oneOffs,
    required this.delivery,
    required this.subscriptions,
    required this.households,
    required this.monthlyCount,
    required this.oneOffCount,
    required this.reserveBasis,
    required this.reserveFit,
    required this.leftoverBefore,
    required this.savedShare,
    required this.usedReserve,
    required this.reserveGoal,
    required this.reserveCoverage,
    required this.suggestionLevel,
    required this.suggestions,
    required this.voucherCount,
    required this.voucherShare,
    required this.voucherUse,
    required this.voucherOver,
    required this.financings,
    required this.thirteenth,
    required this.thirteenthFirst,
    required this.vacation,
    required this.vacationDays,
    required this.vacationSold,
    required this.vacationAdvance,
  });

  final YearMonth month;

  /// Código da moeda escolhida no aparelho (as faixas usam o número como
  /// está, sem converter).
  final String currency;

  // Salário ----------------------------------------------------------------

  /// Código da faixa de renda ([incomeBand]).
  final String income;

  /// O líquido informado perto do que o app calcula pelo bruto, com INSS e
  /// IR ([diffBand]). Null sem bruto ou sem líquido.
  final String? netVsGross;

  // O mês --------------------------------------------------------------------

  /// Tudo que saiu sobre a renda ([weightBand] de 5% em 5% até 150).
  final String? spent;

  /// O que sobrou sobre a renda, de 10% em 10%, entre -100 e 100.
  final int? leftover;

  /// 'tranquilo', 'apertado' ou 'negativo'.
  final String status;

  // Peso na renda ([weightBand], de 5% em 5%; null sem renda). Delivery está
  // dentro dos avulsos, e assinaturas dentro das despesas fixas.
  final String? fixed;
  final String? installments;
  final String? financing;
  final String? oneOffs;
  final String? delivery;
  final String? subscriptions;
  final String? households;

  /// Quantas despesas mensais e quantos gastos avulsos ([countBand]).
  final int monthlyCount;
  final int oneOffCount;

  // Reserva de emergência ---------------------------------------------------

  /// De onde viria a sugestão da reserva para este mês e quanto a pessoa
  /// guardou perto dela.
  final String reserveBasis;
  final ReserveFit reserveFit;

  /// A sobra média dos 3 meses antes sobre a renda média deles (de 10% em
  /// 10%, entre -100 e 100), que é a base da sugestão.
  final int? leftoverBefore;

  /// Quanto guardou no mês sobre a renda ([weightBand]).
  final String? savedShare;

  /// Tirou dinheiro da reserva no mês.
  final bool usedReserve;

  /// A meta em meses de contas ([monthsBand]); 'sem_meta' sem meta.
  final String reserveGoal;

  /// Quantos meses de contas a reserva pagava no fim do mês ([monthsBand]).
  final String? reserveCoverage;

  // Sugestões ----------------------------------------------------------------

  final String suggestionLevel;

  /// Um item por tipo, pelo código do tipo.
  final Map<String, SuggestionStats> suggestions;

  // Vales ----------------------------------------------------------------------

  /// Quantos vales pessoais ([countBand]).
  final int voucherCount;

  /// O valor dos vales sobre a renda ([weightBand]). Null sem vale.
  final String? voucherShare;

  /// Quanto dos vales foi usado ([weightBand] de 10% em 10% até 150).
  /// Null sem vale.
  final String? voucherUse;

  /// Algum vale passou do valor.
  final bool voucherOver;

  // Financiamentos -----------------------------------------------------------

  /// Os que tiveram parcela no mês, até 5.
  final List<FinancingStats> financings;

  // 13º e férias --------------------------------------------------------------

  /// Lançou o 13º deste ano.
  final bool thirteenth;

  /// A 1ª parcela informada perto de metade do 13º calculado ([diffBand]).
  /// 'nao_informada' quando a pessoa não disse quanto recebeu; null sem 13º.
  final String? thirteenthFirst;

  /// Férias que começaram no mês: dias, se vendeu dias e se adiantou o 13º.
  final bool vacation;
  final int? vacationDays;
  final bool vacationSold;
  final bool vacationAdvance;

  /// Exatamente o que um envio levaria.
  Map<String, Object?> toJson() => {
    'versao': monthStatsVersion,
    'mes': month.toKey(),
    'moeda': currency,
    'salario': {'renda': income, 'liquido_perto_do_calculado': netVsGross},
    'mes_gastos': {
      'gastou_da_renda': spent,
      'sobra': leftover,
      'situacao': status,
      'peso_na_renda': {
        'despesas_fixas': fixed,
        'parcelas': installments,
        'financiamentos': financing,
        'avulsos': oneOffs,
        'delivery': delivery,
        'assinaturas': subscriptions,
        'casas': households,
      },
      'quantidade': {'despesas_mensais': monthlyCount, 'avulsos': oneOffCount},
    },
    'reserva': {
      'base_da_sugestao': reserveBasis,
      'guardou_perto_da_sugestao': reserveFit.code,
      'sobra_dos_3_meses_antes': leftoverBefore,
      'guardou_da_renda': savedShare,
      'usou_a_reserva': usedReserve,
      'meta_em_meses': reserveGoal,
      'cobria_meses': reserveCoverage,
    },
    'sugestoes': {
      'nivel': suggestionLevel,
      'por_tipo': {
        for (final e in suggestions.entries) e.key: e.value.toJson(),
      },
    },
    'vales': {
      'quantidade': voucherCount,
      'valor_na_renda': voucherShare,
      'uso': voucherUse,
      'passou_do_valor': voucherOver,
    },
    'financiamentos': [for (final f in financings) f.toJson()],
    'decimo_terceiro': {
      'lancado': thirteenth,
      'primeira_parcela_perto_da_calculada': thirteenthFirst,
    },
    'ferias': {
      'no_mes': vacation,
      'dias': vacationDays,
      'vendeu_dias': vacationSold,
      'adiantou_13': vacationAdvance,
    },
  };
}

/// O líquido que o app calcula para [grossCents] no ano [year]: bruto menos
/// INSS e IR do mês.
int netFromGross(int grossCents, {required int year, int dependents = 0}) {
  final tables = PayrollTables.forYear(year);
  final inss = tables.inssOf(grossCents);
  final tax = tables.incomeTaxOf(
    taxableCents: grossCents,
    inssCents: inss,
    dependents: dependents,
  );
  return grossCents - inss - tax.dueCents;
}

/// Monta o resumo de [month] (um mês que já fechou). Null quando o mês não
/// tem renda nem gastos: não há o que contar.
///
/// [summaryFor] é o mesmo cálculo da tela inicial. A sugestão da reserva é
/// refeita como o app a mostraria no começo do mês, com os três meses
/// anteriores, sem olhar a meta. As sugestões são refeitas como o app as
/// geraria no último dia do mês.
MonthStats? buildMonthStats({
  required YearMonth month,
  required MonthSummary Function(YearMonth month) summaryFor,
  required int netSalaryCents,
  required String currency,
  required String suggestionLevel,
  Iterable<String> mutedSuggestions = const [],
  Iterable<String> dismissedSuggestions = const [],
  int? grossSalaryCents,
  int emergencyTargetCents = 0,
  Iterable<EmergencyMove> emergencyMoves = const [],
  int? suggestionSavedCents,
  Iterable<SalaryBenefit> salaryBenefits = const [],
  int voucherCount = 0,
}) {
  final s = summaryFor(month);
  if (s.income <= 0 && s.spentTotal <= 0) return null;
  final income = s.income;

  int sumOf(Iterable<int> values) => values.fold(0, (t, v) => t + v);
  final fixed = sumOf(
    s.expenses.where((e) => !e.isInstallment).map((e) => e.amountIn(month)),
  );
  final installments = sumOf(
    s.expenses.where((e) => e.isInstallment).map((e) => e.amountIn(month)),
  );
  final delivery = sumOf(
    s.oneOffs
        .where((o) => o.amountCents > 0 && isDeliveryName(o.name))
        .map((o) => o.amountCents),
  );
  final subscriptions = sumOf(
    s.expenses
        .where((e) => !e.isInstallment && isSubscriptionName(e.name))
        .map((e) => e.amountIn(month)),
  );
  String? share(int part) => weightBand(part, income);

  // Salário: o dependente vem do lançamento mais recente de 13º ou férias.
  final benefits = salaryBenefits.toList();
  final dependents = benefits.isEmpty ? 0 : benefits.last.dependents;
  final gross = grossSalaryCents ?? 0;
  final netVsGross = gross > 0
      ? diffBand(
          informedCents: netSalaryCents,
          computedCents: netFromGross(
            gross,
            year: month.year,
            dependents: dependents,
          ),
        )
      : null;

  // Reserva.
  final previous = [
    for (var i = 1; i <= monthlySaveLookback; i++)
      summaryFor(month.addMonths(-i)),
  ];
  final save = suggestMonthlySave(
    months: previous,
    netSalaryCents: netSalaryCents,
    savedCents: 0,
    targetCents: 0,
  );
  final withIncome = previous.where((p) => p.income > 0).toList();
  final leftoverBefore = withIncome.isEmpty
      ? null
      : percentBand(
          sumOf(withIncome.map(leftoverOf)),
          sumOf(withIncome.map((p) => p.income)),
          step: 10,
          min: -100,
        );
  final costs = monthlyCostsOf(s);
  final balanceAtEnd = math.max(
    0,
    sumOf(
      emergencyMoves
          .where((m) => !m.month.isAfter(month))
          .map((m) => m.amountCents),
    ),
  );

  // Sugestões: o tipo e a força. O resto do id pode ter nomes de gastos.
  final generated = buildSuggestions(
    SuggestionInput(
      month: month,
      today: month.dateAt(month.daysInMonth),
      summaryFor: summaryFor,
      emergencySavedCents: suggestionSavedCents,
    ),
  );
  final key = ':${month.toKey()}';
  final dismissed = <String, int>{};
  for (final id in dismissedSuggestions) {
    if (!id.endsWith(key)) continue;
    final kind = id.split(':').first;
    if (SuggestionKind.fromCode(kind) == null) continue;
    dismissed[kind] = (dismissed[kind] ?? 0) + 1;
  }
  final muted = mutedSuggestions.toSet();
  final suggestions = <String, SuggestionStats>{
    for (final kind in SuggestionKind.values)
      kind.code: SuggestionStats(
        shown: _strengthCode(
          generated
              .where((g) => g.kind == kind)
              .map((g) => g.strength)
              .fold<SuggestionStrength?>(
                null,
                (best, v) => best == null || v.index > best.index ? v : best,
              ),
        ),
        dismissed: dismissed[kind.code] ?? 0,
        muted: muted.contains(kind.code),
      ),
  };

  // Financiamentos com parcela no mês.
  final financings = [
    for (final i in s.financings.take(5))
      FinancingStats(
        system: i.financing.system.id,
        rate: rateBand(i.financing.ratePercent, i.financing.ratePeriod),
        term: termBand(i.financing.termMonths),
        extra: _extraCode(
          i.financing.extraPayments
              .where((p) => !p.month.isAfter(month))
              .map((p) => p.mode),
        ),
        weight: share(i.amountCents),
      ),
  ];

  // 13º do ano e férias que começaram no mês.
  final thirteenth = benefits
      .where(
        (b) =>
            b.kind == SalaryBenefitKind.thirteenth &&
            (b.year ?? month.year) == month.year,
      )
      .lastOrNull;
  String? thirteenthFirst;
  if (thirteenth != null) {
    final first = thirteenth.firstInstallmentCents;
    if (first == null || first <= 0) {
      thirteenthFirst = 'nao_informada';
    } else {
      final calc = ThirteenthCalc.compute(
        monthlyCents: thirteenth.monthlyCents,
        variableAvgCents: thirteenth.variableAvgCents,
        year: month.year,
        months: thirteenth.months,
        dependents: thirteenth.dependents,
      );
      thirteenthFirst = diffBand(
        informedCents: first,
        computedCents: (calc.grossCents / 2).round(),
      );
    }
  }
  final vacation = benefits
      .where(
        (b) =>
            b.isVacation &&
            b.startDate != null &&
            YearMonth.fromDate(b.startDate!) == month,
      )
      .lastOrNull;

  return MonthStats(
    month: month,
    currency: currency,
    income: incomeBand(income),
    netVsGross: netVsGross,
    spent: weightBand(s.spentTotal, income, max: 150),
    leftover: percentBand(s.balance, income, step: 10, min: -100),
    status: _statusCode(s.status),
    fixed: share(fixed),
    installments: share(installments),
    financing: share(s.financingTotal),
    oneOffs: share(s.oneOffTotal),
    delivery: share(delivery),
    subscriptions: share(subscriptions),
    households: share(s.householdShare),
    monthlyCount: countBand(s.expenses.length),
    oneOffCount: countBand(s.oneOffs.length),
    reserveBasis: _basisCode(save.basis),
    reserveFit: reserveFit(
      suggestedCents: save.cents,
      savedCents: s.emergencySaved,
    ),
    leftoverBefore: leftoverBefore,
    savedShare: share(s.emergencySaved),
    usedReserve: s.emergencySaved < 0,
    reserveGoal: emergencyTargetCents <= 0
        ? 'sem_meta'
        : monthsBand(emergencyTargetCents, costs) ?? 'sem_contas',
    reserveCoverage: monthsBand(balanceAtEnd, costs),
    suggestionLevel: suggestionLevel,
    suggestions: suggestions,
    voucherCount: countBand(voucherCount),
    voucherShare: s.voucherBudget > 0 ? share(s.voucherBudget) : null,
    voucherUse: s.voucherBudget > 0
        ? weightBand(
            s.voucherExpensesTotal,
            s.voucherBudget,
            step: 10,
            max: 150,
          )
        : null,
    voucherOver: s.voucherOverflow > 0,
    financings: financings,
    thirteenth: thirteenth != null,
    thirteenthFirst: thirteenthFirst,
    vacation: vacation != null,
    vacationDays: vacation?.days,
    vacationSold: (vacation?.soldDays ?? 0) > 0,
    vacationAdvance: vacation?.advance13th ?? false,
  );
}

String _extraCode(Iterable<ExtraPaymentMode> modes) {
  final set = modes.toSet();
  if (set.isEmpty) return 'nenhuma';
  if (set.length > 1) return 'os_dois';
  return set.first.id;
}

// ---------------------------------------------------------------------------
// Para mostrar na tela
// ---------------------------------------------------------------------------

/// Um grupo do resumo na tela: o nome, a regra que ele ajuda a ajustar e as
/// linhas (o que é, como foi).
class StatsGroup {
  const StatsGroup(this.title, this.purpose, this.rows);

  final String title;
  final String purpose;
  final List<(String, String)> rows;
}

String _incomeLabel(String code) => switch (code) {
  'sem_renda' => tr('Sem renda'),
  'ate_2mil' => tr('Até 2 mil'),
  '2mil_4mil' => tr('De 2 mil a 4 mil'),
  '4mil_7mil' => tr('De 4 mil a 7 mil'),
  '7mil_12mil' => tr('De 7 mil a 12 mil'),
  '12mil_20mil' => tr('De 12 mil a 20 mil'),
  _ => tr('Mais de 20 mil'),
};

/// Texto de uma faixa: "De 30% a 35%", "100% ou mais" ou "Nada".
String _bandLabel(String? code) {
  if (code == null) return tr('Sem renda para comparar');
  if (code == 'nada') return tr('Nada');
  if (code.endsWith('+')) {
    return tr('{0}% ou mais', [code.substring(0, code.length - 1)]);
  }
  final [from, to] = code.split('-');
  return tr('De {0}% a {1}%', [from, to]);
}

/// Texto de um começo de faixa de 10% em 10% que pode ser negativo.
String _leftoverLabel(int? start) {
  if (start == null) return tr('Sem renda para comparar');
  if (start <= -100) return tr('Faltou {0}% ou mais', [90]);
  if (start < 0) return tr('Faltou de {0}% a {1}%', [-start - 10, -start]);
  if (start >= 100) return tr('{0}% ou mais', [100]);
  return tr('De {0}% a {1}%', [start, start + 10]);
}

String _countLabel(int start) => switch (start) {
  0 => '0',
  1 => tr('De 1 a 5'),
  6 => tr('De 6 a 10'),
  11 => tr('De 11 a 20'),
  _ => tr('21 ou mais'),
};

String _diffLabel(String? code) => switch (code) {
  null => tr('Sem dados para comparar'),
  'nao_informada' => tr('Não informada'),
  'igual' => tr('Igual (até 2% de diferença)'),
  'menor_2_10' => tr('De 2% a 10% menor'),
  'menor_10+' => tr('Mais de 10% menor'),
  'maior_2_10' => tr('De 2% a 10% maior'),
  _ => tr('Mais de 10% maior'),
};

String _reserveLabel(ReserveFit f) => switch (f) {
  ReserveFit.noSuggestion => tr('O app não tinha o que sugerir'),
  ReserveFit.none => tr('Não guardou'),
  ReserveFit.below => tr('Menos da metade do sugerido'),
  ReserveFit.near => tr('Perto do sugerido'),
  ReserveFit.above => tr('Bem mais que o sugerido'),
};

String _basisLabel(String code) => switch (code) {
  'sobra' => tr('Metade da sobra'),
  'salario' => tr('10% do salário'),
  'sem_sobra' => tr('Não sobrou nos meses antes'),
  'meta_cumprida' => tr('Meta já cumprida'),
  _ => tr('Sem renda nos meses antes'),
};

String _monthsLabel(String? code) => switch (code) {
  null || 'sem_contas' => tr('Sem contas para comparar'),
  'sem_meta' => tr('Sem meta'),
  'nada' => tr('Nada'),
  'menos_1' => tr('Menos de 1 mês'),
  '1_3' => tr('De 1 a 3 meses'),
  '3_6' => tr('De 3 a 6 meses'),
  '6_12' => tr('De 6 a 12 meses'),
  _ => tr('12 meses ou mais'),
};

String _statusLabel(String code) => switch (code) {
  'tranquilo' => tr('Tranquilo'),
  'apertado' => tr('Apertado'),
  _ => tr('Negativo'),
};

String _levelLabel(String code) => tr(SuggestionLevel.fromCode(code).label);

String _suggestionLabel(SuggestionStats s) {
  final shown = switch (s.shown) {
    'fraca' => tr('Apareceria fraca'),
    'media' => tr('Apareceria média'),
    'forte' => tr('Apareceria forte'),
    _ => tr('Não apareceria'),
  };
  final parts = [
    shown,
    if (s.dismissed > 0) tr('dispensada'),
    if (s.muted) tr('silenciada'),
  ];
  return parts.join(', ');
}

String _rateLabel(String code) => switch (code) {
  'ate_8' => tr('Até 8% ao ano'),
  'mais_40' => tr('Mais de 40% ao ano'),
  _ => tr('De {0}% a {1}% ao ano', code.split('_')),
};

String _termLabel(String code) => switch (code) {
  'ate_2' => tr('até 2 anos'),
  'mais_35' => tr('mais de 35 anos'),
  _ => tr('de {0} a {1} anos', code.split('_')),
};

String _extraLabel(String code) => switch (code) {
  'prazo' => tr('amortizou para reduzir o prazo'),
  'parcela' => tr('amortizou para reduzir a parcela'),
  'os_dois' => tr('amortizou dos dois jeitos'),
  _ => tr('sem amortização extra'),
};

String _yesNo(bool v) => v ? tr('Sim') : tr('Não');

/// Os assuntos do resumo, na ordem da tela: o nome e a regra que cada um
/// ajuda a ajustar.
List<(String, String)> statsTopics() => [
  (
    tr('Salário'),
    tr('Ajuda a ajustar as tabelas de INSS e IR do 13º e das férias.'),
  ),
  (
    tr('O mês'),
    tr(
      'Ajuda a ajustar o aviso de mês apertado e o peso de cada tipo de gasto.',
    ),
  ),
  (
    tr('Reserva de emergência'),
    tr(
      'Ajuda a ajustar a sugestão de guardar metade da sobra ou 10% do salário e a meta de 6 meses.',
    ),
  ),
  (
    tr('Sugestões'),
    tr('Ajuda a ajustar quando cada sugestão aparece e com que força.'),
  ),
  (
    tr('Vales'),
    tr('Ajuda a ajustar a conta dos vales e o que passa do valor.'),
  ),
  (
    tr('Financiamentos'),
    tr(
      'Ajuda a ajustar as contas de Price e SAC, os juros e o efeito de amortizar antes.',
    ),
  ),
  (
    tr('13º e férias'),
    tr('Ajuda a ajustar a conta da 1ª parcela do 13º e a das férias.'),
  ),
];

/// Os grupos que a pessoa vê antes de ligar, cada um com a regra que ajuda
/// a ajustar.
List<StatsGroup> describeMonthStats(MonthStats s) {
  String weight(String? v) => _bandLabel(v);
  final t = statsTopics();
  return [
    StatsGroup(t[0].$1, t[0].$2, [
      (tr('Renda do mês'), _incomeLabel(s.income)),
      (tr('Líquido perto do calculado pelo bruto'), _diffLabel(s.netVsGross)),
    ]),
    StatsGroup(t[1].$1, t[1].$2, [
      (tr('Gastou da renda'), weight(s.spent)),
      (tr('Sobra do mês'), _leftoverLabel(s.leftover)),
      (tr('Situação'), _statusLabel(s.status)),
      (tr('Despesas fixas'), weight(s.fixed)),
      (tr('Parcelas'), weight(s.installments)),
      (tr('Financiamentos'), weight(s.financing)),
      (tr('Gastos avulsos'), weight(s.oneOffs)),
      (tr('Delivery'), weight(s.delivery)),
      (tr('Assinaturas'), weight(s.subscriptions)),
      (tr('Parte nas casas'), weight(s.households)),
      (tr('Despesas mensais lançadas'), _countLabel(s.monthlyCount)),
      (tr('Gastos avulsos lançados'), _countLabel(s.oneOffCount)),
    ]),
    StatsGroup(t[2].$1, t[2].$2, [
      (tr('Sobra nos 3 meses antes'), _leftoverLabel(s.leftoverBefore)),
      (tr('Base da sugestão'), _basisLabel(s.reserveBasis)),
      (tr('Guardou perto da sugestão'), _reserveLabel(s.reserveFit)),
      (tr('Guardou da renda'), weight(s.savedShare)),
      (tr('Usou a reserva'), _yesNo(s.usedReserve)),
      (tr('Meta em meses de contas'), _monthsLabel(s.reserveGoal)),
      (tr('A reserva pagava'), _monthsLabel(s.reserveCoverage)),
    ]),
    StatsGroup(t[3].$1, t[3].$2, [
      (tr('Nível'), _levelLabel(s.suggestionLevel)),
      for (final kind in SuggestionKind.values)
        if (s.suggestions[kind.code] case final k?)
          (tr(kind.label), _suggestionLabel(k)),
    ]),
    StatsGroup(
      t[4].$1,
      t[4].$2,
      s.voucherShare == null
          ? [(tr('Vales'), tr('Sem vale'))]
          : [
              (tr('Vales'), _countLabel(s.voucherCount)),
              (tr('Valor dos vales na renda'), weight(s.voucherShare)),
              (tr('Uso dos vales'), _bandLabel(s.voucherUse)),
              (tr('Passou do valor'), _yesNo(s.voucherOver)),
            ],
    ),
    StatsGroup(
      t[5].$1,
      t[5].$2,
      s.financings.isEmpty
          ? [(tr('Financiamentos'), tr('Nenhum no mês'))]
          : [
              for (final (i, f) in s.financings.indexed)
                (
                  tr('Financiamento {0}', [i + 1]),
                  [
                    f.system == 'sac' ? 'SAC' : 'Price',
                    _rateLabel(f.rate).toLowerCase(),
                    _termLabel(f.term),
                    _extraLabel(f.extra),
                    tr('parcela: {0} da renda', [
                      weight(f.weight).toLowerCase(),
                    ]),
                  ].join(', '),
                ),
            ],
    ),
    StatsGroup(t[6].$1, t[6].$2, [
      (tr('13º lançado'), _yesNo(s.thirteenth)),
      if (s.thirteenth)
        (tr('1ª parcela perto da calculada'), _diffLabel(s.thirteenthFirst)),
      (tr('Férias no mês'), _yesNo(s.vacation)),
      if (s.vacation) ...[
        (tr('Dias de férias'), '${s.vacationDays ?? 0}'),
        (tr('Vendeu dias'), _yesNo(s.vacationSold)),
        (tr('Adiantou o 13º'), _yesNo(s.vacationAdvance)),
      ],
    ]),
  ];
}
