/// Leitura do arquivo da fatura que o banco exporta (CSV, OFX, Excel ou
/// PDF).
///
/// O Nubank deixa baixar a fatura (até a aberta) em CSV e em OFX. O Itaú
/// exporta em Excel (.xlsx) enquanto a fatura está aberta e em PDF depois
/// que ela fecha. Este leitor não depende de um formato exato:
///
/// - CSV: separado por vírgula ou ponto e vírgula, com ou sem aspas, com o
///   cabeçalho em português ou inglês (data/date, descrição/title/histórico,
///   valor/amount). O do Nubank, até onde se sabe, é `date,title,amount`
///   com a data em `AAAA-MM-DD`, ponto decimal, compras positivas e o
///   pagamento negativo. Datas `dd/mm/aaaa` e valores `1.234,56` também
///   são aceitos.
/// - OFX: as transações (`<STMTTRN>`), no formato antigo (SGML, sem tags de
///   fechamento) ou em XML.
/// - Excel (.xlsx): a aba é lida como uma tabela, com o cabeçalho em
///   qualquer linha (o do Itaú vem depois de um resumo: Data, Lançamento,
///   Parcelamento, Valor...). A coluna de parcelamento ("Parcela 3 de 10")
///   entra junto com a descrição. O .xls antigo não é lido.
/// - PDF com texto: cada linha que começa com uma data ("22/03" ou
///   "21 NOV") e tem um valor ("150,00") vira um lançamento; pode haver
///   mais de um por linha (o PDF do Itaú tem duas colunas). O ano vem do
///   vencimento escrito no PDF. As partes de "próximas faturas" ficam de
///   fora.
///
/// Em cada arquivo, o sinal mais comum é o das compras (no OFX elas vêm
/// negativas, no CSV do Nubank positivas). O sinal contrário é pagamento,
/// estorno ou crédito, e fica de fora.
library;

import 'dart:convert';
import 'dart:typed_data';

import '../notifications/purchase_parser.dart' show plainText;
import 'pdf_text.dart';
import 'xlsx_reader.dart';

enum BillFormat { csv, ofx, xlsx, pdf }

/// Uma linha da fatura.
class BillLine {
  const BillLine({
    required this.date,
    required this.description,
    required this.name,
    required this.cents,
    this.credit = false,
    this.installment,
    this.installments,
  });

  final DateTime date;

  /// Texto como veio do banco.
  final String description;

  /// Nome limpo, sem o "Parcela 3/10".
  final String name;

  /// Valor sempre positivo, em centavos.
  final int cents;

  /// Pagamento, estorno ou outro crédito (não entra no Spendle).
  final bool credit;

  /// Número da parcela nesta fatura (3 em "Parcela 3/10").
  final int? installment;

  /// Total de parcelas (10 em "Parcela 3/10").
  final int? installments;

  bool get isInstallment =>
      installment != null && installments != null && installments! > 1;
}

class BillFile {
  const BillFile({
    required this.format,
    required this.lines,
    this.bank,
    this.fileName,
    this.closingDate,
    this.dueDate,
  });

  final BillFormat format;
  final List<BillLine> lines;

  /// Fechamento e vencimento, quando o arquivo diz.
  final DateTime? closingDate;
  final DateTime? dueDate;

  /// Banco, quando o arquivo diz (ex.: "Nubank").
  final String? bank;
  final String? fileName;

  List<BillLine> get charges => lines.where((l) => !l.credit).toList();
  List<BillLine> get credits => lines.where((l) => l.credit).toList();
}

