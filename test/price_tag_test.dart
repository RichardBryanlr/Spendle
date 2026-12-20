import 'package:flutter_test/flutter_test.dart';
import 'package:spendle/features/shopping/price_tag.dart';

TagLine l(String text, double height, double top) =>
    TagLine(text, height: height, top: top);

void main() {
  test('etiqueta comum: o preço grande, não o do quilo', () {
    final tag = readPriceTag([
      l('ARROZ TIO JOAO', 18, 10),
      l('TIPO 1 5KG', 18, 32),
      l('R\$ 28,90', 60, 70),
      l('Preço por kg R\$ 5,78', 10, 140),
      l('7893500018407', 9, 160),
    ]);
    expect(tag.priceCents, 2890);
    expect(tag.name, 'Arroz Tio Joao Tipo 1 5kg');
    expect(tag.barcode, '7893500018407');
  });

  test('promoção: vale o preço do "por"', () {
    final tag = readPriceTag([
      l('OFERTA', 20, 0),
      l('CAFE PILAO 500G', 16, 30),
      l('de R\$ 24,90 por R\$ 19,90', 22, 60),
    ]);
    expect(tag.priceCents, 1990);
    expect(tag.name, 'Cafe Pilao 500g');
  });

  test('centavos pequenos no alto viram "12 99"', () {
    final tag = readPriceTag([
      l('DETERGENTE YPE 500ML', 14, 0),
      l('R\$ 2 49', 50, 30),
    ]);
    expect(tag.priceCents, 249);
  });

  test('foto sem etiqueta não inventa nada', () {
    final tag = readPriceTag([l('corredor 7', 12, 0)]);
    expect(tag.priceCents, isNull);
    expect(tag.barcode, isNull);
  });
}
