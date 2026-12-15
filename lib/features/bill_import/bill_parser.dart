/// Leitura do arquivo da fatura que o banco exporta (CSV ou OFX).
///
/// O Nubank deixa baixar a fatura (até a aberta) em CSV e em OFX. Outros
/// bancos costumam ter pelo menos o OFX. Este leitor não depende de um
/// formato exato:
///
/// - CSV: separado por vírgula ou ponto e vírgula, com ou sem aspas, com o
///   cabeçalho em português ou inglês (data/date, descrição/title/histórico,
///   valor/amount). O do Nubank, até onde se sabe, é `date,title,amount`
///   com a data em `AAAA-MM-DD`, ponto decimal, compras positivas e o
///   pagamento negativo. Datas `dd/mm/aaaa` e valores `1.234,56` também
///   são aceitos.
/// - OFX: as transações (`<STMTTRN>`), no formato antigo (SGML, sem tags de
///   fechamento) ou em XML.
///
/// Em cada arquivo, o sinal mais comum é o das compras (no OFX elas vêm
/// negativas, no CSV do Nubank positivas). O sinal contrário é pagamento,
/// estorno ou crédito, e fica de fora.
library;

import 'dart:convert';
import 'dart:typed_data';

import '../notifications/purchase_parser.dart' show plainText;

enum BillFormat { csv, ofx }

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
  });

  final BillFormat format;
  final List<BillLine> lines;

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

/// Lê o arquivo, descobrindo sozinho se é CSV ou OFX.
BillFile parseBillFile(Uint8List bytes, {String? fileName}) =>
    parseBillText(decodeBillBytes(bytes), fileName: fileName);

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
  final file = ofx ? _parseOfx(text, fileName) : _parseCsv(text, fileName);
  if (file.lines.isEmpty) {
    throw const BillParseException('Nenhuma compra achada no arquivo.');
  }
  return file;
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
  var s = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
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

  // Acha as colunas pelo cabeçalho; sem cabeçalho, pelo conteúdo.
  var dateCol = -1;
  var textCol = -1;
  var amountCol = -1;
  var start = 0;
  final header = [for (final h in rows.first) plainText(h.trim())];
  int find(List<String> names) =>
      header.indexWhere((h) => names.any((n) => h == n || h.startsWith(n)));
  dateCol = find(['data', 'date', 'dt']);
  amountCol = find(['valor', 'amount', 'value', 'montante', 'quantia']);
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
  if (dateCol >= 0 && amountCol >= 0) {
    start = 1;
  } else {
    (dateCol, textCol, amountCol) = _guessColumns(rows);
  }
  if (dateCol < 0 || amountCol < 0) {
    throw const BillParseException(
      'Não achei as colunas de data e valor neste arquivo.',
    );
  }
  if (textCol < 0) {
    // A primeira coluna de texto que não é data nem valor.
    for (var i = 0; i < rows.first.length; i++) {
      if (i != dateCol && i != amountCol) {
        textCol = i;
        break;
      }
    }
  }

  final raw = <(DateTime, String, int)>[];
  for (final row in rows.skip(start)) {
    if (row.length <= dateCol || row.length <= amountCol) continue;
    final date = parseBillDate(row[dateCol]);
    final cents = parseAmountCents(row[amountCol]);
    if (date == null || cents == null) continue;
    final desc = textCol >= 0 && textCol < row.length ? row[textCol] : '';
    raw.add((date, desc, cents));
  }
  return BillFile(
    format: BillFormat.csv,
    lines: _buildLines(raw),
    bank: _bankFromText(fileName ?? '') ?? _nubankCsv(header),
    fileName: fileName,
  );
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