/// O arquivo não parece uma fatura (ou está vazio).
class BillParseException implements Exception {
  const BillParseException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Lê o arquivo, descobrindo sozinho se é CSV, OFX, Excel ou PDF.
BillFile parseBillFile(Uint8List bytes, {String? fileName}) {
  if (bytes.isEmpty) throw const BillParseException('O arquivo está vazio.');
  bool startsWith(List<int> sig) =>
      bytes.length >= sig.length &&
      Iterable.generate(sig.length).every((i) => bytes[i] == sig[i]);
  if (startsWith(const [0x50, 0x4B, 0x03, 0x04])) {
    return _checked(_parseXlsx(bytes, fileName));
  }
  if (startsWith(const [0xD0, 0xCF, 0x11, 0xE0])) {
    throw const BillParseException(
      'Este é o formato antigo do Excel (.xls). Abra no Excel ou no Google Planilhas e salve como .xlsx, ou baixe a fatura em CSV.',
    );
  }
  final head = latin1.decode(bytes.take(1024).toList());
  if (head.contains('%PDF')) return _checked(_parsePdf(bytes, fileName));
  return parseBillText(decodeBillBytes(bytes), fileName: fileName);
}

BillFile _checked(BillFile file) {
  if (file.lines.isEmpty) {
    throw const BillParseException('Nenhuma compra achada no arquivo.');
  }
  return file;
}

/// UTF-8 quando dá; senão Latin-1 (OFX de banco costuma vir em 1252).
String decodeBillBytes(Uint8List bytes) {
  var text = '';
  try {
    text = utf8.decode(bytes);
  } on FormatException {
    text = latin1.decode(bytes);
  }
  if (text.startsWith('﻿')) text = text.substring(1);
  return text;
}

BillFile parseBillText(String text, {String? fileName}) {
  final upper = text.toUpperCase();
  final ofx =
      upper.contains('<OFX>') ||
      upper.contains('OFXHEADER') ||
      upper.contains('<STMTTRN>');
  return _checked(ofx ? _parseOfx(text, fileName) : _parseCsv(text, fileName));
}

// ---------------------------------------------------------------------------
// Valores, datas e parcelas
// ---------------------------------------------------------------------------

/// Lê um valor em centavos: "399.01", "399,01", "1.234,56", "R$ -12,00",
/// "(12.00)", "12,00 D". Devolve null se não for um valor.
int? parseAmountCents(String raw) {
  var s = raw.trim();
  if (s.isEmpty) return null;
  var negative = false;
  if (s.startsWith('(') && s.endsWith(')')) {
    negative = true;
    s = s.substring(1, s.length - 1);
  }
  final upper = s.toUpperCase();
  // "12,00 D" (débito) / "12,00 C" (crédito), como em alguns extratos.
  if (RegExp(r'\s[DC]$').hasMatch(upper)) {
    if (upper.endsWith('C')) negative = true;
    s = s.substring(0, s.length - 1);
  }
  s = s.replaceAll(RegExp(r'[^0-9,.\-+]'), '');
  if (s.startsWith('-')) {
    negative = !negative;
    s = s.substring(1);
  } else if (s.startsWith('+')) {
    s = s.substring(1);
  }
  if (s.endsWith('-')) {
    negative = !negative;
    s = s.substring(0, s.length - 1);
  }
  if (s.isEmpty || s.contains('-') || s.contains('+')) return null;
  final lastComma = s.lastIndexOf(',');
  final lastDot = s.lastIndexOf('.');
  String whole;
  String fraction;
  if (lastComma >= 0 && lastDot >= 0) {
    final dec = lastComma > lastDot ? lastComma : lastDot;
    whole = s.substring(0, dec).replaceAll(RegExp('[.,]'), '');
    fraction = s.substring(dec + 1);
  } else if (lastComma >= 0) {
    whole = s.substring(0, lastComma).replaceAll(',', '');
    fraction = s.substring(lastComma + 1);
  } else if (lastDot >= 0) {
    final after = s.substring(lastDot + 1);
    // "1.234" é mil e duzentos; "12.5" e "12.50" têm decimal.
    if (after.length == 3 && s.indexOf('.') > 0) {
      whole = s.replaceAll('.', '');
      fraction = '';
    } else {
      whole = s.substring(0, lastDot).replaceAll('.', '');
      fraction = after;
    }
  } else {
    whole = s;
    fraction = '';
  }
  if (whole.isEmpty) whole = '0';
  if (!RegExp(r'^\d+$').hasMatch(whole) ||
      (fraction.isNotEmpty && !RegExp(r'^\d+$').hasMatch(fraction))) {
    return null;
  }
  fraction = '${fraction}00'.substring(0, 2);
  final cents = int.parse(whole) * 100 + int.parse(fraction);
  return negative ? -cents : cents;
}

/// Datas "2026-11-21", "21/11/2026", "21/11/26", "21-11-2026", "20261121"
/// (o OFX põe a hora depois: "20261121000000[-3:BRT]").
DateTime? parseBillDate(String raw) {
  final s = raw.trim();
  var m = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})').firstMatch(s);
  if (m != null) {
    return _date(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
  }
  m = RegExp(r'^(\d{1,2})[/.-](\d{1,2})[/.-](\d{2,4})').firstMatch(s);
  if (m != null) {
    var year = int.parse(m[3]!);
    if (year < 100) year += 2000;
    return _date(year, int.parse(m[2]!), int.parse(m[1]!));
  }
  m = RegExp(r'^(\d{4})(\d{2})(\d{2})').firstMatch(s);
  if (m != null) {
    return _date(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
  }
  return null;
}

DateTime? _date(int y, int m, int d) {
  if (m < 1 || m > 12 || d < 1 || d > 31 || y < 1990 || y > 2200) return null;
  final date = DateTime(y, m, d);
  return date.month == m ? date : null;
}

/// "Parcela 3/10", "PARC 03/10", "Parc.3/10", "3 de 10" ou, no fim do
/// texto, "LOJA 03/10" (como o Itaú e outros mostram).
final _installmentPatterns = [
  RegExp(
    r'\s*[-–]?\s*\b(?:parcela|parc\.?|prc)\s*(\d{1,3})\s*(?:/|de)\s*(\d{1,3})\b',
    caseSensitive: false,
  ),
  RegExp(r'\s*[-–]?\s*\b(\d{2})/(\d{2})\s*$'),
];

/// Separa o "Parcela 3/10" do nome. Devolve (nome, parcela, total).
(String, int?, int?) splitInstallment(String description) {
  for (final pattern in _installmentPatterns) {
    final m = pattern.firstMatch(description);
    if (m == null) continue;
    final x = int.parse(m[1]!);
    final y = int.parse(m[2]!);
    if (x < 1 || y < 2 || x > y || y > 420) continue;
    final name =
        '${description.substring(0, m.start)} ${description.substring(m.end)}'
            .trim();
    return (_cleanName(name), x, y);
  }
  return (_cleanName(description), null, null);
}

String _cleanName(String raw) {
  // O Itaú completa o nome da loja com espaços e põe a cidade e o país
  // depois ("LOJA EXEMPLO     SAO PAULO     BR"): fica só a loja.
  final parts = raw.trim().split(RegExp(r'\s{3,}'));
  var s = parts.length > 1 && RegExp(r'[A-Za-z]{2}').hasMatch(parts.first)
      ? parts.first
      : raw;
  s = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  s = s.replaceAll(RegExp(r'^[-–\s]+|[-–\s]+$'), '').trim();
  // Texto todo em maiúsculas (comum no OFX) fica mais fácil de ler assim.
  if (s.length > 3 && s == s.toUpperCase() && s != s.toLowerCase()) {
    s = s
        .toLowerCase()
        .split(' ')
        .map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1))
        .join(' ');
  }
  return s.isEmpty ? raw.trim() : s;
}

