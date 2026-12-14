/// Regras de fatura do cartão.
///
/// No protótipo essa conta estava copiada em pelo menos quatro lugares
/// (diálogo de parcelas, carregamento, setas de mês) com pequenas diferenças,
/// o que causava os bugs anotados nos backups 27–29 ("contagem começa em 0",
/// "não joga a despesa um mês pra frente depois do dia 21"). Agora existe uma
/// única implementação, coberta por testes.
library;

import 'year_month.dart';

/// Em qual fatura (mês) cai uma compra feita em [purchaseDate], dado o
/// [closingDay] do cartão.
///
/// Compras feitas **no dia do fechamento ou depois** entram na fatura do mês
/// seguinte. Se o mês não tiver o dia do fechamento (ex.: dia 31 em
/// fevereiro), o fechamento é o último dia do mês.
YearMonth billMonthFor(DateTime purchaseDate, int closingDay) {
  final month = YearMonth.fromDate(purchaseDate);
  final effectiveClosing = closingDay.clamp(1, month.daysInMonth);
  return purchaseDate.day >= effectiveClosing ? month.next : month;
}

/// Número da parcela (1-based) que aparece na fatura [viewed], ou `null` se
/// a compra parcelada não tiver parcela nesse mês.
int? installmentNumber({
  required YearMonth firstBill,
  required int totalInstallments,
  required YearMonth viewed,
}) {
  final number = viewed.monthsSince(firstBill) + 1;
  if (number < 1 || number > totalInstallments) return null;
  return number;
}

/// Fatura da última parcela.
YearMonth lastBill(YearMonth firstBill, int totalInstallments) =>
    firstBill.addMonths(totalInstallments - 1);
