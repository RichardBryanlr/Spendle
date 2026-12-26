// Nota fiscal de SP: a página da Sefaz com os itens, a página de recusa
// ("Request Rejected") e o texto que o navegador do app devolve.
import 'package:flutter_test/flutter_test.dart';
import 'package:spendle/features/receipts/nfce.dart';
import 'package:spendle/features/receipts/receipt_browser.dart';

/// Página da consulta pública de SP, no modelo `tabResult`, com um item por
/// unidade e um pesado (kg).
const spPage = r'''
<html><body>
<div id="u20" class="txtTopo">CARREFOUR COMERCIO E INDUSTRIA LTDA</div>
<table id="tabResult">
<tr id="Item + 1"><td><span class="txtTit">GELO CRF CLA</span>
<span class="RCod">(Código: 00006310 )</span><br/>
<span class="Rqtd"><strong>Qtde.:</strong>1</span>
<span class="RUN"><strong>UN: </strong>UN</span>
<span class="RvlUnit"><strong>Vl. Unit.:</strong>&nbsp;15,99</span></td>
<td class="txtTit noWrap">Vl. Total<br/><span class="valor">15,99</span></td></tr>
<tr id="Item + 2"><td><span class="txtTit">CAMARAO CIN</span>
<span class="RCod">(Código: 00024650 )</span><br/>
<span class="Rqtd"><strong>Qtde.:</strong>1,02</span>
<span class="RUN"><strong>UN: </strong>KG</span>
<span class="RvlUnit"><strong>Vl. Unit.:</strong>&nbsp;42,9</span></td>
<td class="txtTit noWrap">Vl. Total<br/><span class="valor">43,76</span></td></tr>
</table>
<div id="totalNota">
<div id="linhaTotal"><label>Valor a pagar R$:</label><span class="totalNumb txtMax">59,75</span></div>
</div>
<div id="infos"><li><strong>Emissão: </strong>26/12/2026 14:09:58</li></div>
</body></html>
''';

/// O que o site de SP manda quando não aceita o pedido (resposta 200).
const rejected =
    '<html><head><title>Request Rejected</title></head><body>'
    'The requested URL was rejected. Please consult with your '
    'administrator.<br><br>Your support ID is: 123</body></html>';

void main() {
  test('a página de SP com itens é reconhecida e lida', () {
    expect(receiptPageHasItems(spPage), isTrue);
    expect(receiptPageRejected(spPage), isFalse);
    final r = parseReceiptHtml(spPage);
    expect(r.items.map((i) => (i.name, i.totalCents)), [
      ('GELO CRF CLA', 1599),
      ('CAMARAO CIN', 4376),
    ]);
    expect(r.items.last.quantity, closeTo(1.02, 0.001));
    expect(r.totalCents, 5975);
    expect(r.date, DateTime(2026, 12, 26));
  });

  test('a recusa do site diz que a Sefaz recusou, não que faltam itens', () {
    expect(receiptPageHasItems(rejected), isFalse);
    expect(receiptPageRejected(rejected), isTrue);
    expect(
      () => parseReceiptHtml(rejected),
      throwsA(
        isA<ReceiptException>().having(
          (e) => e.message,
          'message',
          contains('recusou'),
        ),
      ),
    );
  });

  test('o texto do navegador vem entre aspas no Android', () {
    expect(browserText('"<html>a \\"b\\"</html>"'), '<html>a "b"</html>');
    expect(browserText('<html></html>'), '<html></html>');
    expect(browserText(null), '');
  });

  test('o link do QR Code de SP é aceito', () {
    final uri = receiptUri(
      'https://www.nfce.fazenda.sp.gov.br/qrcode?p=35261245543915022401650700000112731992288322|2|1|4|F76021611AD30FCD10214893B173A70853B1CD40',
    );
    expect(uri.host, 'www.nfce.fazenda.sp.gov.br');
    expect(uri.queryParameters['p'], startsWith('3526124554391502240165'));
  });
}