/// Textos de linhas que nunca são compra.
const _creditWords = [
  'pagamento recebido',
  'pagamento de fatura',
  'pagamento da fatura',
  'pagamento efetuado',
  'pagto',
  'estorno',
  'credito de',
  'crédito de',
  'reembolso',
  'cashback',
  'desconto antecipacao',
];

bool _looksLikeCredit(String description) {
  final t = plainText(description);
  return _creditWords.any((w) => t.contains(plainText(w)));
}

/// Monta as linhas a partir de (data, texto, valor com sinal).
List<BillLine> _buildLines(List<(DateTime, String, int)> raw) {
  // O sinal das compras é o mais comum no arquivo (sem contar os textos de
  // pagamento e estorno).
  var positive = 0;
  var negative = 0;
  for (final (_, text, cents) in raw) {
    if (cents == 0 || _looksLikeCredit(text)) continue;
    cents > 0 ? positive++ : negative++;
  }
  final chargesArePositive = positive >= negative;
  return [
    for (final (date, text, cents) in raw)
      if (cents != 0) _line(date, text, cents, chargesArePositive),
  ];
}

BillLine _line(DateTime date, String text, int cents, bool chargesPositive) {
  final (name, x, y) = splitInstallment(text);
  final isCharge = chargesPositive ? cents > 0 : cents < 0;
  return BillLine(
    date: date,
    description: text.trim(),
    name: name,
    cents: cents.abs(),
    credit: !isCharge || _looksLikeCredit(text),
    installment: x,
    installments: y,
  );
}

