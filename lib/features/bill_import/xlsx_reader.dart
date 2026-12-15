/// Leitura simples de planilhas .xlsx (o "Excel" que o Itaú e outros bancos
/// exportam): só os valores das células, como texto, linha por linha.
///
/// - Texto vem como está (inclusive o de "rich text", com partes em negrito).
/// - Datas (número com formato de data) viram "AAAA-MM-DD".
/// - Outros números viram "1234" ou "1234.56" (duas casas, sem milhar).
/// - Células vazias e colunas puladas viram "", para cada coluna ficar no
///   seu lugar.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

class XlsxSheet {
  const XlsxSheet(this.name, this.rows);

  final String name;
  final List<List<String>> rows;
}

/// O arquivo não é uma planilha .xlsx que dá para ler.
class XlsxException implements Exception {
  const XlsxException();
}

/// Todas as abas, na ordem da pasta de trabalho.
List<XlsxSheet> readXlsx(Uint8List bytes) {
  final Archive zip;
  try {
    zip = ZipDecoder().decodeBytes(bytes);
  } catch (_) {
    throw const XlsxException();
  }
  XmlDocument? doc(String path) {
    final file = zip.findFile(path);
    if (file == null) return null;
    try {
      return XmlDocument.parse(utf8.decode(file.content, allowMalformed: true));
    } catch (_) {
      return null;
    }
  }

  final workbook = doc('xl/workbook.xml');
  if (workbook == null) throw const XlsxException();

  final strings = [
    for (final si
        in doc('xl/sharedStrings.xml')?.findAllElements('si') ??
            const <XmlElement>[])
      _text(si),
  ];
  final dateStyles = _dateStyles(doc('xl/styles.xml'));

  // Abas e onde está cada uma.
  final targets = <String, String>{};
  for (final rel
      in doc('xl/_rels/workbook.xml.rels')?.findAllElements('Relationship') ??
          <XmlElement>[]) {
    final id = rel.getAttribute('Id');
    var target = rel.getAttribute('Target');
    if (id == null || target == null) continue;
    target = target.startsWith('/')
        ? target.substring(1)
        : 'xl/${target.replaceFirst(RegExp(r'^\./'), '')}';
    targets[id] = target;
  }
  final sheets = <XlsxSheet>[];
  for (final sheet in workbook.findAllElements('sheet')) {
    final id = sheet.attributes
        .where((a) => a.name.local == 'id')
        .map((a) => a.value)
        .firstOrNull;
    final path = targets[id];
    final xml = path == null ? null : doc(path);
    if (xml == null) continue;
    sheets.add(
      XlsxSheet(
        sheet.getAttribute('name') ?? '',
        _rows(xml, strings, dateStyles),
      ),
    );
  }
  // Sem as relações, pega as abas pelo nome do arquivo.
  if (sheets.isEmpty) {
    final names =
        zip.files
            .map((f) => f.name)
            .where((n) => RegExp(r'^xl/worksheets/[^/]+\.xml$').hasMatch(n))
            .toList()
          ..sort();
    for (final n in names) {
      final xml = doc(n);
      if (xml != null) {
        sheets.add(XlsxSheet('', _rows(xml, strings, dateStyles)));
      }
    }
  }
  if (sheets.isEmpty) throw const XlsxException();
  return sheets;
}

String _text(XmlElement si) =>
    si.findAllElements('t').map((t) => t.innerText).join();

/// Índices dos estilos de célula (cellXfs) que mostram data.
Set<int> _dateStyles(XmlDocument? styles) {
  if (styles == null) return {};
  final custom = <int, String>{
    for (final f in styles.findAllElements('numFmt'))
      int.tryParse(f.getAttribute('numFmtId') ?? '') ?? -1:
          f.getAttribute('formatCode') ?? '',
  };
  bool isDate(int id) {
    if ((id >= 14 && id <= 22) || (id >= 45 && id <= 47)) return true;
    final code = custom[id];
    if (code == null) return false;
    // Tira o que está entre aspas e colchetes ("R$", [$-416]).
    final c = code
        .replaceAll(RegExp(r'"[^"]*"'), '')
        .replaceAll(RegExp(r'\[[^\]]*\]'), '')
        .toLowerCase();
    return c.contains('d') && c.contains('y') ||
        c.contains('d') && c.contains('m') && !c.contains('0');
  }

  final xfs = styles.findAllElements('cellXfs').firstOrNull;
  if (xfs == null) return {};
  final out = <int>{};
  var i = 0;
  for (final xf in xfs.findElements('xf')) {
    final id = int.tryParse(xf.getAttribute('numFmtId') ?? '') ?? 0;
    if (isDate(id)) out.add(i);
    i++;
  }
  return out;
}

List<List<String>> _rows(
  XmlDocument sheet,
  List<String> strings,
  Set<int> dateStyles,
) {
  final rows = <List<String>>[];
  for (final row in sheet.findAllElements('row')) {
    final cells = <String>[];
    var next = 0;
    for (final c in row.findElements('c')) {
      final col = _column(c.getAttribute('r')) ?? next;
      while (cells.length < col) {
        cells.add('');
      }
      cells.add(_value(c, strings, dateStyles));
      next = col + 1;
    }
    while (cells.isNotEmpty && cells.last.isEmpty) {
      cells.removeLast();
    }
    if (cells.isNotEmpty) rows.add(cells);
  }
  return rows;
}

/// "C17" → 2.
int? _column(String? ref) {
  if (ref == null) return null;
  final m = RegExp(r'^([A-Z]+)').firstMatch(ref.toUpperCase());
  if (m == null) return null;
  var n = 0;
  for (final ch in m[1]!.codeUnits) {
    n = n * 26 + (ch - 64);
  }
  return n - 1;
}

String _value(XmlElement c, List<String> strings, Set<int> dateStyles) {
  final type = c.getAttribute('t');
  final v = c.findElements('v').firstOrNull?.innerText.trim() ?? '';
  switch (type) {
    case 's':
      final i = int.tryParse(v);
      return i != null && i >= 0 && i < strings.length ? strings[i].trim() : '';
    case 'inlineStr':
      final si = c.findElements('is').firstOrNull;
      return si == null ? '' : _text(si).trim();
    case 'str':
    case 'e':
      return v;
    case 'b':
      return v == '1' ? 'TRUE' : 'FALSE';
  }
  final n = double.tryParse(v);
  if (n == null) return v;
  final style = int.tryParse(c.getAttribute('s') ?? '');
  if (style != null && dateStyles.contains(style) && n > 0 && n < 2958466) {
    return _excelDate(n);
  }
  if (n == n.roundToDouble() && n.abs() < 1e15) return n.toInt().toString();
  return n.toStringAsFixed(2);
}

/// Número de série do Excel (dias desde 30/12/1899) → "AAAA-MM-DD".
String _excelDate(double serial) {
  final d = DateTime.utc(1899, 12, 30).add(Duration(days: serial.floor()));
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.year}-${two(d.month)}-${two(d.day)}';
}
