import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spendle/core/year_month.dart';
import 'package:spendle/data/models/models.dart';
import 'package:spendle/data/repositories/spendle_repository.dart';
import 'package:spendle/features/bill_import/bill_import.dart';
import 'package:spendle/features/bill_import/bill_import_screen.dart';
import 'package:spendle/features/bill_import/bill_parser.dart';
import 'package:spendle/features/bill_import/shared_file.dart';
import 'package:spendle/state/providers.dart';

/// Fatura de dezembro de 2026 do Nubank, como nas fotos do app (formato do
/// CSV suposto: date,title,amount).
const nubankCsv = '''date,title,amount
2026-12-14,Paesedoceslas,5.50
2026-12-11,99Food - NuPay,11.97
2026-12-10,99Food - NuPay,44.65
2026-12-06,Paes e Doces Las,5.78
2026-12-03,Microsoft*Subscription,76.90
2026-12-02,57891084nurrielly,36.00
2026-11-30,Paes e Doces Las,11.16
2026-11-27,Isabela Presentes,22.95
2026-11-24,Google Claude By Anth,110.00
2026-11-23,Paesedoceslas,3.43
2026-11-23,Mp *Thaisdiasconf,29.99
2026-11-22,Anthropic* Claude Sub,114.40
2026-11-22,Tiktok Shop - Parcela 1/3,209.67
2026-11-22,Amazon - Parcela 1/12,277.74
2026-11-22,Mercadolivre*Mercadol - Parcela 1/10,218.48
2026-11-22,IOF de compra internacional,4.00
2026-11-21,Paesedoceslas,11.16
2026-11-21,Ebn *Tiktok Shop - Parcela 9/10,8.47
2026-11-21,Mlp *Kabum-Kabum - Parcela 10/10,399.01
2026-11-21,Manasses Otica - Parcela 4/10,150.00
2026-11-21,Amazonmktplc*Wxlopes - Parcela 6/7,52.14
2026-11-21,Shopee *Sanlipresentes - Parcela 9/9,11.29
2026-11-21,Pagamento recebido,-145.41
''';

/// O mesmo, em OFX antigo (sem tags de fechamento), com as compras
/// negativas como no OFX de cartão.
const nubankOfx = '''OFXHEADER:100
DATA:OFXSGML
VERSION:102
CHARSET:1252

<OFX>
<SIGNONMSGSRSV1><SONRS><FI><ORG>NU PAGAMENTOS S.A.<FID>260</FI></SONRS></SIGNONMSGSRSV1>
<CREDITCARDMSGSRSV1><CCSTMTTRNRS><CCSTMTRS>
<BANKTRANLIST>
<DTSTART>20261121000000[-3:BRT]
<DTEND>20261214000000[-3:BRT]
<STMTTRN>
<TRNTYPE>DEBIT
<DTPOSTED>20261121000000[-3:BRT]
<TRNAMT>-399.01
<FITID>a1
<MEMO>Mlp *Kabum-Kabum - Parcela 10/10
</STMTTRN>
<STMTTRN>
<TRNTYPE>DEBIT
<DTPOSTED>20261203000000[-3:BRT]
<TRNAMT>-76.90
<FITID>a2
<MEMO>Microsoft*Subscription
</STMTTRN>
<STMTTRN>
<TRNTYPE>CREDIT
<DTPOSTED>20261121000000[-3:BRT]
<TRNAMT>145.41
<FITID>a3
<MEMO>Pagamento recebido
</STMTTRN>
</BANKTRANLIST>
</CCSTMTRS></CCSTMTTRNRS></CREDITCARDMSGSRSV1>
</OFX>
''';

Uint8List bytesOf(String s) => Uint8List.fromList(utf8.encode(s));