String? _bankFromText(String text) {
  final t = plainText(text);
  const banks = {
    'nu pagamentos': 'Nubank',
    'nubank': 'Nubank',
    'itau': 'Itaú',
    'banco inter': 'Inter',
    'c6 bank': 'C6 Bank',
    'santander': 'Santander',
    'banco do brasil': 'Banco do Brasil',
    'caixa economica': 'Caixa',
    'bradesco': 'Bradesco',
    'picpay': 'PicPay',
    'mercado pago': 'Mercado Pago',
    'pagbank': 'PagBank',
    'pagseguro': 'PagBank',
  };
  for (final e in banks.entries) {
    if (t.contains(e.key)) return e.value;
  }
  return null;
}

// ---------------------------------------------------------------------------
// CSV
// ---------------------------------------------------------------------------

BillFile _parseCsv(String text, String? fileName) {
  final rawLines = const LineSplitter()
      .convert(text)
      .where((l) => l.trim().isNotEmpty)
      .toList();
  if (rawLines.isEmpty) {
    throw const BillParseException('O arquivo está vazio.');
  }
  final sep = _guessSeparator(rawLines.take(5).toList());
  final rows = [for (final l in rawLines) _splitCsv(l, sep)];
  return _parseTable(rows, BillFormat.csv, fileName);
}

/// Uma tabela (CSV ou aba do Excel): acha a linha do cabeçalho e as
/// colunas de data, descrição, parcelamento e valor.
BillFile _parseTable(
  List<List<String>> rows,
  BillFormat format,
  String? fileName, {
  String? sheetName,
}) {
  var dateCol = -1;
  var textCol = -1;
  var amountCol = -1;
  var parcelCol = -1;
  var start = 0;
  var header = const <String>[];

  // O cabeçalho pode vir depois de um resumo (como no Excel do Itaú).
  for (var r = 0; r < rows.length && r < 60; r++) {
    final h = [for (final c in rows[r]) plainText(c.trim())];
    int find(List<String> names) =>
        h.indexWhere((c) => names.any((n) => c == n || c.startsWith(n)));
    final d = find(['data', 'date', 'dt']);
    final a = find(['valor', 'amount', 'value', 'montante', 'quantia']);
    if (d < 0 || a < 0 || d == a) continue;
    dateCol = d;
    amountCol = a;
    textCol = find([
      'title',
      'descricao',
      'description',
      'historico',
      'estabelecimento',
      'lancamento',
      'memo',
      'nome',
      'name',
      'detalhe',
    ]);
    parcelCol = find(['parcelamento', 'parcela', 'parcelas', 'installment']);
    if (parcelCol == textCol) parcelCol = -1;
    header = h;
    start = r + 1;
    break;
  }
  if (dateCol < 0) {
    (dateCol, textCol, amountCol) = _guessColumns(rows);
  }
  if (dateCol < 0 || amountCol < 0) {
    throw const BillParseException(
      'Não achei as colunas de data e valor neste arquivo.',
    );
  }
  if (textCol < 0) {
    // A primeira coluna de texto que não é data nem valor.
    final width = rows.fold(0, (w, r) => r.length > w ? r.length : w);
    for (var i = 0; i < width; i++) {
      if (i != dateCol && i != amountCol && i != parcelCol) {
        textCol = i;
        break;
      }
    }
  }

  String cell(List<String> row, int i) =>
      i >= 0 && i < row.length ? row[i].trim() : '';
  final raw = <(DateTime, String, int)>[];
  var skipping = false;
  for (final row in rows.skip(start)) {
    final joined = plainText(row.join(' '));
    final date = parseBillDate(cell(row, dateCol));
    final cents = parseAmountCents(cell(row, amountCol));
    if (date == null || cents == null) {
      // Títulos de seção, como "compras parceladas - próximas faturas".
      if (_futureSection(joined)) {
        skipping = true;
      } else if (_currentSection(joined)) {
        skipping = false;
      }
      continue;
    }
    if (skipping) continue;
    var desc = cell(row, textCol);
    final parcel = cell(row, parcelCol);
    if (parcel.isNotEmpty) desc = '$desc - $parcel';
    raw.add((date, desc, cents));
  }
  final allText = [?sheetName, for (final r in rows) r.join(' ')].join('\n');
  return BillFile(
    format: format,
    lines: _buildLines(raw),
    bank:
        _bankFromText(fileName ?? '') ??
        _nubankCsv(header) ??
        _bankFromText(
          allText.length > 4000 ? allText.substring(0, 4000) : allText,
        ),
    fileName: fileName,
    closingDate: _closingDate(allText),
    dueDate: _tableDueDate(rows) ?? _dueDate(allText),
  );
}

