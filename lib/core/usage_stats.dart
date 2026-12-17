/// Estatísticas de uso: um resumo do mês em faixas, sem nomes nem valores
/// exatos, para um dia entender como pessoas diferentes gastam e ajustar as
/// contas do Spendle (por exemplo, quanto a reserva sugere guardar).
///
/// Hoje o resumo só é calculado neste aparelho e mostrado em Ajustes >
/// Ajudar a melhorar o Spendle. Nada é enviado. Quando o envio existir, ele
/// vai mandar exatamente o [MonthStats.toJson] daqui, e só de quem ligou a
/// chave.
///
/// Regras do resumo:
/// - Valores viram faixas ([incomeBand], [percentBand], [countBand]).
/// - Nenhum nome de gasto, loja, cartão, casa, meta ou pessoa entra. Os
///   nomes só são lidos aqui para separar delivery e assinaturas, com as
///   mesmas listas de palavras das sugestões.
/// - Sem conta, e-mail ou data exata: só o mês.
///
/// É uma função pura, testável, sem acesso ao banco.
library;

import 'emergency.dart';
import 'i18n.dart';
import 'month_summary.dart';
import 'suggestions.dart';
import 'year_month.dart';

/// Muda quando o que vai no resumo mudar, para os números de versões
/// diferentes não se misturarem.
const monthStatsVersion = 1;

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

/// O resumo de um mês. Todos os números são começos de faixa.
class MonthStats {
  const MonthStats({
    required this.month,
    required this.currency,
    required this.income,
    required this.fixed,
    required this.installments,
    required this.financing,
    required this.oneOffs,
    required this.delivery,
    required this.subscriptions,
    required this.households,
    required this.leftover,
    required this.status,
    required this.monthlyCount,
    required this.oneOffCount,
    required this.voucherUse,
    required this.voucherOver,
    required this.reserveBasis,
    required this.reserveFit,
    required this.suggestionLevel,
    required this.mutedSuggestions,
    required this.dismissedThisMonth,
  });

  final YearMonth month;

  /// Código da moeda escolhida no aparelho (as faixas usam o número como
  /// está, sem converter).
  final String currency;

  /// Código da faixa de renda ([incomeBand]).
  final String income;

  // Peso na renda ([weightBand], de 5% em 5%; null sem renda). Delivery está dentro dos
  // avulsos, e assinaturas dentro das despesas fixas.
  final String? fixed;
  final String? installments;
  final String? financing;
  final String? oneOffs;
  final String? delivery;
  final String? subscriptions;
  final String? households;

  /// O que sobrou sobre a renda, de 10% em 10%, entre -100 e 100.
  final int? leftover;

  /// 'tranquilo', 'apertado' ou 'negativo'.
  final String status;

  /// Quantas despesas mensais e quantos gastos avulsos ([countBand]).
  final int monthlyCount;
  final int oneOffCount;

  /// Quanto dos vales foi usado ([weightBand] de 10% em 10% até 150).
  /// Null sem vale.
  final String? voucherUse;

  /// Algum vale passou do valor.
  final bool voucherOver;

  /// De onde viria a sugestão da reserva para este mês e quanto a pessoa
  /// guardou perto dela.
  final String reserveBasis;
  final ReserveFit reserveFit;

  /// Nível das sugestões, tipos silenciados e quantas de cada tipo foram
  /// dispensadas neste mês.
  final String suggestionLevel;
  final List<String> mutedSuggestions;
  final Map<String, int> dismissedThisMonth;

  /// Exatamente o que um envio levaria.
  Map<String, Object?> toJson() => {
    'versao': monthStatsVersion,
    'mes': month.toKey(),
    'moeda': currency,
    'renda': income,
    'peso_na_renda': {
      'despesas_fixas': fixed,
      'parcelas': installments,
      'financiamentos': financing,
      'avulsos': oneOffs,
      'delivery': delivery,
      'assinaturas': subscriptions,
      'casas': households,
    },
    'sobra': leftover,
    'situacao': status,
    'quantidade': {'despesas_mensais': monthlyCount, 'avulsos': oneOffCount},
    'vales': {'uso': voucherUse, 'passou_do_valor': voucherOver},
    'reserva': {'base_da_sugestao': reserveBasis, 'guardou': reserveFit.code},
    'sugestoes': {
      'nivel': suggestionLevel,
      'silenciadas': mutedSuggestions,
      'dispensadas_no_mes': dismissedThisMonth,
    },
  };
}

