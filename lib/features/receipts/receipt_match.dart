/// A nota fiscal contra a lista de compras: qual linha da nota é qual item
/// da lista, o que veio fora da lista e por que o caixa deu diferente do que
/// a lista dizia. Funções puras, testadas em `test/receipt_match_test.dart`.
library;

import '../../data/models/models.dart';
import '../scanner/product_code.dart';
import 'nfce.dart';

/// Junta as linhas repetidas da nota (o mesmo produto passado duas vezes no
/// caixa vira duas linhas): mesmo código ou mesmo nome, e mesmo preço.
List<ReceiptItem> mergeReceiptLines(List<ReceiptItem> lines) {
  final out = <ReceiptItem>[];
  for (final l in lines) {
    final i = out.indexWhere(
      (o) =>
          o.unitCents == l.unitCents &&
          (sameBarcode(o.barcode, l.barcode) ||
              normalizeProductName(o.name) == normalizeProductName(l.name)),
    );
    if (i < 0) {
      out.add(l);
    } else {
      final o = out[i];
      out[i] = ReceiptItem(
        name: o.name,
        quantity: o.quantity + l.quantity,
        unitCents: o.unitCents,
        totalCents: o.totalCents + l.totalCents,
        code: o.code,
      );
    }
  }
  return out;
}

/// Quanto o item da lista parece a linha da nota (0 = não é). O código de
/// barras ganha de tudo; o nome aceita as abreviações da nota ("LEITE INTEG
/// ITALAC 1L" é "Leite integral").
double matchScore(ShoppingItem item, ReceiptItem line) {
  if (sameBarcode(item.barcode, line.barcode)) return 2;
  Set<String> words(String s) =>
      normalizeProductName(s).split(' ').where((w) => w.length >= 3).toSet();
  final a = words(item.name);
  final b = words(line.name);
  if (a.isEmpty || b.isEmpty) return 0;
  final common = a.intersection(b).length / a.length;
  final prefix =
      a.where((w) => b.any((x) => x.startsWith(w) || w.startsWith(x))).length /
      a.length;
  if (common < 0.6 && prefix < 0.75) return 0;
  return common > prefix ? common : prefix;
}

/// Resultado de casar a nota com a lista.
class ReceiptMatch {
  const ReceiptMatch({
    required this.byItemId,
    required this.extra,
    required this.notFound,
  });

  /// Linha da nota de cada item da lista que veio nela. Cada linha casa com
  /// um item só.
  final Map<String, ReceiptItem> byItemId;

  /// Linhas da nota que não estão na lista.
  final List<ReceiptItem> extra;

  /// Itens com check na lista que a nota não trouxe (ou com nome diferente
  /// demais para achar).
  final List<ShoppingItem> notFound;
}

/// Casa cada linha da nota com no máximo um item da lista, sempre o par mais
/// parecido primeiro (dois "costelinha" na lista pegam duas linhas
/// diferentes, se houver).
ReceiptMatch matchReceipt(List<ShoppingItem> list, List<ReceiptItem> lines) {
  final pairs = <(double, ShoppingItem, int)>[
    for (final item in list)
      for (var k = 0; k < lines.length; k++)
        if (matchScore(item, lines[k]) case final s when s > 0) (s, item, k),
  ]..sort((a, b) => b.$1.compareTo(a.$1));
  final byItem = <String, ReceiptItem>{};
  final used = <int>{};
  for (final (_, item, k) in pairs) {
    if (byItem.containsKey(item.id) || used.contains(k)) continue;
    byItem[item.id] = lines[k];
    used.add(k);
  }
  return ReceiptMatch(
    byItemId: byItem,
    extra: [
      for (var k = 0; k < lines.length; k++)
        if (!used.contains(k)) lines[k],
    ],
    notFound: [
      for (final i in list)
        if (i.checked && !byItem.containsKey(i.id)) i,
    ],
  );
}