/// Começo de uma parte com parcelas de faturas que ainda vão vir.
bool _futureSection(String plain) =>
    plain.contains('proximas faturas') ||
    plain.contains('proxima fatura') ||
    plain.contains('lancamentos futuros') ||
    plain.contains('proximos lancamentos') ||
    plain.contains('parcelas futuras') ||
    plain.contains('parcelas a vencer');

/// Começo de uma parte com lançamentos desta fatura.
bool _currentSection(String plain) =>
    !_futureSection(plain) &&
    (plain.contains('lancamentos') ||
        plain.contains('transacoes') ||
        plain.contains('compras e saques') ||
        plain.contains('pagamentos'));

final _fullDate = RegExp(
  r'(\d{1,2}/\d{1,2}/\d{4}|\d{4}-\d{2}-\d{2}|\d{1,2}\s+(?:de\s+)?[a-z]{3}[a-z]*\.?\s+(?:de\s+)?\d{4})',
);

/// "fechamento ... 25/12/2026".
DateTime? _closingDate(String text) {
  final t = plainText(text);
  final m = RegExp(r'fechamento[^0-9]{0,40}').firstMatch(t);
  if (m == null) return null;
  final d = _fullDate.matchAsPrefix(t, m.end);
  return d == null ? null : _anyDate(d[1]!);
}

/// "vencimento ... 01/01/2027".
DateTime? _dueDate(String text) {
  final t = plainText(text);
  for (final m in RegExp(r'vencimento[^0-9]{0,30}').allMatches(t)) {
    final d = _fullDate.matchAsPrefix(t, m.end);
    final date = d == null ? null : _anyDate(d[1]!);
    if (date != null) return date;
  }
  return null;
}

/// Uma célula "Vencimento" com a data ao lado ou embaixo.
DateTime? _tableDueDate(List<List<String>> rows) {
  for (var r = 0; r < rows.length; r++) {
    for (var c = 0; c < rows[r].length; c++) {
      if (!plainText(rows[r][c]).startsWith('vencimento')) continue;
      final right = c + 1 < rows[r].length ? rows[r][c + 1] : '';
      final below = r + 1 < rows.length && c < rows[r + 1].length
          ? rows[r + 1][c]
          : '';
      final date = parseBillDate(right) ?? parseBillDate(below);
      if (date != null) return date;
    }
  }
  return null;
}

