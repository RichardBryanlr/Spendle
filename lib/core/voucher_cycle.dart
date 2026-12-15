/// Mês de cada vale: o vale renova sozinho todo mês, no dia em que cai.
///
/// Um vale que cai no dia 5 tem o "mês de dezembro" de 5/12 a 4/1. Um gasto
/// feito em 3/12 ainda usa o saldo de novembro. Vale que cai no dia 1 (o
/// padrão) segue o mês do calendário, como sempre foi.
library;

import 'year_month.dart';

/// Primeiro dia do ciclo [month] de um vale que cai no dia [reloadDay]. Em
/// meses mais curtos (dia 31 em fevereiro) vale o último dia do mês.
DateTime voucherCycleStart(YearMonth month, int reloadDay) =>
    month.dateAt(reloadDay.clamp(1, 31));

/// Último dia do ciclo [month].
DateTime voucherCycleEnd(YearMonth month, int reloadDay) =>
    voucherCycleStart(month.next, reloadDay).subtract(const Duration(days: 1));

/// Em qual mês do vale cai um gasto feito em [date].
YearMonth voucherCycleMonth(DateTime date, int reloadDay) {
  final month = YearMonth.fromDate(date);
  final day = DateTime(date.year, date.month, date.day);
  return day.isBefore(voucherCycleStart(month, reloadDay))
      ? month.previous
      : month;
}
