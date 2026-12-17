import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:spendle/core/household_split.dart';
import 'package:spendle/core/insights.dart';
import 'package:spendle/core/month_summary.dart';
import 'package:spendle/core/year_month.dart';
import 'package:spendle/data/models/models.dart';
import 'package:spendle/features/receipts/nfce.dart';
import 'package:spendle/features/shopping/product_memory.dart';

HouseholdMember member(String id, int income) => HouseholdMember(
  id: id,
  householdId: 'h',
  userId: id,
  displayName: id,
  incomeCents: income,
);

void main() {
  setUpAll(() => initializeDateFormatting('pt_BR'));

  group('divisão da casa', () {
    test('sem divisão: cada um paga o que lançou', () {
      final s = HouseholdSplit.compute(
        mode: SplitMode.none,
        totalCents: 250000,
        members: [member('filho', 500000), member('mae', 0)],
        authoredCents: {'filho': 220000, 'mae': 30000, 'saiu': 5000},
      );
      expect(s.shareOf('filho'), 220000);
      expect(s.shareOf('mae'), 30000);
      expect(s.shares.containsKey('saiu'), isFalse);
      expect(s.leisurePerPersonCents, isNull);
    });

    test('partes iguais distribui os centavos que sobram', () {
      final s = HouseholdSplit.compute(
        mode: SplitMode.equal,
        totalCents: 1001,
        members: [member('a', 0), member('b', 0)],
      );
      expect(s.shareOf('a') + s.shareOf('b'), 1001);
      expect((s.shareOf('a') - s.shareOf('b')).abs(), 1);
    });

    test('proporcional: quem ganha mais paga mais', () {
      final s = HouseholdSplit.compute(
        mode: SplitMode.proportional,
        totalCents: 300000,
        members: [member('a', 600000), member('b', 300000)],
      );
      expect(s.shareOf('a'), 200000);
      expect(s.shareOf('b'), 100000);
    });

    test('proporcional sem renda informada vira partes iguais', () {
      final s = HouseholdSplit.compute(
        mode: SplitMode.proportional,
        totalCents: 1000,
        members: [member('a', 0), member('b', 0)],
      );
      expect(s.shareOf('a'), 500);
    });

    test('renda junta: sobra dividida igualmente para o lazer', () {
      final s = HouseholdSplit.compute(
        mode: SplitMode.pooled,
        totalCents: 500000,
        members: [member('a', 700000), member('b', 300000)],
      );
      // Renda 10 mil, casa 5 mil: sobram 5 mil, 2.500 para cada.
      expect(s.leisurePerPersonCents, 250000);
      expect(s.shareOf('a'), 450000);
      expect(s.shareOf('b'), 50000);
      expect(s.shareOf('a') + s.shareOf('b'), 500000);
    });
  });

  group('nota fiscal', () {
    const page = '''
<html><body>
<div class="txtCenter"><div id="u20" class="txtTopo">SUPERMERCADO BOM PRECO LTDA</div></div>
<table id="tabResult">
 <tr id="Item + 1"><td>
   <span class="txtTit">CAFE PILAO 500G</span>
   <span class="RCod">(Código: 7896089011234 )</span><br>
   <span class="Rqtd"><strong>Qtde.:</strong>2</span>
   <span class="RUN"><strong>UN: </strong>UN</span>
   <span class="RvlUnit"><strong>Vl. Unit.:</strong>&nbsp;18,9</span>
 </td><td class="txtTit noWrap">Vl. Total<br><span class="valor">37,80</span></td></tr>
 <tr id="Item + 2"><td>
   <span class="txtTit">BANANA PRATA KG</span>
   <span class="RCod">(Código: 123 )</span><br>
   <span class="Rqtd"><strong>Qtde.:</strong>1,235</span>
   <span class="RvlUnit"><strong>Vl. Unit.:</strong>&nbsp;6,99</span>
 </td><td><span class="valor">8,63</span></td></tr>
</table>
<div id="totalNota">
 <div id="linhaTotal"><label>Valor total R\$:</label><span class="totalNumb">46,43</span></div>
 <div id="linhaTotal" class="linhaShade"><label>Valor a pagar R\$:</label><span class="totalNumb txtMax">45,00</span></div>
</div>
<div id="infos"><li><strong>Emissão: </strong>14/12/2026 10:22:33</li></div>
</body></html>''';

    test('lê loja, itens, total pago e data', () {
      final r = parseReceiptHtml(page);
      expect(r.store, 'SUPERMERCADO BOM PRECO LTDA');
      expect(r.items, hasLength(2));
      expect(r.items[0].name, 'CAFE PILAO 500G');
      expect(r.items[0].quantity, 2);
      expect(r.items[0].unitCents, 1890);
      expect(r.items[0].totalCents, 3780);
      expect(r.items[1].quantity, closeTo(1.235, 0.0001));
      expect(r.totalCents, 4500);
      expect(r.date, DateTime(2026, 12, 14));
    });

    test('só aceita links da Sefaz', () {
      expect(
        () => receiptUri('https://example.com/x'),
        throwsA(isA<ReceiptException>()),
      );
      expect(
        receiptUri('https://www.nfce.fazenda.sp.gov.br/qrcode?p=1').host,
        endsWith('.gov.br'),
      );
    });

    test('código de barras válido', () {
      expect(isValidGtin('7891000315507'), isTrue);
      expect(isValidGtin('7891000315508'), isFalse);
      expect(isValidGtin('123'), isFalse);
    });

    test('nome da lista casa com o nome abreviado da nota', () {
      expect(namesMatch('Café Pilão', 'CAFE PILAO 500G'), isTrue);
      expect(namesMatch('Leite integral', 'LEITE INTEG ITALAC 1L'), isTrue);
      expect(namesMatch('Arroz', 'FEIJAO CARIOCA 1KG'), isFalse);
    });
  });

  group('resumo inteligente', () {
    const settings = UserSettings(
      id: 'u',
      salaryCents: 500000,
      reserveCents: 50000,
    );
    final now = YearMonth(2026, 12);
    final expenses = [
      Expense(
        id: '1',
        name: 'Aluguel',
        amountCents: 200000,
        startMonth: const YearMonth(2026, 1),
      ),
      Expense(
        id: '2',
        name: 'Celular',
        amountCents: 30000,
        startMonth: const YearMonth(2026, 3),
        installments: 10,
      ),
    ];
    MonthSummary summary(YearMonth m) => MonthSummary.compute(
      month: m,
      settings: settings,
      allExpenses: expenses,
      allOneOffs: const [],
      vouchers: const [],
      allVoucherExpenses: const [],
    );

    test('parcela que termina e quanto vai sobrar', () {
      final list = buildInsights(
        InsightInput(
          month: now,
          today: DateTime(2026, 12, 10),
          summaryFor: summary,
          personalExpenses: expenses,
          cards: const [],
          products: const [],
        ),
      );
      final titles = list.map((i) => i.title).join(' | ');
      expect(titles, contains('1 parcela termina este mês'));
      expect(titles, contains('Vai sobrar'));
    });

    test('produto que subiu de preço', () {
      final p = const Product(
        id: 'p',
        name: 'Café',
        lastPriceCents: 1800,
      ).withNewPrice(2100, on: DateTime(2026, 12, 1));
      expect(p.priceChangeCents, 300);
      final list = buildInsights(
        InsightInput(
          month: now,
          today: DateTime(2026, 12, 10),
          summaryFor: summary,
          personalExpenses: expenses,
          cards: const [],
          products: [p],
        ),
      );
      expect(list.any((i) => i.title.contains('subiu de preço')), isTrue);
    });
  });
}