/// Datas com ano, em número ou com o nome do mês.
DateTime? _anyDate(String raw) =>
    parseBillDate(raw) ?? _monthNameDate(plainText(raw), null);

const _months = {
  'jan': 1,
  'fev': 2,
  'feb': 2,
  'mar': 3,
  'abr': 4,
  'apr': 4,
  'mai': 5,
  'may': 5,
  'jun': 6,
  'jul': 7,
  'ago': 8,
  'aug': 8,
  'set': 9,
  'sep': 9,
  'out': 10,
  'oct': 10,
  'nov': 11,
  'dez': 12,
  'dec': 12,
};

/// "21 nov", "21 nov 2026", "21 de novembro de 2026" (texto já sem
/// acentos e em minúsculas). Sem ano, usa [reference].
DateTime? _monthNameDate(String t, DateTime? reference) {
  final m = RegExp(
    r'^(\d{1,2})\s+(?:de\s+)?([a-z]{3})[a-z]*\.?(?:\s+(?:de\s+)?(\d{4}))?',
  ).firstMatch(t.trim());
  if (m == null) return null;
  final month = _months[m[2]!];
  if (month == null) return null;
  final day = int.parse(m[1]!);
  if (m[3] != null) return _date(int.parse(m[3]!), month, day);
  return _withYear(day, month, reference);
}

/// Dia e mês sem ano: o ano que deixa a data até o [reference] (o
/// vencimento) ou um pouco depois.
DateTime? _withYear(int day, int month, DateTime? reference) {
  final ref = reference ?? DateTime.now();
  final date = _date(ref.year, month, day);
  if (date == null) return null;
  if (date.isAfter(ref.add(const Duration(days: 45)))) {
    return _date(ref.year - 1, month, day);
  }
  return date;
}

// ---------------------------------------------------------------------------
// Excel
// ---------------------------------------------------------------------------

BillFile _parseXlsx(Uint8List bytes, String? fileName) {
  final List<XlsxSheet> sheets;
  try {
    sheets = readXlsx(bytes);
  } on XlsxException {
    throw const BillParseException(
      'Não consegui abrir esta planilha. Tente baixar a fatura de novo, ou em CSV.',
    );
  }
  // A aba com mais lançamentos.
  BillFile? best;
  BillParseException? error;
  for (final sheet in sheets) {
    if (sheet.rows.isEmpty) continue;
    try {
      final file = _parseTable(
        sheet.rows,
        BillFormat.xlsx,
        fileName,
        sheetName: sheet.name,
      );
      if (best == null || file.lines.length > best.lines.length) best = file;
    } on BillParseException catch (e) {
      error ??= e;
    }
  }
  if (best != null) return best;
  throw error ?? const BillParseException('A planilha está vazia.');
}

// ---------------------------------------------------------------------------
// PDF
// ---------------------------------------------------------------------------

/// Data no começo de um lançamento: "22/03", "22/03/2026" ou "21 NOV".
const _pdfDate =
    r'(\d{1,2}/\d{1,2}(?:/\d{2,4})?|\d{1,2}\s+(?:JAN|FEV|MAR|ABR|MAI|JUN|JUL|AGO|SET|OUT|NOV|DEZ|jan|fev|mar|abr|mai|jun|jul|ago|set|out|nov|dez)\b\.?)';

/// Valor com vírgula decimal: "150,00", "1.234,56", "R$ 5,50", "-R$ 21,85",
/// "−145,41".
const _pdfAmount =
    r'([-−–]?\s?(?:R\$\s?)?[-−–]?\s?\d{1,3}(?:\.\d{3})*,\d{2}(?:\s?[DC])?)';

final _pdfEntry = RegExp(
  '(?:^|\\s)$_pdfDate\\s+(.+?)\\s+$_pdfAmount((?:\\s+$_pdfAmount)*)(?=\\s|\$)',
);

/// Textos que, antes da data, mostram que a linha é resumo, não compra.
const _summaryWords = [
  'vencimento',
  'fechamento',
  'emissao',
  'transacoes de',
  'periodo',
  'total',
  'saldo',
  'limite',
  'pagamento minimo',
  'melhor data',
  'proxima fatura',
];

