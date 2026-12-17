/// Quem pagou o que passou de um vale da casa, achado pelas notificações.
///
/// Duas pessoas usam o mesmo vale no mercado e a compra passa do saldo dele:
/// o resto vai no cartão de alguém, e o banco avisa na barra de notificações.
/// O Spendle de cada pessoa lê as notificações do próprio celular; quando
/// acha uma compra no cartão no mesmo dia de um gasto do vale da casa, com o
/// valor do que passou (até [excessTolerance] de diferença), entende que foi
/// essa pessoa que pagou e o excedente sai da lista das outras.
library;

import '../../core/voucher_cycle.dart';
import '../../core/year_month.dart';
import '../../data/models/models.dart';
import '../../state/providers.dart';
import 'notification_purchases.dart';
import 'purchase_parser.dart';

/// Diferença aceita entre a compra no cartão e o que passou do vale (R$ 2,00):
/// o saldo do vale no cartão pode ter uns centavos a mais ou a menos.
const excessTolerance = 200;

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// O vale da casa (e o mês dele) cujo excedente a compra [p] pagou, ou null.
/// Só conta vale em que ainda não se sabe quem pagou; [taken] são os que já
/// ficaram com outra compra nesta mesma leitura.
(Voucher, YearMonth)? excessPaidBy(
  DetectedPurchase p,
  SpendleData data, {
  Set<String> taken = const {},
}) {
  if (p.voucherId != null || p.kind == PurchaseKind.installments) return null;
  for (final v in data.myVouchers) {
    final house = v.householdId;
    if (house == null) continue;
    final month = voucherCycleMonth(p.date, v.reloadDay);
    if (v.payerIn(month) != null || taken.contains('${v.id}|$month')) {
      continue;
    }
    final sameDay = data.voucherExpenses.any(
      (e) => e.voucherId == v.id && _sameDay(e.date, p.date),
    );
    if (!sameDay) continue;
    final over = data
        .voucherSummary(month, householdId: house)
        .voucherOverflows
        .where((o) => o.voucher?.id == v.id)
        .firstOrNull;
    if (over == null) continue;
    if ((p.totalCents - over.amountCents).abs() <= excessTolerance) {
      return (v, month);
    }
  }
  return null;
}