/// Monta o resumo de [month] (um mês que já fechou). Null quando o mês não
/// tem renda nem gastos: não há o que contar.
///
/// [summaryFor] é o mesmo cálculo da tela inicial. A sugestão da reserva é
/// refeita como o app a mostraria no começo do mês, com os três meses
/// anteriores, sem olhar a meta.
MonthStats? buildMonthStats({
  required YearMonth month,
  required MonthSummary Function(YearMonth month) summaryFor,
  required int netSalaryCents,
  required String currency,
  required String suggestionLevel,
  Iterable<String> mutedSuggestions = const [],
  Iterable<String> dismissedSuggestions = const [],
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

  final previous = [
    for (var i = 1; i <= 3; i++) summaryFor(month.addMonths(-i)),
  ];
  final save = suggestMonthlySave(
    months: previous,
    netSalaryCents: netSalaryCents,
    savedCents: 0,
    targetCents: 0,
  );

  // Só o tipo da sugestão sai do id (o resto pode ter nomes de gastos).
  final key = ':${month.toKey()}';
  final dismissed = <String, int>{};
  for (final id in dismissedSuggestions) {
    if (!id.endsWith(key)) continue;
    final kind = id.split(':').first;
    if (SuggestionKind.fromCode(kind) == null) continue;
    dismissed[kind] = (dismissed[kind] ?? 0) + 1;
  }

  return MonthStats(
    month: month,
    currency: currency,
    income: incomeBand(income),
    fixed: share(fixed),
    installments: share(installments),
    financing: share(s.financingTotal),
    oneOffs: share(s.oneOffTotal),
    delivery: share(delivery),
    subscriptions: share(subscriptions),
    households: share(s.householdShare),
    leftover: percentBand(s.balance, income, step: 10, min: -100),
    status: _statusCode(s.status),
    monthlyCount: countBand(s.expenses.length),
    oneOffCount: countBand(s.oneOffs.length),
    voucherUse: s.voucherBudget > 0
        ? weightBand(
            s.voucherExpensesTotal,
            s.voucherBudget,
            step: 10,
            max: 150,
          )
        : null,
    voucherOver: s.voucherOverflow > 0,
    reserveBasis: _basisCode(save.basis),
    reserveFit: reserveFit(
      suggestedCents: save.cents,
      savedCents: s.emergencySaved,
    ),
    suggestionLevel: suggestionLevel,
    mutedSuggestions: [...mutedSuggestions]..sort(),
    dismissedThisMonth: dismissed,
  );
}

// ---------------------------------------------------------------------------
// Para mostrar na tela
// ---------------------------------------------------------------------------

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

String _countLabel(int start) => switch (start) {
  0 => '0',
  1 => tr('De 1 a 5'),
  6 => tr('De 6 a 10'),
  11 => tr('De 11 a 20'),
  _ => tr('21 ou mais'),
};

String _reserveLabel(ReserveFit f) => switch (f) {
  ReserveFit.noSuggestion => tr('O app não tinha o que sugerir'),
  ReserveFit.none => tr('Não guardou'),
  ReserveFit.below => tr('Menos da metade do sugerido'),
  ReserveFit.near => tr('Perto do sugerido'),
  ReserveFit.above => tr('Bem mais que o sugerido'),
};

/// Linhas (o que é, como vai) para a pessoa ver o resumo antes de ligar.
List<(String, String)> describeMonthStats(MonthStats s) {
  String weight(String? v) => _bandLabel(v);
  final dismissed = s.dismissedThisMonth.values.fold<int>(0, (t, v) => t + v);
  return [
    (tr('Renda do mês'), _incomeLabel(s.income)),
    (tr('Despesas fixas'), weight(s.fixed)),
    (tr('Parcelas'), weight(s.installments)),
    (tr('Financiamentos'), weight(s.financing)),
    (tr('Gastos avulsos'), weight(s.oneOffs)),
    (tr('Delivery'), weight(s.delivery)),
    (tr('Assinaturas'), weight(s.subscriptions)),
    (tr('Parte nas casas'), weight(s.households)),
    (
      tr('Sobra do mês'),
      s.leftover == null
          ? tr('Sem renda para comparar')
          : s.leftover! <= -100
          ? tr('Faltou {0}% ou mais', [90])
          : s.leftover! < 0
          ? tr('Faltou de {0}% a {1}%', [-s.leftover! - 10, -s.leftover!])
          : s.leftover! >= 100
          ? tr('{0}% ou mais', [100])
          : tr('De {0}% a {1}%', [s.leftover, s.leftover! + 10]),
    ),
    (tr('Despesas mensais lançadas'), _countLabel(s.monthlyCount)),
    (tr('Gastos avulsos lançados'), _countLabel(s.oneOffCount)),
    (
      tr('Uso dos vales'),
      s.voucherUse == null ? tr('Sem vale') : _bandLabel(s.voucherUse),
    ),
    (tr('Reserva no mês'), _reserveLabel(s.reserveFit)),
    (tr('Sugestões dispensadas'), _countLabel(countBand(dismissed))),
  ];
}