BillFile _parsePdf(Uint8List bytes, String? fileName) {
  final List<String> lines;
  try {
    lines = pdfTextLines(bytes);
  } on PdfTextException catch (e) {
    throw BillParseException(switch (e.problem) {
      PdfProblem.encrypted => 'Este PDF está protegido por senha. Tente o Excel, o CSV ou o OFX do banco.',
      PdfProblem.noText => 'Este PDF não tem texto para ler (parece uma imagem). Tente o Excel, o CSV ou o OFX do banco.',
      PdfProblem.broken => 'Não consegui abrir este PDF.',
    });
  }
  return parsePdfLines(lines, fileName: fileName);
}

/// Lê as linhas de texto de uma fatura em PDF (separado para os testes).
BillFile parsePdfLines(List<String> lines, {String? fileName}) {
  final all = lines.join('\n');
  final due = _dueDate(all);
  final closing = _closingDate(all);
  final reference =
      due ?? closing?.add(const Duration(days: 7)) ?? _fileNameDate(fileName);

  final raw = <(DateTime, String, int)>[];
  var skipping = false;
  for (final line in lines) {
    final plain = plainText(line);
    final entries = _pdfEntry.allMatches(line).toList();
    if (entries.isEmpty) {
      if (_futureSection(plain)) {
        skipping = true;
      } else if (_currentSection(plain)) {
        skipping = false;
      }
      continue;
    }
    // Título de seção na mesma linha, antes do primeiro lançamento.
    final before = plainText(line.substring(0, entries.first.start));
    if (_futureSection(before)) skipping = true;
    if (skipping) continue;
    for (final m in entries) {
      final lead = plainText(
        line.substring(m.start > 30 ? m.start - 30 : 0, m.start),
      );
      if (_summaryWords.any(lead.contains)) continue;
      final date = _pdfLineDate(m[1]!, reference);
      if (date == null) continue;
      var desc = m[2]!;
      if (_summaryWords.any(plainText(desc).startsWith)) continue;
      // Tira o final do cartão ("•••• 1234").
      desc = desc.replaceAll(RegExp(r'[•*·.]{3,}\s*\d{4}\s*'), '').trim();
      if (!RegExp(r'[A-Za-zÀ-ÿ]{2}').hasMatch(desc)) continue;
      // Com dois valores seguidos (dólar e real), vale o último.
      final more = RegExp(_pdfAmount).allMatches(m[4] ?? '').toList();
      final amount = more.isEmpty ? m[3]! : more.last[1]!;
      final cents = parseAmountCents(
        amount.replaceAll('−', '-').replaceAll('–', '-').replaceAll(' ', ''),
      );
      if (cents == null) continue;
      raw.add((date, desc, cents));
    }
  }
  return BillFile(
    format: BillFormat.pdf,
    lines: _buildLines(raw),
    bank:
        _bankFromText(fileName ?? '') ??
        _bankFromText(all.length > 6000 ? all.substring(0, 6000) : all),
    fileName: fileName,
    closingDate: closing,
    dueDate: due,
  );
}

DateTime? _pdfLineDate(String raw, DateTime? reference) {
  final full = parseBillDate(raw);
  if (full != null) return full;
  final m = RegExp(r'^(\d{1,2})/(\d{1,2})$').firstMatch(raw.trim());
  if (m != null) {
    return _withYear(int.parse(m[1]!), int.parse(m[2]!), reference);
  }
  return _monthNameDate(plainText(raw), reference);
}

