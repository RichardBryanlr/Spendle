/// Contas da reserva de emergência: quanto guardar e quantos meses o que já
/// foi guardado cobre. Fica separado das telas para ser testado sem
/// interface.
library;

import 'dart:math' as math;

import 'month_summary.dart';

/// Meses de contas que se costuma ter guardado para imprevistos.
const emergencyMonths = 6;

/// Contas que vêm todo mês e não param num imprevisto: despesas mensais,
/// parcelas de financiamento e a parte nas casas. Os gastos avulsos ficam
/// de fora porque dá para cortar.
int monthlyCostsOf(MonthSummary s) =>
    s.expensesTotal + s.financingTotal + s.householdShare;

/// Sugestão de meta: [emergencyMonths] meses das contas do mês.
int suggestedEmergencyTarget(MonthSummary s) =>
    monthlyCostsOf(s) * emergencyMonths;

/// Guardar (positivo) ou usar (negativo) parte da reserva. Nunca fica
/// negativa: usar mais do que tem zera.
int emergencyAfter(int savedCents, int deltaCents) =>
    math.max(0, savedCents + deltaCents);

/// Quantos meses das contas o valor guardado paga (uma casa decimal).
/// Null quando não há contas para comparar.
double? monthsCovered(int savedCents, int monthlyCostsCents) {
  if (monthlyCostsCents <= 0) return null;
  return (savedCents * 10 ~/ monthlyCostsCents) / 10;
}

/// Parte da meta já guardada, de 0 a 100.
int emergencyPercent(int savedCents, int targetCents) {
  if (targetCents <= 0) return savedCents > 0 ? 100 : 0;
  return (savedCents * 100 ~/ targetCents).clamp(0, 100);
}

/// De onde veio a sugestão de quanto guardar por mês.
enum MonthlySaveBasis {
  /// Metade da sobra média dos últimos meses (há gastos lançados).
  leftover,

  /// Ainda não há gastos: uma parte do salário líquido.
  salary,

  /// Há gastos, mas não sobrou dinheiro depois deles.
  noLeftover,

  /// A reserva já chegou na meta.
  done,

  /// Sem gastos e sem salário: não dá para sugerir.
  none,
}

/// Quanto guardar por mês na reserva, e por quê. É só uma sugestão: não
/// muda nada do que está salvo.
class MonthlySaveSuggestion {
  const MonthlySaveSuggestion({
    required this.cents,
    required this.basis,
    this.leftoverCents = 0,
    this.monthsUsed = 0,
    this.monthsToGoal,
  });

  /// Quanto guardar por mês (zero quando não há o que sugerir).
  final int cents;
  final MonthlySaveBasis basis;

  /// Sobra média por mês usada na conta ([MonthlySaveBasis.leftover] e
  /// [MonthlySaveBasis.noLeftover]).
  final int leftoverCents;

  /// Quantos meses com gastos entraram na média.
  final int monthsUsed;

  /// Em quantos meses, guardando [cents], chega na meta. Null quando não
  /// há meta para comparar ou nada a guardar.
  final int? monthsToGoal;
}

/// Meses olhados para a sobra: o atual e os dois anteriores.
const monthlySaveLookback = 3;

/// Parte da sobra sugerida para a reserva (o resto fica livre).
const monthlySaveLeftoverShare = 0.5;

/// Parte do salário líquido sugerida quando ainda não há gastos.
const monthlySaveSalaryShare = 0.10;

/// O que sobrou no mês depois das contas, antes de guardar na reserva:
/// renda - fatura - parte nas casas.
int leftoverOf(MonthSummary s) => s.income - s.spentTotal;

/// Sugere quanto guardar por mês na reserva.
///
/// [months] são os resumos do mês atual e dos anteriores, do mais novo
/// para o mais velho (só os [monthlySaveLookback] primeiros contam). Os
/// meses sem nenhum gasto ficam de fora da média. Com gastos, a sugestão é
/// [monthlySaveLeftoverShare] da sobra média; sem nenhum gasto,
/// [monthlySaveSalaryShare] do [netSalaryCents]. Nunca passa do que falta
/// para a meta ([targetCents]; zero usa [fallbackTargetCents]).
MonthlySaveSuggestion suggestMonthlySave({
  required List<MonthSummary> months,
  required int netSalaryCents,
  required int savedCents,
  required int targetCents,
  int fallbackTargetCents = 0,
}) {
  final target = targetCents > 0 ? targetCents : fallbackTargetCents;
  final missing = target > 0 ? math.max(0, target - savedCents) : null;
  if (target > 0 && missing == 0) {
    return const MonthlySaveSuggestion(cents: 0, basis: MonthlySaveBasis.done);
  }

  final withSpending = months
      .take(monthlySaveLookback)
      .where((s) => s.spentTotal > 0)
      .toList();

  int? toGoal(int cents) =>
      missing == null || cents <= 0 ? null : (missing / cents).ceil();
  int capped(int cents) => missing == null ? cents : math.min(cents, missing);

  if (withSpending.isEmpty) {
    final base = _roundDown((netSalaryCents * monthlySaveSalaryShare).floor());
    if (base <= 0) {
      return const MonthlySaveSuggestion(
        cents: 0,
        basis: MonthlySaveBasis.none,
      );
    }
    final cents = capped(base);
    return MonthlySaveSuggestion(
      cents: cents,
      basis: MonthlySaveBasis.salary,
      monthsToGoal: toGoal(cents),
    );
  }

  final leftover =
      withSpending.fold<int>(0, (t, s) => t + leftoverOf(s)) ~/
      withSpending.length;
  final base = _roundDown((leftover * monthlySaveLeftoverShare).floor());
  if (base <= 0) {
    return MonthlySaveSuggestion(
      cents: 0,
      basis: MonthlySaveBasis.noLeftover,
      leftoverCents: leftover,
      monthsUsed: withSpending.length,
    );
  }
  final cents = capped(base);
  return MonthlySaveSuggestion(
    cents: cents,
    basis: MonthlySaveBasis.leftover,
    leftoverCents: leftover,
    monthsUsed: withSpending.length,
    monthsToGoal: toGoal(cents),
  );
}

/// Arredonda para baixo em reais inteiros (de R$ 10 em R$ 10 a partir de
/// R$ 100), para a sugestão ser um número fácil de guardar.
int _roundDown(int cents) {
  if (cents <= 0) return 0;
  final step = cents >= 10000 ? 1000 : 100;
  final rounded = cents ~/ step * step;
  return rounded > 0 ? rounded : cents;
}
