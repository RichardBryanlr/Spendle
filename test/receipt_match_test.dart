import 'package:flutter_test/flutter_test.dart';
import 'package:spendle/core/year_month.dart';
import 'package:spendle/data/models/models.dart';
import 'package:spendle/features/receipts/nfce.dart';
import 'package:spendle/features/receipts/receipt_match.dart';

const dez = YearMonth(2026, 12);

ShoppingItem item(
  String id,
  String name,
  int cents, {
  int qty = 1,
  bool checked = true,
}) => ShoppingItem(
  id: id,
  month: dez,
  name: name,
  priceCents: cents,
  quantity: qty,
  checked: checked,
  marketId: 'cestto',
  hasLaunchedColumn: true,
);

ReceiptItem line(String name, double qty, int unit, [int? total]) =>
    ReceiptItem(
      name: name,
      quantity: qty,
      unitCents: unit,
      totalCents: total ?? (unit * qty).round(),
    );

void main() {
  test('duas costelinhas na lista pegam duas linhas diferentes da nota', () {
    final lista = [
      item('a', 'costelinha', 1939),
      item('b', 'costelinha', 2283),
    ];
    final nota = [
      line('COSTELINHA SUINA KG', 1, 2180),
      line('COSTELINHA SUINA TEMP', 1, 2290),
    ];
    final m = matchReceipt(lista, nota);
    expect(m.byItemId.length, 2);
    expect(m.byItemId['a'], isNot(same(m.byItemId['b'])));
    expect(m.extra, isEmpty);
  });

  test('linhas repetidas do caixa viram uma só', () {
    final merged = mergeReceiptLines([
      line('LEITE CONDENSADO MOCOCA', 1, 598),
      line('LEITE CONDENSADO MOCOCA', 1, 598),
      line('LEITE CONDENSADO MOCOCA', 1, 598),
    ]);
    expect(merged, hasLength(1));
    expect(merged.single.quantity, 3);
    expect(merged.single.totalCents, 1794);
  });

  test('produto pesado fica com o valor pago, não o preço do quilo', () {
    final batata = item('p', 'batata', 0, checked: false);
    final pesada = applyReceiptLine(
      batata,
      line('BATATA LAVADA KG', 1.845, 499, 921),
      day: DateTime(2026, 12, 19),
      launchedExpenseId: 'g',
    );
    expect(pesada.priceCents, 921);
    expect(pesada.quantity, 1);
    expect(pesada.checked, isTrue);
    expect(pesada.boughtOn, DateTime(2026, 12, 19));
    expect(pesada.launchedExpenseId, 'g');

    final tres = applyReceiptLine(
      item('c', 'creme de leite', 289),
      line('CREME LEITE NESTLE 200G', 3, 279),
      day: DateTime(2026, 12, 19),
    );
    expect(tres.priceCents, 279);
    expect(tres.quantity, 3);
  });

  test('o resumo explica por que o caixa deu mais que a lista', () {
    final lista = [
      item('1', 'ketchup', 1990),
      item('2', 'creme de leite', 289, qty: 3),
      item('3', 'batata', 0, checked: false),
      item('4', 'shampoo', 1790),
    ];
    final lines = mergeReceiptLines([
      line('KETCHUP HEINZ 397G', 1, 2190),
      line('CREME LEITE NESTLE 200G', 3, 289),
      line('BATATA LAVADA KG', 1.845, 499, 921),
      line('REFRIG COCA COLA 2L', 1, 1099),
    ]);
    final total = lines.fold<int>(0, (s, l) => s + l.totalCents) - 200;
    final receipt = Receipt(store: 'CESTTO', items: lines, totalCents: total);
    final m = matchReceipt(lista, lines);
    final vs = compareReceipt(lista, m, receipt, lines);

    // Lista marcada: 19,90 + 3×2,89 + 17,90 = 46,47.
    expect(vs.listCents, 4647);
    expect(vs.extra.single.name, 'REFRIG COCA COLA 2L');
    expect(vs.unchecked.single.name, 'batata');
    expect(vs.priceGaps.single.name, 'ketchup');
    expect(vs.gapsCents, 200);
    expect(vs.notFound.single.name, 'shampoo');
    expect(vs.discountCents, 200);
    // A conta fecha: nota = lista + fora + sem check + preço − fora da nota
    // − descontos.
    expect(
      vs.listCents +
          vs.extraCents +
          vs.uncheckedCents +
          vs.gapsCents -
          vs.notFoundCents -
          vs.discountCents,
      vs.receiptCents,
    );
  });
}