/// "Fatura_Itau_20261215-172558.xlsx" → 15/12/2026.
DateTime? _fileNameDate(String? name) {
  final m = RegExp(r'(20\d{2})(\d{2})(\d{2})').firstMatch(name ?? '');
  if (m == null) return null;
  return _date(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
}

/// O CSV da fatura do Nubank tem só date, title e amount (às vezes
/// category também).
String? _nubankCsv(List<String> header) {
  final set = header.toSet();
  return set.contains('date') && set.contains('title') && set.contains('amount')
      ? 'Nubank'
      : null;
}

String _guessSeparator(List<String> sample) {
  int count(String sep) =>
      sample.fold(0, (n, l) => n + _splitCsv(l, sep).length);
  final semi = count(';');
  final comma = count(',');
  final tab = count('\t');
  if (tab > semi && tab > comma) return '\t';
  // Com vírgula decimal, o separador costuma ser ";".
  return semi >= sample.length * 2 && semi >= comma ~/ 2 ? ';' : ',';
}

List<String> _splitCsv(String line, String sep) {
  final out = <String>[];
  final cell = StringBuffer();
  var quoted = false;
  for (var i = 0; i < line.length; i++) {
    final ch = line[i];
    if (ch == '"') {
      if (quoted && i + 1 < line.length && line[i + 1] == '"') {
        cell.write('"');
        i++;
      } else {
        quoted = !quoted;
      }
    } else if (ch == sep && !quoted) {
      out.add(cell.toString().trim());
      cell.clear();
    } else {
      cell.write(ch);
    }
  }
  out.add(cell.toString().trim());
  return out;
}

/// Sem cabeçalho: a coluna que mais parece data, a que mais parece valor e,
/// das outras, a com o texto mais longo.
(int, int, int) _guessColumns(List<List<String>> rows) {
  final width = rows.fold(0, (w, r) => r.length > w ? r.length : w);
  final sample = rows.take(20).toList();
  int best(bool Function(String) test, Set<int> skip) {
    var col = -1;
    var hits = 0;
    for (var i = 0; i < width; i++) {
      if (skip.contains(i)) continue;
      final n = sample.where((r) => i < r.length && test(r[i])).length;
      if (n > hits) {
        hits = n;
        col = i;
      }
    }
    return hits * 2 >= sample.length ? col : -1;
  }

  final dateCol = best((s) => parseBillDate(s) != null, {});
  final amountCol = best(
    (s) => RegExp(r'\d').hasMatch(s) && parseAmountCents(s) != null,
    {dateCol},
  );
  var textCol = -1;
  var longest = 0;
  for (var i = 0; i < width; i++) {
    if (i == dateCol || i == amountCol) continue;
    final len = sample.fold<int>(
      0,
      (n, r) => n + (i < r.length ? r[i].length : 0),
    );
    if (len > longest) {
      longest = len;
      textCol = i;
    }
  }
  return (dateCol, textCol, amountCol);
}

// ---------------------------------------------------------------------------
// OFX
// ---------------------------------------------------------------------------

BillFile _parseOfx(String text, String? fileName) {
  String? tag(String block, String name) {
    final m = RegExp(
      '<$name>([^<\\r\\n]*)',
      caseSensitive: false,
    ).firstMatch(block);
    final v = m?[1]?.trim();
    return v == null || v.isEmpty ? null : _unescapeXml(v);
  }

  final raw = <(DateTime, String, int)>[];
  final blocks = RegExp(
    r'<STMTTRN>(.*?)(?=</STMTTRN>|<STMTTRN>|</BANKTRANLIST>)',
    caseSensitive: false,
    dotAll: true,
  ).allMatches(text);
  for (final b in blocks) {
    final block = b[1]!;
    final date = parseBillDate(tag(block, 'DTPOSTED') ?? '');
    final cents = parseAmountCents(tag(block, 'TRNAMT') ?? '');
    if (date == null || cents == null) continue;
    final memo = tag(block, 'MEMO');
    final name = tag(block, 'NAME');
    final desc = [?name, if (memo != null && memo != name) memo].join(' - ');
    raw.add((date, desc, cents));
  }
  final org = tag(text, 'ORG') ?? '';
  return BillFile(
    format: BillFormat.ofx,
    lines: _buildLines(raw),
    bank: _bankFromText(org) ?? _bankFromText(fileName ?? ''),
    fileName: fileName,
  );
}

String _unescapeXml(String s) => s
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'")
    .replaceAll('&amp;', '&');
