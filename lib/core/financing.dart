/// Cálculo de financiamentos (apartamento, carro...): tabela SAC ou Price,
/// saldo devedor, amortizações extras e juros economizados.
///
/// Tudo em centavos inteiros. É uma função pura dos dados do financiamento,
/// igual em todas as plataformas e testada em `test/financing_test.dart`.
library;

import 'dart:math' as math;

import 'year_month.dart';

/// Sistema de amortização.
enum AmortizationSystem {
  /// Parcela fixa (Tabela Price): a parte de juros cai e a de amortização
  /// sobe ao longo do tempo.
  price('price', 'Price (parcela fixa)'),

  /// Amortização constante (SAC): a parcela começa maior e cai todo mês.
  sac('sac', 'SAC (parcela decrescente)');

  const AmortizationSystem(this.id, this.label);
  final String id;
  final String label;

  static AmortizationSystem parse(String? id) =>
      values.firstWhere((v) => v.id == id, orElse: () => price);
}

/// Período em que a taxa de juros foi informada.
enum RatePeriod {
  year('ano', 'ao ano'),
  month('mes', 'ao mês');

  const RatePeriod(this.id, this.label);
  final String id;
  final String label;

  static RatePeriod parse(String? id) =>
      values.firstWhere((v) => v.id == id, orElse: () => year);
}

/// O que uma amortização extra reduz.
enum ExtraPaymentMode {
  /// Mantém a parcela e termina o financiamento antes.
  term('prazo', 'Reduzir o prazo'),

  /// Mantém o prazo e diminui as próximas parcelas.
  installment('parcela', 'Reduzir a parcela');

  const ExtraPaymentMode(this.id, this.label);
  final String id;
  final String label;

  static ExtraPaymentMode parse(String? id) =>
      values.firstWhere((v) => v.id == id, orElse: () => term);
}

/// Taxa mensal (fração, ex.: 0,0075) a partir de uma taxa em %.
///
/// Taxa anual vira mensal pela taxa equivalente: (1 + a)^(1/12) - 1.
double monthlyRate(double percent, RatePeriod period) {
  final r = percent / 100;
  if (r <= 0) return 0;
  return period == RatePeriod.month ? r : math.pow(1 + r, 1 / 12) - 1;
}

/// Pagamento extra feito num mês, depois da parcela daquele mês.
class ExtraPayment {
  const ExtraPayment({
    required this.month,
    required this.amountCents,
    required this.mode,
  });

  factory ExtraPayment.fromMap(Map<String, dynamic> map) => ExtraPayment(
    month: YearMonth.parse(map['month'] as String),
    amountCents: (map['amount_cents'] as num?)?.toInt() ?? 0,
    mode: ExtraPaymentMode.parse(map['mode'] as String?),
  );

  final YearMonth month;
  final int amountCents;
  final ExtraPaymentMode mode;

  Map<String, dynamic> toMap() => {
    'month': month.toKey(),
    'amount_cents': amountCents,
    'mode': mode.id,
  };
}

/// Uma linha da tabela de amortização.
class ScheduleRow {
  const ScheduleRow({
    required this.number,
    required this.month,
    required this.interestCents,
    required this.amortizationCents,
    required this.extraCents,
    required this.balanceCents,
  });

  /// Número da parcela (1 = primeira).
  final int number;
  final YearMonth month;
  final int interestCents;
  final int amortizationCents;

  /// Amortização extra paga neste mês, depois da parcela.
  final int extraCents;

  /// Saldo devedor depois da parcela e da amortização extra deste mês.
  final int balanceCents;

  /// Valor da parcela (juros + amortização).
  int get paymentCents => interestCents + amortizationCents;
}

/// Tabela completa de um financiamento.
class FinancingPlan {
  const FinancingPlan._({
    required this.principalCents,
    required this.firstMonth,
    required this.rows,
  });

