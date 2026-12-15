/// Em que mês cai cada valor das férias e do 13º, para somar à renda do mês.
library;

import '../data/models/models.dart';
import 'labor_benefits.dart';
import 'year_month.dart';

enum BenefitPart {
  /// Férias + 1/3 + abono (e o adiantamento do 13º, se pedido).
  vacation,

  /// 1ª parcela do 13º (novembro, ou junto das férias).
  thirteenthFirst,

  /// 2ª parcela do 13º, já com INSS e IR (dezembro).
  thirteenthSecond,
}

/// Um valor líquido que cai num mês.
class BenefitPayment {
  const BenefitPayment({
    required this.benefit,
    required this.part,
    required this.month,
    required this.cents,
  });

  final SalaryBenefit benefit;
  final BenefitPart part;
  final YearMonth month;
  final int cents;
}

/// Conta das férias de um registro (null se ainda não tem data).
VacationCalc? vacationCalcOf(SalaryBenefit b) {
  final start = b.startDate;
  if (!b.isVacation || start == null) return null;
  return VacationCalc.compute(
    monthlyCents: b.monthlyCents,
    variableAvgCents: b.variableAvgCents,
    start: start,
    days: b.days,
    soldDays: b.soldDays,
    dependents: b.dependents,
    advance13th: b.advance13th,
  );
}

/// Primeiras férias de cada ano que levaram o adiantamento do 13º (só um
/// adiantamento por ano).
Map<int, ({String id, VacationCalc calc})> _advancesByYear(
  List<SalaryBenefit> all,
) {
  final result = <int, ({String id, VacationCalc calc})>{};
  final calcs = [
    for (final b in all)
      if (b.advance13th)
        if (vacationCalcOf(b) case final c?) (id: b.id, calc: c),
  ]..sort((a, b) => a.calc.paymentDate.compareTo(b.calc.paymentDate));
  for (final c in calcs) {
    result.putIfAbsent(c.calc.year, () => c);
  }
  return result;
}

/// Conta do 13º de um registro, considerando o adiantamento que veio junto
/// das férias do mesmo ano.
ThirteenthCalc? thirteenthCalcOf(SalaryBenefit b, List<SalaryBenefit> all) {
  final year = b.year;
  if (b.isVacation || year == null) return null;
  final advance = _advancesByYear(all)[year]?.calc;
  return ThirteenthCalc.compute(
    monthlyCents: b.monthlyCents,
    variableAvgCents: b.variableAvgCents,
    year: year,
    months: b.months,
    dependents: b.dependents,
    advancePaidCents: advance?.advance13thCents,
    advanceMonth: advance?.paymentMonth,
  );
}

/// Todos os valores, mês a mês.
List<BenefitPayment> benefitPayments(List<SalaryBenefit> all) {
  final advances = _advancesByYear(all);
  final result = <BenefitPayment>[];
  for (final b in all) {
    if (b.isVacation) {
      final c = vacationCalcOf(b);
      if (c == null) continue;
      // Só as primeiras férias do ano levam o adiantamento.
      final advance = advances[c.year]?.id == b.id ? c.advance13thCents : 0;
      result.add(
        BenefitPayment(
          benefit: b,
          part: BenefitPart.vacation,
          month: c.paymentMonth,
          cents: c.netCents - c.advance13thCents + advance,
        ),
      );
    } else {
      final c = thirteenthCalcOf(b, all);
      if (c == null || c.grossCents <= 0) continue;
      // Adiantamento pago com as férias já está no valor das férias.
      if (!c.firstWithVacation) {
        result.add(
          BenefitPayment(
            benefit: b,
            part: BenefitPart.thirteenthFirst,
            month: c.firstMonth,
            cents: c.firstCents,
          ),
        );
      }
      result.add(
        BenefitPayment(
          benefit: b,
          part: BenefitPart.thirteenthSecond,
          month: c.secondMonth,
          cents: c.secondCents,
        ),
      );
    }
  }
  return result;
}

/// Soma do que cai em [month].
int benefitIncomeIn(List<BenefitPayment> payments, YearMonth month) => payments
    .where((p) => p.month == month)
    .fold(0, (s, p) => s + p.cents);
