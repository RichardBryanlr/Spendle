import 'package:flutter_test/flutter_test.dart';
import 'package:spendle/features/shopping/price_tag.dart';

import 'package:spendle/data/models/models.dart';

TagLine l(String text, double height, double top) =>
    TagLine(text, height: height, top: top);

/// Linha com a posição na foto, como a câmera entrega.
TagLine at(String text, double height, double top, double left, double w) =>
    TagLine(text, height: height, top: top, left: left, width: w);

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

  group('atacarejo', () {
    // A etiqueta do creme de leite Italac: varejo à direita, "a partir de 3"
    // à esquerda e a caixa com 24 embaixo.
    final italac = [
      at('CR LEITE ITALAC TP200G', 40, 260, 685, 500),
      at('A PARTIR DE', 50, 385, 540, 350),
      at('VAREJO R\$', 45, 420, 1035, 225),
      at('3 UN R\$', 45, 445, 610, 190),
      at('3,49 UN', 80, 545, 585, 260),
      at('3,59 UN', 80, 555, 1020, 235),
      at('R\$ 17,45 por KG', 25, 670, 600, 225),
      at('R\$ 17,95 por KG', 25, 680, 1030, 210),
      at('CX/24 UN R\$ 83,76', 18, 750, 620, 180),
      at('7898080640222', 15, 885, 1040, 165),
    ];

    test('varejo é o preço; "a partir de 3" vira faixa', () {
      final tag = readPriceTag(italac);
      expect(tag.priceCents, 359);
      expect(tag.name, 'Cr Leite Italac Tp200g');
      expect(tag.barcode, '7898080640222');
      // A caixa sai pelo mesmo preço de cada uma (83,76 / 24 = 3,49), então
      // não baixa mais que a faixa de 3.
      expect(tag.tiers, [const PriceTier(minQuantity: 3, unitCents: 349)]);
    });

    test('a ordem das linhas na leitura não muda o resultado', () {
      final tag = readPriceTag(italac.reversed.toList());
      expect(tag.priceCents, 359);
      expect(tag.tiers.single.unitCents, 349);
    });

    test('a caixa mais barata vira outra faixa', () {
      final tag = readPriceTag([
        at('SUCO DEL VALLE 1L', 30, 0, 100, 400),
        at('VAREJO', 30, 60, 500, 200),
        at('A PARTIR DE 6 UN', 30, 60, 100, 300),
        at('7,99', 80, 110, 520, 200),
        at('7,49', 80, 110, 120, 200),
        at('CX C/ 12 UN R\$ 83,88', 18, 220, 120, 260),
      ]);
      expect(tag.priceCents, 799);
      expect(tag.tiers, [
        const PriceTier(minQuantity: 6, unitCents: 749),
        const PriceTier(minQuantity: 12, unitCents: 699),
      ]);
    });

    test('tudo na mesma linha: a faixa fica com o preço do lado dela', () {
      final tag = readPriceTag([
        l('BISCOITO MARILAN 350G', 20, 0),
        l('Varejo R\$ 5,99   Acima de 4 un R\$ 4,99', 40, 40),
      ]);
      expect(tag.priceCents, 599);
      expect(tag.tiers.single, const PriceTier(minQuantity: 4, unitCents: 499));
    });

    test('leve 3 pague 2 sai por 2/3 do preço', () {
      final tag = readPriceTag([
        l('SABONETE DOVE 90G', 18, 0),
        l('LEVE 3 PAGUE 2', 22, 30),
        l('R\$ 4,50', 60, 60),
      ]);
      expect(tag.priceCents, 450);
      expect(tag.tiers.single, const PriceTier(minQuantity: 3, unitCents: 300));
    });

    test('etiqueta comum não ganha faixa', () {
      final tag = readPriceTag([
        l('ARROZ TIO JOAO 5KG', 18, 10),
        l('R\$ 28,90', 60, 70),
      ]);
      expect(tag.tiers, isEmpty);
    });
  });
}
