/// O que sobra num mês entra no mês seguinte, como os valores das férias e
/// do 13º entram no mês em que caem: um valor a mais no Saldo, mostrado numa
/// linha à parte embaixo do Salário.
///
/// A conta é encadeada: a sobra de dezembro já traz o que veio de novembro.
/// Ela começa no primeiro mês em que a pessoa lançou alguma coisa com data
/// (um gasto avulso, um gasto com vale, uma receita extra, um movimento da
/// reserva de emergência ou de uma meta). Antes disso só há o salário e as despesas mensais
/// cadastradas depois, e somar esses meses criaria uma sobra que ninguém
/// teve (parcelas de compras antigas começam meses antes do primeiro uso).
library;

import '../data/models/models.dart';
import 'voucher_cycle.dart';
import 'year_month.dart';

/// Se um mês que fechou no vermelho também passa para o seguinte (o que
/// faltou sai do Saldo do mês seguinte). false: só a sobra passa.
const carryNegativeBalance = false;

/// Primeiro mês com algo lançado com data, de onde a sobra começa a passar.
/// null quando não há nada: nenhum mês recebe sobra.
YearMonth? carryStartMonth({
  Iterable<OneOffExpense> oneOffs = const [],
  Iterable<VoucherExpense> voucherExpenses = const [],
  Iterable<Voucher> vouchers = const [],
  Iterable<ExtraIncome> extraIncomes = const [],
  Iterable<EmergencyMove> emergencyMoves = const [],
  Iterable<GoalContribution> goalContributions = const [],
}) {
  final reloadDays = {for (final v in vouchers) v.id: v.reloadDay};
  YearMonth? first;
  void see(YearMonth m) {
    if (first == null || m.isBefore(first!)) first = m;
  }

  for (final e in oneOffs) {
    see(e.month);
  }
  for (final e in voucherExpenses) {
    see(voucherCycleMonth(e.date, reloadDays[e.voucherId] ?? 1));
  }
  for (final e in extraIncomes) {
    see(e.month);
  }
  for (final e in emergencyMoves) {
    see(e.month);
  }
  for (final e in goalContributions) {
    see(YearMonth.fromDate(e.date));
  }
  return first;
}

/// Quanto do Saldo de um mês passa para o seguinte.
int carryOf(int balance, {bool negative = carryNegativeBalance}) =>
    balance >= 0 || negative ? balance : 0;