void main() {
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await initializeDateFormatting('pt_BR');
  });

  group('valores e datas', () {
    test('valores em vários formatos', () {
      expect(parseAmountCents('399.01'), 39901);
      expect(parseAmountCents('399,01'), 39901);
      expect(parseAmountCents('1.234,56'), 123456);
      expect(parseAmountCents('1,234.56'), 123456);
      expect(parseAmountCents(r'R$ -145,41'), -14541);
      expect(parseAmountCents('-145.41'), -14541);
      expect(parseAmountCents('(12.00)'), -1200);
      expect(parseAmountCents('12,00 C'), -1200);
      expect(parseAmountCents('12,00 D'), 1200);
      expect(parseAmountCents('1.234'), 123400);
      expect(parseAmountCents('12.5'), 1250);
      expect(parseAmountCents('abc'), isNull);
      expect(parseAmountCents(''), isNull);
    });

    test('datas em vários formatos', () {
      expect(parseBillDate('2026-11-21'), DateTime(2026, 11, 21));
      expect(parseBillDate('21/11/2026'), DateTime(2026, 11, 21));
      expect(parseBillDate('21/11/26'), DateTime(2026, 11, 21));
      expect(parseBillDate('20261121000000[-3:BRT]'), DateTime(2026, 11, 21));
      expect(parseBillDate('31/02/2026'), isNull);
      expect(parseBillDate('Data'), isNull);
    });

    test('parcela tirada do nome', () {
      expect(splitInstallment('Mlp *Kabum-Kabum - Parcela 10/10'), (
        'Mlp *Kabum-Kabum',
        10,
        10,
      ));
      expect(splitInstallment('LOJA X PARC 03/12'), ('Loja X', 3, 12));
      expect(splitInstallment('MAGAZINE LUIZA 02/05'), (
        'Magazine Luiza',
        2,
        5,
      ));
      // "21/11" no fim não é parcela (21 > 11).
      expect(splitInstallment('Posto 21/11'), ('Posto 21/11', null, null));
      expect(splitInstallment('IOF de compra internacional'), (
        'IOF de compra internacional',
        null,
        null,
      ));
    });
  });

  group('leitura do arquivo', () {
    test('CSV do Nubank', () {
      final bill = parseBillFile(bytesOf(nubankCsv), fileName: 'fatura.csv');
      expect(bill.format, BillFormat.csv);
      expect(bill.bank, 'Nubank');
      expect(bill.charges, hasLength(22));
      expect(bill.credits.single.name, 'Pagamento recebido');
      expect(bill.credits.single.cents, 14541);
      final kabum = bill.charges.firstWhere((l) => l.name.contains('Kabum'));
      expect(kabum.name, 'Mlp *Kabum-Kabum');
      expect((kabum.installment, kabum.installments), (10, 10));
      expect(kabum.cents, 39901);
      final iof = bill.charges.firstWhere((l) => l.name.startsWith('IOF'));
      expect(iof.isInstallment, isFalse);
      expect(iof.cents, 400);
      final total = bill.charges.fold<int>(0, (s, l) => s + l.cents);
      expect(total, 181469);
    });

    test('CSV com ponto e vírgula, data dd/mm/aaaa e vírgula decimal', () {
      const csv =
          'Data;Lançamento;Valor\n'
          '21/11/2026;"LOJA A; CENTRO";1.234,56\n'
          '22/11/2026;PAGAMENTO EFETUADO;-500,00\n';
      final bill = parseBillText(csv);
      expect(bill.charges.single.name, 'Loja A; Centro');
      expect(bill.charges.single.cents, 123456);
      expect(bill.credits.single.cents, 50000);
    });

    test('CSV de extrato com compras negativas', () {
      const csv =
          'Data,Valor,Identificador,Descrição\n'
          '01/12/2026,-30.00,x1,Compra no débito - Padaria\n'
          '02/12/2026,-12.00,x2,Compra no débito - Uber\n'
          '03/12/2026,100.00,x3,Transferência recebida\n';
      final bill = parseBillText(csv);
      expect(bill.charges.map((l) => l.cents), [3000, 1200]);
      expect(bill.credits.single.cents, 10000);
    });

    test('OFX do Nubank (SGML)', () {
      final bill = parseBillFile(bytesOf(nubankOfx));
      expect(bill.format, BillFormat.ofx);
      expect(bill.bank, 'Nubank');
      expect(bill.charges, hasLength(2));
      expect(bill.charges.first.installment, 10);
      expect(bill.charges.last.cents, 7690);
      expect(bill.credits.single.cents, 14541);
    });

    test('OFX em XML, com NAME e MEMO, de outro banco', () {
      const ofx = '''<?xml version="1.0" encoding="UTF-8"?>
<OFX><SIGNONMSGSRSV1><SONRS><FI><ORG>Banco Itau</ORG></FI></SONRS></SIGNONMSGSRSV1>
<BANKTRANLIST>
<STMTTRN><TRNTYPE>DEBIT</TRNTYPE><DTPOSTED>20261105</DTPOSTED><TRNAMT>-89.90</TRNAMT><NAME>RESTAURANTE &amp; BAR</NAME><MEMO>RESTAURANTE &amp; BAR</MEMO></STMTTRN>
<STMTTRN><TRNTYPE>DEBIT</TRNTYPE><DTPOSTED>20261106</DTPOSTED><TRNAMT>-50.00</TRNAMT><NAME>MAGAZINE 02/05</NAME></STMTTRN>
</BANKTRANLIST></OFX>''';
      final bill = parseBillText(ofx);
      expect(bill.bank, 'Itaú');
      expect(bill.charges.first.name, 'Restaurante & Bar');
      expect(bill.charges.last.installment, 2);
      expect(bill.charges.last.installments, 5);
    });

    test('arquivo que não é fatura', () {
      expect(
        () => parseBillText('oi, tudo bem?\nnada aqui'),
        throwsA(isA<BillParseException>()),
      );
      expect(
        () => parseBillFile(Uint8List(0)),
        throwsA(isA<BillParseException>()),
      );
    });

    test('Latin-1 também é lido', () {
      final bytes = Uint8List.fromList(
        latin1.encode('date,title,amount\n2026-12-01,Padaria São João,5.00\n'),
      );
      expect(parseBillFile(bytes).charges.single.name, 'Padaria São João');
    });
  });

  group('fatura e lançamentos', () {
    final bill = parseBillText(nubankCsv);
    const dec = YearMonth(2026, 12);

    test('mês da fatura pelas datas, mesmo com o fechamento um dia fora', () {
      expect(guessBillMonth(bill.lines, 21), dec);
      expect(guessBillMonth(bill.lines, 22), dec);
      expect(guessBillMonth(bill.lines, 20), dec);
    });

    var n = 0;
    String id() => 'i${n++}';

    test('parcela 10/10 vira despesa que termina nesta fatura', () {
      final items = buildImportItems(
        lines: bill.lines,
        billMonth: dec,
        cardId: 'nu',
        expenses: const [],
        oneOffs: const [],
        newId: id,
      );
      expect(items, hasLength(22));
      expect(items.every((i) => i.selected), isTrue);
      final kabum = items.firstWhere((i) => i.name.contains('Kabum'));
      final e = recordForItem(
        kabum,
        id: 'k',
        billMonth: dec,
        cardId: 'nu',
        companyId: null,
      ) as Expense;
      expect(e.startMonth, const YearMonth(2026, 3));
      expect(e.installments, 10);
      expect(e.amountCents, 39901);
      expect(e.installmentLabel(dec), '10/10');
      expect(e.appearsIn(dec.next), isFalse);
      // As faturas de março a novembro já fecharam.
      expect(e.paidMonths, hasLength(9));
      expect(e.isPaidIn(dec), isFalse);

      final ml = items.firstWhere((i) => i.name.startsWith('Mercadolivre'));
      final first = recordForItem(
        ml,
        id: 'm',
        billMonth: dec,
        cardId: 'nu',
        companyId: null,
      ) as Expense;
      expect(first.startMonth, dec);
      expect(first.installmentLabel(const YearMonth(2027, 9)), '10/10');
      expect(first.purchaseDate, DateTime(2026, 11, 22));
      expect(first.paidMonths, isEmpty);

      final iof = items.firstWhere((i) => i.name.startsWith('IOF'));
      final o = recordForItem(
        iof,
        id: 'o',
        billMonth: dec,
        cardId: 'nu',
        companyId: 'emp',
      ) as OneOffExpense;
      expect(o.month, dec);
      expect(o.amountCents, 400);
      expect(o.cardId, 'nu');
      expect(o.companyId, 'emp');
    });

    test('o que já está no Spendle vem desmarcado', () {
      final items = buildImportItems(
        lines: bill.lines,
        billMonth: dec,
        cardId: 'nu',
        expenses: [
          // Assinatura lançada como despesa mensal no cartão.
          const Expense(
            id: 'ms',
            name: 'Microsoft 365',
            amountCents: 7690,
            startMonth: YearMonth(2026, 1),
            cardId: 'nu',
          ),
          // Parcelado lançado à mão, sem cartão, com o mesmo nome.
          const Expense(
            id: 'tk',
            name: 'TikTok Shop',
            amountCents: 20967,
            startMonth: YearMonth(2026, 12),
            installments: 3,
          ),
          // Outro cartão: não conta.
          const Expense(
            id: 'other',
            name: 'Amazon',
            amountCents: 27774,
            startMonth: YearMonth(2026, 12),
            installments: 12,
            cardId: 'itau',
          ),
        ],
        oneOffs: const [
          // Veio pelas notificações: no mês da compra (novembro).
          OneOffExpense(
            id: 'pd',
            month: YearMonth(2026, 11),
            name: 'PAES E DOCES',
            amountCents: 1116,
            cardId: 'nu',
          ),
          // Lançado à mão no mês da fatura.
          OneOffExpense(
            id: 'ff',
            month: YearMonth(2026, 12),
            name: '99Food',
            amountCents: 4465,
            cardId: 'nu',
          ),
          // Sem cartão e nome diferente: não conta.
          OneOffExpense(
            id: 'x',
            month: YearMonth(2026, 12),
            name: 'Farmácia',
            amountCents: 3600,
          ),
        ],
        newId: id,
      );
      final dupes = {
        for (final i in items)
          if (i.isDuplicate) i.name: i.duplicateOf,
      };
      expect(dupes['Microsoft*Subscription'], 'Microsoft 365');
      expect(dupes['Tiktok Shop'], 'TikTok Shop');
      expect(dupes['Amazon'], isNull);
      expect(dupes['57891084nurrielly'], isNull);
      expect(
        items.where((i) => i.name == '99Food - NuPay' && i.isDuplicate),
        hasLength(1),
      );
      // Duas compras de R$ 11,16 e uma lançada: só uma vem desmarcada.
      expect(
        items.where((i) => i.cents == 1116 && i.isDuplicate),
        hasLength(1),
      );
      expect(
        items.where((i) => i.isDuplicate).every((i) => !i.selected),
        isTrue,
      );
      expect(
        items.where((i) => !i.isDuplicate).every((i) => i.selected),
        isTrue,
      );
    });

    test('valores perto e nomes parecidos', () {
      expect(amountsClose(10000, 10001), isTrue);
      expect(amountsClose(10000, 10100), isTrue);
      expect(amountsClose(10000, 10200), isFalse);
      expect(amountsClose(550, 578), isFalse);
      expect(namesSimilar('Paesedoceslas', 'Paes e Doces Las'), isTrue);
      expect(namesSimilar('Mlp *Kabum-Kabum', 'Kabum'), isTrue);
      expect(namesSimilar('Isabela Presentes', 'Uber'), isFalse);
    });
  });

  group('tela', () {
    Future<SpendleRepository> pump(
      WidgetTester tester, {
      PickedFile? file,
      Future<PickedFile?> Function()? pick,
    }) async {
      tester.view.physicalSize = const Size(430, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final repo = SpendleRepository.memory();
      await repo.cards.upsert(
        const SpendleCard(id: 'nu', name: 'Nubank', closingDay: 21),
      );
      await repo.cards.upsert(
        const SpendleCard(id: 'itau', name: 'Itaú', closingDay: 5),
      );
      await repo.oneOffs.upsert(
        const OneOffExpense(
          id: 'ff',
          month: YearMonth(2026, 12),
          name: '99Food',
          amountCents: 4465,
          cardId: 'nu',
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [repositoryProvider.overrideWithValue(repo)],
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => BillImportScreen(
                          file: file,
                          pick: pick ?? () async => null,
                        ),
                      ),
                    ),
                    child: const Text('abrir'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      return repo;
    }

    testWidgets('arquivo compartilhado: revisa e adiciona', (tester) async {
      final repo = await pump(
        tester,
        file: PickedFile('Nubank_2026-12-22.csv', bytesOf(nubankCsv)),
      );
      expect(find.text('Cartão: Nubank'), findsOneWidget);
      expect(find.text('Fatura de dezembro de 2026'), findsOneWidget);
      expect(find.textContaining('parece ser "99Food"'), findsOneWidget);
      final list = find.descendant(
        of: find.byType(ListView),
        matching: find.byType(Scrollable),
      );
      await tester.scrollUntilVisible(
        find.text('10/10'),
        300,
        scrollable: list,
      );
      await tester.scrollUntilVisible(
        find.text('Pagamento recebido · 21 de nov.'),
        300,
        scrollable: list,
      );
      // 22 compras, uma já no Spendle.
      expect(find.textContaining('Adicionar 21 compras'), findsOneWidget);

      await tester.tap(find.textContaining('Adicionar 21 compras'));
      await tester.pumpAndSettle();
      final expenses = await repo.expenses.watchAll().first;
      final oneOffs = await repo.oneOffs.watchAll().first;
      // 8 parceladas; 13 avulsos novos mais o 99Food que já estava.
      expect(expenses, hasLength(8));
      expect(oneOffs, hasLength(1 + 13));
      expect(
        oneOffs.every((o) => o.month == const YearMonth(2026, 12)),
        isTrue,
      );
      expect(expenses.every((e) => e.cardId == 'nu'), isTrue);
      expect(find.byType(BillImportScreen), findsNothing);
    });

    testWidgets('escolher arquivo, trocar parcela e cartão', (tester) async {
      await pump(
        tester,
        pick: () async => PickedFile('fatura.ofx', bytesOf(nubankOfx)),
      );
      expect(find.text('Traga a fatura do banco'), findsOneWidget);
      await tester.tap(find.text('Escolher arquivo'));
      await tester.pumpAndSettle();
      expect(find.text('Microsoft*Subscription'), findsOneWidget);

      // O avulso vira "parcela 2 de 6".
      await tester.tap(find.text('Avulso'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Parcelado'));
      await tester.pumpAndSettle();
      final fields = find.byType(EditableText);
      await tester.enterText(fields.at(0), '2');
      await tester.enterText(fields.at(1), '6');
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.text('2/6'), findsOneWidget);

      // Trocar de cartão mantém a mudança.
      await tester.tap(find.text('Cartão: Nubank'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Itaú'));
      await tester.pumpAndSettle();
      expect(find.text('Cartão: Itaú'), findsOneWidget);
      expect(find.text('2/6'), findsOneWidget);
    });

    testWidgets('arquivo que não é fatura mostra o aviso', (tester) async {
      await pump(tester, file: PickedFile('foto.jpg', bytesOf('nada')));
      expect(
        find.text('Não achei as colunas de data e valor neste arquivo.'),
        findsOneWidget,
      );
      expect(find.text('Escolher arquivo'), findsOneWidget);
    });
  });
}