  /// Monta a tabela mês a mês.
  ///
  /// As amortizações extras abatem o saldo depois da parcela do mês. Com
  /// [ExtraPaymentMode.term] a parcela (Price) ou a amortização (SAC) se
  /// mantém e o financiamento acaba antes; com [ExtraPaymentMode.installment]
  /// o prazo se mantém e as próximas parcelas são recalculadas sobre o saldo.
  factory FinancingPlan.build({
    required int principalCents,
    required double monthlyRate,
    required int termMonths,
    required AmortizationSystem system,
    required YearMonth firstMonth,
    List<ExtraPayment> extras = const [],
  }) {
    final rows = <ScheduleRow>[];
    if (principalCents <= 0 || termMonths <= 0) {
      return FinancingPlan._(
        principalCents: math.max(0, principalCents),
        firstMonth: firstMonth,
        rows: rows,
      );
    }
    final i = monthlyRate < 0 ? 0.0 : monthlyRate;

    // Extras somados por mês (um extra antes do início conta no 1º mês).
    final extrasByIndex = <int, List<ExtraPayment>>{};
    for (final e in extras) {
      if (e.amountCents <= 0) continue;
      final idx = math.max(0, e.month.monthsSince(firstMonth));
      extrasByIndex.putIfAbsent(idx, () => []).add(e);
    }

    var balance = principalCents;
    // Valor que se mantém mês a mês: a parcela (Price) ou a amortização (SAC).
    var fixed = _fixedPart(balance, i, termMonths, system);

    for (var k = 0; balance > 0 && k < termMonths; k++) {
      final remaining = termMonths - k;
      final interest = (balance * i).round();
      int amortization;
      if (remaining == 1) {
        amortization = balance;
      } else if (system == AmortizationSystem.price) {
        amortization = fixed - interest;
      } else {
        amortization = fixed;
      }
      amortization = amortization.clamp(0, balance);
      // Sobra de arredondamento (alguns centavos) vai nesta parcela, para não
      // aparecer uma parcela extra de centavos no fim.
      if (balance - amortization <= remaining) amortization = balance;
      balance -= amortization;

      var extraPaid = 0;
      for (final e in extrasByIndex[k] ?? const <ExtraPayment>[]) {
        if (balance <= 0) break;
        final paid = math.min(e.amountCents, balance);
        balance -= paid;
        extraPaid += paid;
        if (e.mode == ExtraPaymentMode.installment && remaining > 1) {
          fixed = _fixedPart(balance, i, remaining - 1, system);
        }
      }

      rows.add(
        ScheduleRow(
          number: k + 1,
          month: firstMonth.addMonths(k),
          interestCents: interest,
          amortizationCents: amortization,
          extraCents: extraPaid,
          balanceCents: balance,
        ),
      );
    }

    return FinancingPlan._(
      principalCents: principalCents,
      firstMonth: firstMonth,
      rows: List.unmodifiable(rows),
    );
  }

  static int _fixedPart(
    int balance,
    double i,
    int months,
    AmortizationSystem system,
  ) {
    if (months <= 0 || balance <= 0) return 0;
    if (system == AmortizationSystem.sac || i == 0) {
      return (balance / months).round();
    }
    return (balance * i / (1 - math.pow(1 + i, -months))).round();
  }

  final int principalCents;
  final YearMonth firstMonth;
  final List<ScheduleRow> rows;

  /// Número de parcelas que a tabela tem de fato (menor que o prazo
  /// contratado quando há amortização reduzindo o prazo).
  int get installmentCount => rows.length;

  /// Mês da última parcela (null se não há parcelas).
  YearMonth? get lastMonth => rows.isEmpty ? null : rows.last.month;

  /// Linha da parcela que cai em [month] (null fora do período).
  ScheduleRow? rowFor(YearMonth month) {
    final idx = month.monthsSince(firstMonth);
    return idx < 0 || idx >= rows.length ? null : rows[idx];
  }

  /// Saldo devedor ao fim de [month] (depois da parcela e de amortizações
  /// daquele mês). Antes da primeira parcela é o valor financiado.
  int balanceAfter(YearMonth month) {
    final idx = month.monthsSince(firstMonth);
    if (idx < 0 || rows.isEmpty) return principalCents;
    if (idx >= rows.length) return 0;
    return rows[idx].balanceCents;
  }

  /// Parcelas que ainda faltam depois de [month].
  int remainingAfter(YearMonth month) {
    final idx = month.monthsSince(firstMonth);
    if (idx < 0) return rows.length;
    return math.max(0, rows.length - idx - 1);
  }

  int get totalInterestCents => rows.fold(0, (s, r) => s + r.interestCents);

  int get totalExtraCents => rows.fold(0, (s, r) => s + r.extraCents);
}

/// Juros que as amortizações extras evitaram, comparando com o mesmo
/// financiamento sem nenhum pagamento extra.
int interestSavedCents({
  required int principalCents,
  required double monthlyRate,
  required int termMonths,
  required AmortizationSystem system,
  required YearMonth firstMonth,
  required List<ExtraPayment> extras,
}) {
  if (extras.isEmpty) return 0;
  final base = FinancingPlan.build(
    principalCents: principalCents,
    monthlyRate: monthlyRate,
    termMonths: termMonths,
    system: system,
    firstMonth: firstMonth,
  );
  final withExtras = FinancingPlan.build(
    principalCents: principalCents,
    monthlyRate: monthlyRate,
    termMonths: termMonths,
    system: system,
    firstMonth: firstMonth,
    extras: extras,
  );
  return math.max(0, base.totalInterestCents - withExtras.totalInterestCents);
}
