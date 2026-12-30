/// Reserva da volta das férias: dinheiro das férias guardado numa meta para
/// o mês em que a pessoa volta ao trabalho e o salário vem menor.
///
/// As férias são pagas antes de começar, então o valor dos dias de descanso
/// de janeiro (em férias de fim de ano) cai em dezembro. Quem guarda parte
/// desse valor numa meta ligada às férias tem:
/// - o que guardou antes do mês da volta saindo do Saldo do mês em que
///   guardou, como qualquer meta;
/// - esse total entrando sozinho no Saldo do mês da volta, numa linha
///   embaixo do Salário, sem precisar lançar uma retirada;
/// - o que entrar ou sair da meta no mês da volta ou depois fora do Saldo:
///   tirar o dinheiro da caixinha em janeiro não conta duas vezes.
library;

import '../data/models/models.dart';
import 'benefit_payments.dart';
import 'labor_benefits.dart';
import 'year_month.dart';

/// Mês em que a reserva das férias entra no Saldo: o primeiro mês depois do
/// pagamento que tem dias de salário a menos (janeiro, em férias de 22/12 a
/// 20/01 pagas em dezembro). null quando os dias caem todos no mês do
/// pagamento: o salário dos meses seguintes vem normal.
YearMonth? reserveReleaseMonth(VacationCalc calc) {
  final paid = calc.paymentMonth;
  final months = calc.daysByMonth.keys.where((m) => m.isAfter(paid)).toList()
    ..sort();
  return months.isEmpty ? null : months.first;
}

/// Mês em que cada meta de reserva entra no Saldo, pelas férias que apontam
/// para ela. Se duas férias usam a mesma meta, vale a que volta primeiro.
Map<String, YearMonth> reserveReleaseByGoal(Iterable<SalaryBenefit> all) {
  final result = <String, YearMonth>{};
  for (final b in all) {
    final goal = b.reserveGoalId;
    if (!b.isVacation || goal == null) continue;
    final calc = vacationCalcOf(b);
    if (calc == null) continue;
    final month = reserveReleaseMonth(calc);
    if (month == null) continue;
    final current = result[goal];
    if (current == null || month.isBefore(current)) result[goal] = month;
  }
  return result;
}

/// Se um movimento de uma meta conta no Saldo do mês dele. Os de uma meta
/// de reserva, do mês da volta em diante, não contam (o total já entrou no
/// mês da volta).
bool goalMoveCounts(GoalContribution c, Map<String, YearMonth> releases) {
  final release = releases[c.goalId];
  return release == null || YearMonth.fromDate(c.date).isBefore(release);
}

/// Quanto das reservas entra no Saldo de [month]: o que [moves] guardaram
/// (menos o que retiraram) antes do mês da volta, nas metas que voltam em
/// [month].
int reserveReleaseIn(
  YearMonth month,
  Iterable<GoalContribution> moves,
  Map<String, YearMonth> releases,
) {
  var total = 0;
  for (final c in moves) {
    if (releases[c.goalId] != month) continue;
    if (!YearMonth.fromDate(c.date).isBefore(month)) continue;
    total += c.amountCents;
  }
  // Mais retirado que guardado antes da volta: nada entra (o que faltou já
  // voltou ao Saldo no mês da retirada).
  return total > 0 ? total : 0;
}

/// Como está a reserva da volta de umas férias.
class ReturnReserve {
  const ReturnReserve({
    required this.vacation,
    required this.month,
    required this.neededCents,
    required this.savedCents,
    required this.incomeCents,
    required this.spentCents,
    this.fromSalary = false,
    this.goal,
  });

  final SalaryBenefit vacation;

  /// Mês da volta, em que a reserva entra no Saldo.
  final YearMonth month;

  /// Quanto guardar: o que o mês da volta não cobre sozinho (contas do mês
  /// menos a renda dele, sem o que sobrou do mês anterior e sem a reserva).
  /// Sem contas lançadas nesse mês ([fromSalary]), o salário dos dias que já
  /// vieram nas férias.
  final int neededCents;

  /// [neededCents] veio do salário, porque o mês da volta ainda não tem
  /// contas no Spendle.
  final bool fromSalary;

  /// Quanto já está guardado na meta ligada, antes do mês da volta (só o da
  /// própria pessoa).
  final int savedCents;

  /// Renda do mês da volta (salário já com os dias cortados, extras).
  final int incomeCents;

  /// Tudo o que sai no mês da volta: fatura, parte nas casas, reserva de
  /// emergência e outras metas.
  final int spentCents;

  /// Meta ligada às férias (null: ainda não tem, ou a meta foi excluída).
  final Goal? goal;

  bool get hasGoal => goal != null;

  /// Quanto falta guardar (nunca negativo).
  int get remainingCents =>
      neededCents > savedCents ? neededCents - savedCents : 0;

  /// Já guardou tudo o que o mês da volta precisa.
  bool get done => hasGoal && savedCents >= neededCents;

  /// O mês da volta se paga sozinho: nada a guardar.
  bool get needed => neededCents > 0;
}