/// O item da lista com o que a nota diz: preço, quantidade e dia. Produto
/// pesado (0,845 kg) fica com o valor pago e quantidade 1: a nota traz o
/// preço do quilo, que não é o que saiu do bolso.
ShoppingItem applyReceiptLine(
  ShoppingItem item,
  ReceiptItem line, {
  required DateTime day,
  String? launchedExpenseId,
}) {
  final q = line.quantity;
  final whole = q >= 1 && (q - q.round()).abs() < 0.001;
  return item.copyWith(
    checked: true,
    priceCents: whole ? line.unitCents : line.totalCents,
    quantity: whole ? q.round() : 1,
    boughtOn: day,
    launchedExpenseId: launchedExpenseId,
  );
}

/// Uma diferença de preço entre a lista e a nota.
class PriceGap {
  const PriceGap({
    required this.name,
    required this.listCents,
    required this.receiptCents,
  });

  final String name;
  final int listCents;
  final int receiptCents;

  int get diffCents => receiptCents - listCents;
}

/// Por que o caixa deu diferente da lista:
///
///   nota = lista marcada + fora da lista + pegos sem check + preços
///          diferentes − marcados que não vieram − descontos
class ReceiptVsList {
  const ReceiptVsList({
    required this.receiptCents,
    required this.listCents,
    required this.extra,
    required this.unchecked,
    required this.priceGaps,
    required this.notFound,
    required this.discountCents,
  });

  /// O que o caixa cobrou.
  final int receiptCents;

  /// Os itens com check na lista, pelos preços da lista.
  final int listCents;

  /// Na nota e fora da lista.
  final List<ReceiptItem> extra;

  /// Estavam na lista sem check (ou sem preço) e vieram na nota.
  final List<PriceGap> unchecked;

  /// Com check, mas a nota cobrou outro valor (preço ou quantidade).
  final List<PriceGap> priceGaps;

  /// Com check na lista e não vieram na nota.
  final List<ShoppingItem> notFound;

  /// Descontos da nota (soma das linhas menos o total pago).
  final int discountCents;

  int get diffCents => receiptCents - listCents;
  int get extraCents => extra.fold(0, (s, l) => s + l.totalCents);
  int get uncheckedCents => unchecked.fold(0, (s, g) => s + g.receiptCents);
  int get gapsCents => priceGaps.fold(0, (s, g) => s + g.diffCents);
  int get notFoundCents => notFound.fold(0, (s, i) => s + i.totalCents);
}

/// Compara a nota com a lista do jeito que ela estava antes de ler a nota.
ReceiptVsList compareReceipt(
  List<ShoppingItem> listBefore,
  ReceiptMatch m,
  Receipt receipt,
  List<ReceiptItem> lines,
) {
  final checked = listBefore.where((i) => i.checked).toList();
  final unchecked = <PriceGap>[];
  final gaps = <PriceGap>[];
  for (final item in listBefore) {
    final line = m.byItemId[item.id];
    if (line == null) continue;
    final gap = PriceGap(
      name: item.name,
      listCents: item.checked ? item.totalCents : 0,
      receiptCents: line.totalCents,
    );
    if (!item.checked) {
      unchecked.add(gap);
    } else if (gap.diffCents != 0) {
      gaps.add(gap);
    }
  }
  gaps.sort((a, b) => b.diffCents.abs().compareTo(a.diffCents.abs()));
  final linesTotal = lines.fold<int>(0, (s, l) => s + l.totalCents);
  return ReceiptVsList(
    receiptCents: receipt.totalCents,
    listCents: checked.fold(0, (s, i) => s + i.totalCents),
    extra: [...m.extra]..sort((a, b) => b.totalCents.compareTo(a.totalCents)),
    unchecked: unchecked,
    priceGaps: gaps,
    notFound: m.notFound,
    discountCents: (linesTotal - receipt.totalCents).clamp(0, 1 << 31),
  );
}
