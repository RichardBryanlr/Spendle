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
