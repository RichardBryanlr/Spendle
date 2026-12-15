import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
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
import 'package:spendle/features/bill_import/pdf_text.dart';
import 'package:spendle/features/bill_import/shared_file.dart';
import 'package:spendle/features/bill_import/xlsx_reader.dart';
import 'package:spendle/state/providers.dart';

// ---------------------------------------------------------------------------
// Excel no formato do Itaú (fatura aberta), com valores inventados.
// ---------------------------------------------------------------------------

String _esc(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

/// Monta um .xlsx. Cada célula é "texto", um número, ou (número, estilo).
/// O estilo 1 é data (dd/mm/yyyy), o 2 é dinheiro.
Uint8List buildXlsx(
  String sheetName,
  Map<int, Map<String, Object>> rows, {
  bool sharedStrings = true,
}) {
  final strings = <String>[];
  int stringIndex(String s) {
    final i = strings.indexOf(s);
    if (i >= 0) return i;
    strings.add(s);
    return strings.length - 1;
  }

  final sheet = StringBuffer(
    '<?xml version="1.0" encoding="UTF-8"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>',
  );
  for (final r in rows.entries) {
    sheet.write('<row r="${r.key}">');
    for (final c in r.value.entries) {
      final ref = '${c.key}${r.key}';
      final v = c.value;
      if (v is String) {
        if (sharedStrings) {
          sheet.write('<c r="$ref" t="s"><v>${stringIndex(v)}</v></c>');
        } else {
          sheet.write(
            '<c r="$ref" t="inlineStr"><is><t>${_esc(v)}</t></is></c>',
          );
        }
      } else if (v is num) {
        sheet.write('<c r="$ref"><v>$v</v></c>');
      } else if (v is (num, int)) {
        sheet.write('<c r="$ref" s="${v.$2}"><v>${v.$1}</v></c>');
      }
    }
    sheet.write('</row>');
  }
  sheet.write('</sheetData></worksheet>');

  final zip = Archive()
    ..add(
      ArchiveFile.string(
        'xl/workbook.xml',
        '<?xml version="1.0" encoding="UTF-8"?><workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets><sheet name="${_esc(sheetName)}" sheetId="1" r:id="rId1"></sheet></sheets></workbook>',
      ),
    )
    ..add(
      ArchiveFile.string(
        'xl/_rels/workbook.xml.rels',
        '<?xml version="1.0" encoding="UTF-8"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Target="worksheets/sheet1.xml" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet"></Relationship><Relationship Id="rId4" Target="/xl/sharedStrings.xml" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/sharedStrings"></Relationship></Relationships>',
      ),
    )
    ..add(
      ArchiveFile.string(
        'xl/styles.xml',
        '<?xml version="1.0" encoding="UTF-8"?><styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><numFmts count="2"><numFmt numFmtId="164" formatCode="[\$R\$-416]\\ #,##0.00;[\$R\$-416]\\ \\-#,##0.00"></numFmt><numFmt numFmtId="165" formatCode="dd/mm/yyyy"></numFmt></numFmts><cellXfs count="3"><xf numFmtId="0"></xf><xf numFmtId="165"></xf><xf numFmtId="164"></xf></cellXfs></styleSheet>',
      ),
    )
    ..add(ArchiveFile.string('xl/worksheets/sheet1.xml', sheet.toString()));
  if (sharedStrings) {
    zip.add(
      ArchiveFile.string(
        'xl/sharedStrings.xml',
        '<?xml version="1.0" encoding="UTF-8"?><sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">${strings.map((s) => s.startsWith('Importante') ? '<si><r><t>Importante:</t></r><r><t xml:space="preserve">${_esc(s.substring(11))}</t></r></si>' : '<si><t>${_esc(s)}</t></si>').join()}</sst>',
      ),
    );
  }
  return ZipEncoder().encodeBytes(zip);
}

/// Datas como o Excel guarda (dias desde 30/12/1899).
int serial(int y, int m, int d) =>
    DateTime.utc(y, m, d).difference(DateTime.utc(1899, 12, 30)).inDays;

/// O Excel da fatura aberta do Itaú: resumo, depois a tabela Data,
/// Lançamento, Parcelamento, Valor, Titularidade, Nome, Tipo do cartão,
/// Número final. Nome da loja completado com espaços, cidade e país.
Uint8List itauXlsx() => buildXlsx('Fatura aberta - Janeiro 2027', {
  3: {
    'F': 'Importante:\n\nEste arquivo é editável. A fatura oficial estará disponível na data de fechamento, em 25/12/2026.',
  },
  11: {'B': 'Demonstrativo de Lançamentos'},
  12: {
    'B': 'Fatura Aberta - Janeiro/2027',
    'F': 'Valor (parcial)',
    'I': 'Vencimento',
  },
  13: {'F': (512.34, 2), 'I': (serial(2027, 1, 1), 1)},
  16: {'B': 'Lançamentos'},
  17: {
    'B': 'Data',
    'C': 'Lançamento',
    'D': 'Parcelamento',
    'E': 'Valor',
    'F': 'Titularidade',
    'G': 'Nome',
    'H': 'Tipo do cartão',
    'I': 'Número final',
  },
  18: {
    'B': (serial(2026, 3, 23), 1),
    'C': 'LOJA EXEMPLO           SAO PAULO     BR',
    'D': 'Parcela 10 de 10',
    'E': (150.0, 2),
    'F': 'Titular',
    'G': 'CLIENTE EXEMPLO',
    'H': 'Cartão virtual',
    'I': '****0000',
  },
  19: {
    'B': (serial(2026, 12, 2), 1),
    'C': 'PADARIA BOM DIA        RECIFE        BR',
    'E': (12.5, 2),
    'F': 'Titular',
  },
  20: {
    'B': (serial(2026, 12, 5), 1),
    'C': 'POSTO CENTRAL          RECIFE        BR',
    'E': (200.0, 2),
    'F': 'Adicional',
  },
  21: {
    'B': (serial(2026, 12, 10), 1),
    'C': 'PAGAMENTO EFETUADO',
    'E': (-21.85, 2),
  },
  22: {
    'B': (serial(2026, 12, 8), 1),
    'C': 'FARMACIA SAUDE         RECIFE        BR',
    'D': 'Parcela 2 de 3',
    'E': (33.33, 2),
  },
  24: {'C': 'Subtotal  ', 'E': (373.98, 2)},
  28: {'B': 'Mais informações:'},
});

// ---------------------------------------------------------------------------
// PDF montado aqui: fonte Type0 (dois bytes por letra, como o Chrome e
// muitos bancos fazem), tabela ToUnicode, objetos dentro de um object
// stream e conteúdo comprimido.
// ---------------------------------------------------------------------------

Uint8List buildType0Pdf(List<(double, double, String)> texts) {
  final chars = <int>{for (final (_, _, t) in texts) ...t.runes}.toList();
  int code(int rune) => chars.indexOf(rune) + 1;
  String hex(int v) => v.toRadixString(16).padLeft(4, '0');

  final content = StringBuffer();
  for (final (x, y, t) in texts) {
    // Palavras separadas por ajuste no TJ, não por espaço.
    final words = t.split(' ');
    final parts = [
      for (var i = 0; i < words.length; i++) ...[
        '<${words[i].runes.map((r) => hex(code(r))).join()}>',
        if (i < words.length - 1) '-300',
      ],
    ];
    content.write('BT /F1 9 Tf 1 0 0 1 $x $y Tm [${parts.join(' ')}] TJ ET\n');
  }
  final cmap = StringBuffer(
    '/CIDInit /ProcSet findresource begin 12 dict begin begincmap\n'
    '1 begincodespacerange <0000> <FFFF> endcodespacerange\n'
    '${chars.length} beginbfchar\n',
  );
  for (final r in chars) {
    final utf16 = String.fromCharCode(r).codeUnits.map(hex).join();
    cmap.write('<${hex(code(r))}> <$utf16>\n');
  }
  cmap.write('endbfchar endcmap end end\n');

  final out = BytesBuilder();
  void write(String s) => out.add(latin1.encode(s));
  void stream(int n, String dict, List<int> data) {
    write('$n 0 obj\n<< $dict /Length ${data.length} >>\nstream\n');
    out.add(data);
    write('\nendstream\nendobj\n');
  }

  write('%PDF-1.7\n%\xE2\xE3\xCF\xD3\n');
  final zlib = const ZLibEncoder();
  stream(
    4,
    '/Filter /FlateDecode',
    zlib.encodeBytes(latin1.encode(content.toString())),
  );
  stream(7, '/Filter /FlateDecode', zlib.encodeBytes(latin1.encode('$cmap')));
  // Objetos 1, 2, 3, 5 e 6 dentro do object stream 8.
  final objs = {
    1: '<< /Type /Catalog /Pages 2 0 R >>',
    2: '<< /Type /Pages /Kids [3 0 R] /Count 1 /Resources << /Font << /F1 5 0 R >> >> >>',
    3: '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Contents 4 0 R >>',
    5: '<< /Type /Font /Subtype /Type0 /BaseFont /Exemplo /Encoding /Identity-H /DescendantFonts [6 0 R] /ToUnicode 7 0 R >>',
    6: '<< /Type /Font /Subtype /CIDFontType2 /BaseFont /Exemplo /DW 550 /W [1 [600 600] 3 10 500] >>',
  };
  final header = StringBuffer();
  final body = StringBuffer();
  for (final e in objs.entries) {
    header.write('${e.key} ${body.length} ');
    body.write('${e.value}\n');
  }
  final objStm = '$header\n$body';
  final first = header.length + 1;
  stream(
    8,
    '/Type /ObjStm /N ${objs.length} /First $first /Filter /FlateDecode',
    zlib.encodeBytes(latin1.encode(objStm)),
  );
  write('9 0 obj\n<< /Type /XRef /Root 1 0 R /Size 10 /W [1 2 1] >>\n');
  write('stream\n\nendstream\nendobj\nstartxref\n0\n%%EOF\n');
  return out.toBytes();
}

void main() {
  group('Excel', () {
    test('lê a planilha como texto, data e número', () {
      final sheets = readXlsx(itauXlsx());
      expect(sheets, hasLength(1));
      expect(sheets.first.name, 'Fatura aberta - Janeiro 2027');
      final header = sheets.first.rows.firstWhere((r) => r.contains('Data'));
      expect(header.sublist(1, 5), [
        'Data',
        'Lançamento',
        'Parcelamento',
        'Valor',
      ]);
      final first = sheets.first.rows.firstWhere(
        (r) => r.length > 1 && r[1] == '2026-03-23',
      );
      expect(first[4], '150');
      expect(sheets.first.rows.any((r) => r.contains('2027-01-01')), isTrue);
    });

    test('fatura aberta do Itaú', () {
      final bill = parseBillFile(
        itauXlsx(),
        fileName: 'Fatura_Itau_20261215-120000.xlsx',
      );
      expect(bill.format, BillFormat.xlsx);
      expect(bill.bank, 'Itaú');
      expect(bill.closingDate, DateTime(2026, 12, 25));
      expect(bill.dueDate, DateTime(2027, 1, 1));
      expect(bill.charges.map((l) => l.name), [
        'Loja Exemplo',
        'Padaria Bom Dia',
        'Posto Central',
        'Farmacia Saude',
      ]);
      final loja = bill.charges.first;
      expect(loja.date, DateTime(2026, 3, 23));
      expect(loja.cents, 15000);
      expect((loja.installment, loja.installments), (10, 10));
      expect(bill.charges.last.installment, 2);
      expect(bill.credits.single.cents, 2185);
      // Fechamento em 25/12: fatura de dezembro no Spendle, mesmo com a
      // compra parcelada sendo de março.
      expect(
        guessBillMonth(
          bill.lines,
          25,
          closingDate: bill.closingDate,
          dueDate: bill.dueDate,
        ),
        const YearMonth(2026, 12),
      );
    });

    test('planilha simples, com texto direto e datas em texto', () {
      final bytes = buildXlsx('Extrato', {
        1: {'A': 'Data', 'B': 'Descrição', 'C': 'Valor (R\$)'},
        2: {'A': '02/12/2026', 'B': 'MERCADO X', 'C': '-89,90'},
        3: {'A': '03/12/2026', 'B': 'LOJA Y PARC 02/05', 'C': '-50,00'},
        4: {'A': '05/12/2026', 'B': 'Pagamento de fatura', 'C': '300,00'},
      }, sharedStrings: false);
      final bill = parseBillFile(bytes, fileName: 'extrato.xlsx');
      expect(bill.charges.map((l) => (l.name, l.cents)), [
        ('Mercado X', 8990),
        ('Loja Y', 5000),
      ]);
      expect(bill.charges.last.installments, 5);
      expect(bill.credits.single.cents, 30000);
    });

    test('próximas faturas ficam de fora', () {
      final bytes = buildXlsx('Fatura', {
        1: {'A': 'Data', 'B': 'Lançamento', 'C': 'Valor'},
        2: {'A': '02/12/2026', 'B': 'MERCADO X', 'C': 10},
        3: {'B': 'Compras parceladas - próximas faturas'},
        4: {'A': '02/12/2026', 'B': 'LOJA Y 03/05', 'C': 50},
      });
      final bill = parseBillFile(bytes, fileName: 'fatura.xlsx');
      expect(bill.charges.map((l) => l.name), ['Mercado X']);
    });

    test('.xls antigo e zip qualquer dão aviso', () {
      expect(
        () => parseBillFile(
          Uint8List.fromList([0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0, 0]),
          fileName: 'fatura.xls',
        ),
        throwsA(
          isA<BillParseException>().having(
            (e) => e.message,
            'message',
            contains('.xls'),
          ),
        ),
      );
      final zip = ZipEncoder().encodeBytes(
        Archive()..add(ArchiveFile.string('foto.txt', 'oi')),
      );
      expect(
        () => parseBillFile(zip, fileName: 'x.zip'),
        throwsA(isA<BillParseException>()),
      );
    });
  });

  group('PDF', () {
    Uint8List fixture(String name) =>
        File('test/fixtures/bill_import/$name').readAsBytesSync();

    test('Itaú: duas colunas, internacional e próximas faturas', () {
      final bill = parseBillFile(
        fixture('itau_fatura.pdf'),
        fileName: 'fatura.pdf',
      );
      expect(bill.format, BillFormat.pdf);
      expect(bill.bank, 'Itaú');
      expect(bill.dueDate, DateTime(2027, 1, 1));
      final charges = {for (final l in bill.charges) l.name: l};
      expect(charges.keys.toSet(), {
        'Loja De Exemplo',
        'Padaria Bom Dia',
        'Posto Central',
        'Farmacia Saude',
        'Mercado Da Esquina',
        'Uber *trip',
        'Livraria Leitura',
        'Steam Games',
        'Iof Transacao Exterior',
      });
      expect(charges['Loja De Exemplo']!.date, DateTime(2026, 3, 23));
      expect(charges['Loja De Exemplo']!.installment, 10);
      expect(charges['Farmacia Saude']!.installments, 3);
      expect(charges['Livraria Leitura']!.cents, 123456);
      // Dólar e real na mesma linha: vale o real.
      expect(charges['Steam Games']!.cents, 5230);
      expect(bill.credits.map((l) => l.cents).toSet(), {2185, 1000});
      expect(
        guessBillMonth(bill.lines, 25, dueDate: bill.dueDate),
        const YearMonth(2026, 12),
      );
    });

    test('Nubank: "21 NOV", final do cartão e R\$', () {
      final bill = parseBillFile(
        fixture('nubank_fatura.pdf'),
        fileName: 'Nubank_2026-12-28.pdf',
      );
      expect(bill.bank, 'Nubank');
      expect(bill.dueDate, DateTime(2026, 12, 28));
      expect(bill.charges.map((l) => (l.name, l.cents)), [
        ('Mlp*Lojaexemplo', 5214),
        ('Tiktok Shop', 20967),
        ('Paes e Doces', 343),
        ('Mercado Bom Preço', 41290),
        ('99Food', 4465),
        ('Livraria Exemplo', 100200),
      ]);
      expect(bill.charges.first.date, DateTime(2026, 11, 21));
      expect(bill.charges[1].installments, 3);
      expect(bill.credits, hasLength(2));
    });

    test('fonte Type0 com ToUnicode e object stream', () {
      final bytes = buildType0Pdf([
        (40, 800, 'Vencimento 05/01/2027'),
        (40, 760, '28/12 Café São João 18,90'),
        (300, 760, '02/01 Ótica Visão 03/10 99,00'),
        (40, 740, '30/12 Mercado 1.050,00'),
      ]);
      final lines = pdfTextLines(bytes);
      expect(lines.first, 'Vencimento 05/01/2027');
      expect(lines[1], startsWith('28/12 Café São João 18,90'));
      expect(lines[1], contains('02/01 Ótica Visão 03/10 99,00'));
      final bill = parseBillFile(bytes, fileName: 'fatura.pdf');
      expect(bill.charges.map((l) => (l.date, l.name, l.cents)), [
        (DateTime(2026, 12, 28), 'Café São João', 1890),
        (DateTime(2027, 1, 2), 'Ótica Visão', 9900),
        (DateTime(2026, 12, 30), 'Mercado', 105000),
      ]);
      expect(bill.charges[1].installment, 3);
    });

    test('linhas de resumo não viram compra', () {
      final bill = parsePdfLines([
        'Vencimento 10/01/2027 Total R\$ 99,00',
        'TRANSAÇÕES DE 21 NOV A 21 DEZ R\$ 99,00',
        '05/12 PADARIA 9,00',
        'Total dos lançamentos atuais 99,00',
        '06/12 SALDO ANTERIOR 90,00',
      ]);
      expect(bill.lines.map((l) => l.name), ['Padaria']);
      expect(bill.lines.single.date, DateTime(2026, 12, 5));
    });

    test('PDF protegido ou sem texto dá aviso', () {
      final locked = latin1.encode(
        '%PDF-1.4\n1 0 obj << /Type /Catalog >> endobj\ntrailer << /Root 1 0 R /Encrypt 2 0 R >>\n',
      );
      expect(
        () => parseBillFile(Uint8List.fromList(locked), fileName: 'a.pdf'),
        throwsA(
          isA<BillParseException>().having(
            (e) => e.message,
            'message',
            contains('senha'),
          ),
        ),
      );
      final empty = buildType0Pdf([(40, 800, '...')]);
      expect(
        () => parseBillFile(empty, fileName: 'b.pdf'),
        throwsA(
          isA<BillParseException>().having(
            (e) => e.message,
            'message',
            contains('imagem'),
          ),
        ),
      );
    });
  });

  group('fatura do mês', () {
    BillLine line(DateTime d, {int? x, int? y}) => BillLine(
      date: d,
      description: '',
      name: 'x',
      cents: 100,
      installment: x,
      installments: y,
    );

    test('vencimento sem fechamento: uma semana antes', () {
      expect(
        guessBillMonth([], 5, dueDate: DateTime(2027, 1, 5)),
        const YearMonth(2026, 12),
      );
      expect(
        guessBillMonth([], 5, dueDate: DateTime(2026, 12, 28)),
        const YearMonth(2026, 12),
      );
    });

    test('só parcelas com a data da compra original', () {
      expect(
        guessBillMonth([line(DateTime(2026, 3, 23), x: 10, y: 10)], 25),
        const YearMonth(2026, 12),
      );
      // Com compras à vista, as parcelas não contam.
      expect(
        guessBillMonth([
          line(DateTime(2026, 3, 23), x: 10, y: 10),
          line(DateTime(2026, 12, 2)),
        ], 25),
        const YearMonth(2026, 12),
      );
    });
  });

  testWidgets('tela abre o Excel do Itaú', (tester) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await initializeDateFormatting('pt_BR');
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
                        file: PickedFile(
                          'Fatura_Itau_20261215-120000.xlsx',
                          itauXlsx(),
                        ),
                        pick: () async => null,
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
    expect(find.textContaining('Excel'), findsWidgets);
    expect(find.text('Cartão: Itaú'), findsOneWidget);
    // O fechamento do arquivo (25/12) vale mais que o dia salvo no cartão.
    expect(find.text('Fatura de dezembro de 2026'), findsOneWidget);
    expect(find.text('10/10'), findsOneWidget);
    await tester.tap(find.textContaining('Adicionar 4 compras'));
    await tester.pumpAndSettle();
    final expenses = await repo.expenses.watchAll().first;
    final oneOffs = await repo.oneOffs.watchAll().first;
    final loja = expenses.firstWhere((e) => e.name == 'Loja Exemplo');
    expect(loja.cardId, 'itau');
    expect(expenses, hasLength(2));
    expect(oneOffs, hasLength(2));
    expect(oneOffs.every((o) => o.month == const YearMonth(2026, 12)), isTrue);
  });
}
