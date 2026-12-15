/// Tira o texto de um PDF que tem texto de verdade (não uma foto), linha
/// por linha, na ordem em que aparece na página.
///
/// É um leitor pequeno, feito para faturas de banco: lê os objetos do
/// arquivo (inclusive os comprimidos em "object streams"), as páginas, as
/// fontes (com a tabela ToUnicode, quando tem) e os comandos de texto do
/// conteúdo de cada página. Junta os pedaços de texto que estão na mesma
/// altura numa linha só, da esquerda para a direita.
///
/// Não lê PDF protegido por senha, nem texto que é só imagem.
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart';

enum PdfProblem { encrypted, noText, broken }

class PdfTextException implements Exception {
  const PdfTextException(this.problem);

  final PdfProblem problem;
}

/// As linhas de texto do PDF, página por página.
List<String> pdfTextLines(Uint8List bytes) {
  final doc = _PdfDocument(bytes);
  if (doc.encrypted) throw const PdfTextException(PdfProblem.encrypted);
  final pages = doc.pages();
  if (pages.isEmpty) throw const PdfTextException(PdfProblem.broken);
  final lines = <String>[];
  for (final page in pages) {
    final runs = <_Run>[];
    try {
      _TextReader(doc, runs).readPage(page);
    } catch (_) {
      // Uma página estranha não estraga as outras.
    }
    lines.addAll(_layout(runs));
  }
  if (!lines.any((l) => RegExp(r'[A-Za-z0-9]').hasMatch(l))) {
    throw const PdfTextException(PdfProblem.noText);
  }
  return lines;
}

// ---------------------------------------------------------------------------
// Objetos do PDF
// ---------------------------------------------------------------------------

class _Name {
  const _Name(this.name);
  final String name;

  @override
  bool operator ==(Object other) => other is _Name && other.name == name;

  @override
  int get hashCode => name.hashCode;

  @override
  String toString() => '/$name';
}

class _Ref {
  const _Ref(this.number);
  final int number;
}

/// Texto do PDF, como bytes.
class _Str {
  const _Str(this.bytes);
  final List<int> bytes;
}

class _Op {
  const _Op(this.name);
  final String name;
}

class _Stream {
  _Stream(this.dict, this.raw);
  final Map<String, Object?> dict;
  final List<int> raw;
}

bool _isSpace(int c) =>
    c == 0x20 || c == 0x0A || c == 0x0D || c == 0x09 || c == 0x0C || c == 0;

bool _isDelim(int c) =>
    c == 0x28 ||
    c == 0x29 ||
    c == 0x3C ||
    c == 0x3E ||
    c == 0x5B ||
    c == 0x5D ||
    c == 0x7B ||
    c == 0x7D ||
    c == 0x2F ||
    c == 0x25;

/// Lê objetos e comandos de um trecho de bytes.
class _Lexer {
  _Lexer(this.b, [this.pos = 0]);

  final List<int> b;
  int pos;

  bool get done {
    _skip();
    return pos >= b.length;
  }

  void _skip() {
    while (pos < b.length) {
      final c = b[pos];
      if (_isSpace(c)) {
        pos++;
      } else if (c == 0x25) {
        // Comentário até o fim da linha.
        while (pos < b.length && b[pos] != 0x0A && b[pos] != 0x0D) {
          pos++;
        }
      } else {
        break;
      }
    }
  }

  /// Próximo valor; números seguidos de "0 R" viram referência quando
  /// [refs] é true (no arquivo, mas não no conteúdo das páginas).
  Object? next({bool refs = true}) {
    _skip();
    if (pos >= b.length) return null;
    final c = b[pos];
    if (c == 0x2F) return _name();
    if (c == 0x28) return _literal();
    if (c == 0x3C) {
      if (pos + 1 < b.length && b[pos + 1] == 0x3C) return _dict(refs);
      return _hex();
    }
    if (c == 0x5B) {
      pos++;
      final list = <Object?>[];
      while (true) {
        _skip();
        if (pos >= b.length) break;
        if (b[pos] == 0x5D) {
          pos++;
          break;
        }
        list.add(next(refs: refs));
      }
      return list;
    }
    if (c == 0x5D || c == 0x3E || c == 0x29 || c == 0x7B || c == 0x7D) {
      pos++;
      return const _Op('');
    }
    final word = _word();
    final n = num.tryParse(word);
    if (n != null) {
      if (refs && n is int) {
        final save = pos;
        _skip();
        final w2 = _word();
        final g = int.tryParse(w2);
        if (g != null) {
          _skip();
          if (pos < b.length && b[pos] == 0x52) {
            final after = pos + 1;
            if (after >= b.length || _isSpace(b[after]) || _isDelim(b[after])) {
              pos = after;
              return _Ref(n);
            }
          }
        }
        pos = save;
      }
      return n;
    }
    if (word == 'true') return true;
    if (word == 'false') return false;
    if (word == 'null') return null;
    return _Op(word);
  }

  String _word() {
    final start = pos;
    while (pos < b.length && !_isSpace(b[pos]) && !_isDelim(b[pos])) {
      pos++;
    }
    if (pos == start && pos < b.length) pos++;
    return String.fromCharCodes(b.sublist(start, pos));
  }

  _Name _name() {
    pos++;
    final out = <int>[];
    while (pos < b.length && !_isSpace(b[pos]) && !_isDelim(b[pos])) {
      if (b[pos] == 0x23 && pos + 2 < b.length) {
        final h = int.tryParse(
          String.fromCharCodes(b.sublist(pos + 1, pos + 3)),
          radix: 16,
        );
        if (h != null) {
          out.add(h);
          pos += 3;
          continue;
        }
      }
      out.add(b[pos]);
      pos++;
    }
    return _Name(latin1.decode(out));
  }

  _Str _literal() {
    pos++;
    final out = <int>[];
    var depth = 1;
    while (pos < b.length) {
      final c = b[pos++];
      if (c == 0x5C) {
        if (pos >= b.length) break;
        final e = b[pos++];
        switch (e) {
          case 0x6E:
            out.add(0x0A);
          case 0x72:
            out.add(0x0D);
          case 0x74:
            out.add(0x09);
          case 0x62:
            out.add(0x08);
          case 0x66:
            out.add(0x0C);
          case 0x0D:
            if (pos < b.length && b[pos] == 0x0A) pos++;
          case 0x0A:
            break;
          default:
            if (e >= 0x30 && e <= 0x37) {
              var v = e - 0x30;
              for (var k = 0; k < 2 && pos < b.length; k++) {
                final d = b[pos];
                if (d < 0x30 || d > 0x37) break;
                v = v * 8 + d - 0x30;
                pos++;
              }
              out.add(v & 0xFF);
            } else {
              out.add(e);
            }
        }
      } else if (c == 0x28) {
        depth++;
        out.add(c);
      } else if (c == 0x29) {
        depth--;
        if (depth == 0) break;
        out.add(c);
      } else {
        out.add(c);
      }
    }
    return _Str(out);
  }

  _Str _hex() {
    pos++;
    final digits = StringBuffer();
    while (pos < b.length && b[pos] != 0x3E) {
      final c = b[pos++];
      if (!_isSpace(c)) digits.writeCharCode(c);
    }
    pos++;
    var s = digits.toString();
    if (s.length.isOdd) s += '0';
    final out = <int>[];
    for (var i = 0; i + 1 < s.length; i += 2) {
      out.add(int.tryParse(s.substring(i, i + 2), radix: 16) ?? 0);
    }
    return _Str(out);
  }

  Map<String, Object?> _dict(bool refs) {
    pos += 2;
    final out = <String, Object?>{};
    while (true) {
      _skip();
      if (pos >= b.length) break;
      if (b[pos] == 0x3E && pos + 1 < b.length && b[pos + 1] == 0x3E) {
        pos += 2;
        break;
      }
      final key = next(refs: refs);
      if (key is! _Name) {
        if (key == null && pos >= b.length) break;
        continue;
      }
      out[key.name] = next(refs: refs);
    }
    return out;
  }
}

class _PdfDocument {
  _PdfDocument(this.bytes) {
    _scan();
  }

  final Uint8List bytes;
  final _objects = <int, Object?>{};
  final _streamCache = <int, List<int>?>{};
  bool encrypted = false;
  Map<String, Object?>? _trailer;

  void _scan() {
    final text = latin1.decode(bytes);
    encrypted = text.contains('/Encrypt');
    final header = RegExp(r'(\d+)\s+(\d+)\s+obj\b');
    for (final m in header.allMatches(text)) {
      // O número tem que começar no início de um "token".
      if (m.start > 0 &&
          !_isSpace(bytes[m.start - 1]) &&
          !_isDelim(bytes[m.start - 1])) {
        continue;
      }
      final n = int.parse(m[1]!);
      final lexer = _Lexer(bytes, m.end);
      Object? value;
      try {
        value = lexer.next();
      } catch (_) {
        continue;
      }
      if (value is Map<String, Object?>) {
        lexer._skip();
        if (_startsWith(text, lexer.pos, 'stream')) {
          var start = lexer.pos + 6;
          if (start < bytes.length && bytes[start] == 0x0D) start++;
          if (start < bytes.length && bytes[start] == 0x0A) start++;
          var end = -1;
          final length = value['Length'];
          if (length is int &&
              start + length <= bytes.length &&
              _endstreamNear(text, start + length)) {
            end = start + length;
          }
          if (end < 0) {
            end = text.indexOf('endstream', start);
            if (end < 0) end = bytes.length;
            while (end > start &&
                (bytes[end - 1] == 0x0A || bytes[end - 1] == 0x0D)) {
              end--;
            }
          }
          value = _Stream(value, bytes.sublist(start, end));
        }
      }
      _objects[n] = value;
    }
    // Objetos guardados dentro de "object streams".
    for (final entry in _objects.entries.toList()) {
      final v = entry.value;
      if (v is _Stream && _nameOf(v.dict['Type']) == 'ObjStm') {
        _readObjStm(v);
      }
    }
    // Trailer (ou o dicionário do xref stream) para achar o catálogo.
    final t = text.lastIndexOf('trailer');
    if (t >= 0) {
      try {
        final v = _Lexer(bytes, t + 7).next();
        if (v is Map<String, Object?>) _trailer = v;
      } catch (_) {}
    }
    if (_trailer == null || _trailer!['Root'] == null) {
      for (final v in _objects.values) {
        if (v is _Stream && _nameOf(v.dict['Type']) == 'XRef') {
          _trailer = v.dict;
        }
      }
    }
  }

  static bool _startsWith(String text, int pos, String word) =>
      pos + word.length <= text.length &&
      text.substring(pos, pos + word.length) == word;

  static bool _endstreamNear(String text, int pos) {
    var p = pos;
    while (p < text.length && _isSpace(text.codeUnitAt(p))) {
      p++;
    }
    return _startsWith(text, p, 'endstream');
  }

  void _readObjStm(_Stream s) {
    final data = decode(s);
    if (data == null) return;
    final count = s.dict['N'];
    final first = s.dict['First'];
    if (count is! int || first is! int) return;
    final lexer = _Lexer(data);
    final numbers = <(int, int)>[];
    for (var i = 0; i < count; i++) {
      final n = lexer.next(refs: false);
      final off = lexer.next(refs: false);
      if (n is int && off is int) numbers.add((n, off));
    }
    for (final (n, off) in numbers) {
      if (_objects.containsKey(n)) continue;
      try {
        _objects[n] = _Lexer(data, first + off).next();
      } catch (_) {}
    }
  }

  Object? resolve(Object? v, [int depth = 0]) {
    while (v is _Ref && depth < 20) {
      v = _objects[v.number];
      depth++;
    }
    return v;
  }

  Map<String, Object?>? dict(Object? v) {
    final r = resolve(v);
    if (r is Map<String, Object?>) return r;
    if (r is _Stream) return r.dict;
    return null;
  }

  /// Conteúdo do stream, descomprimido.
  List<int>? decode(_Stream s) {
    var data = s.raw;
    final filter = resolve(s.dict['Filter']);
    final filters = filter is List
        ? [for (final f in filter) _nameOf(resolve(f))]
        : [if (filter != null) _nameOf(filter)];
    for (final f in filters) {
      switch (f) {
        case 'FlateDecode':
        case 'Fl':
          try {
            data = const ZLibDecoder().decodeBytes(data);
          } catch (_) {
            try {
              data = const ZLibDecoder().decodeBytes(data, raw: true);
            } catch (_) {
              return null;
            }
          }
        case 'ASCIIHexDecode':
        case 'AHx':
          final hex = _Lexer([0x3C, ...data, 0x3E]).next(refs: false);
          if (hex is _Str) data = hex.bytes;
        case 'ASCII85Decode':
        case 'A85':
          data = _ascii85(data);
        default:
          // Imagens e outros filtros não interessam.
          return null;
      }
    }
    return data;
  }

  List<int>? streamBytes(Object? v) {
    final r = resolve(v);
    if (r is! _Stream) return null;
    if (v is _Ref) {
      return _streamCache.putIfAbsent(v.number, () => decode(r));
    }
    return decode(r);
  }

  /// Páginas na ordem do documento, cada uma com os recursos herdados.
  List<Map<String, Object?>> pages() {
    final out = <Map<String, Object?>>[];
    final root = dict(_trailer?['Root']);
    final tree = dict(root?['Pages']);
    final seen = <Map<String, Object?>>{};
    void walk(Map<String, Object?> node, Object? resources, int depth) {
      if (depth > 50 || !seen.add(node)) return;
      final res = node['Resources'] ?? resources;
      final kids = resolve(node['Kids']);
      if (kids is List) {
        for (final k in kids) {
          final d = dict(k);
          if (d != null) walk(d, res, depth + 1);
        }
      } else if (_nameOf(node['Type']) == 'Page' || node['Contents'] != null) {
        out.add({...node, 'Resources': res});
      }
    }

    if (tree != null) walk(tree, null, 0);
    if (out.isEmpty) {
      // Sem a árvore: todas as páginas, pela ordem dos números.
      final numbers = _objects.keys.toList()..sort();
      for (final n in numbers) {
        final d = dict(_objects[n]);
        if (d != null && _nameOf(d['Type']) == 'Page') out.add(d);
      }
    }
    return out;
  }
}

/// ASCII85 (o ReportLab usa antes do Flate).
List<int> _ascii85(List<int> data) {
  final out = <int>[];
  final group = <int>[];
  void flush(int count) {
    var v = 0;
    for (var i = 0; i < 5; i++) {
      v = v * 85 + (i < group.length ? group[i] : 84);
    }
    final bytes = [
      (v >> 24) & 0xFF,
      (v >> 16) & 0xFF,
      (v >> 8) & 0xFF,
      v & 0xFF,
    ];
    out.addAll(bytes.take(count));
    group.clear();
  }

  var i = 0;
  if (data.length >= 2 && data[0] == 0x3C && data[1] == 0x7E) i = 2;
  for (; i < data.length; i++) {
    final c = data[i];
    if (c == 0x7E) break; // "~>"
    if (_isSpace(c)) continue;
    if (c == 0x7A && group.isEmpty) {
      out.addAll(const [0, 0, 0, 0]);
      continue;
    }
    if (c < 0x21 || c > 0x75) continue;
    group.add(c - 0x21);
    if (group.length == 5) flush(4);
  }
  if (group.isNotEmpty) {
    final n = group.length;
    flush(n - 1);
  }
  return out;
}

String? _nameOf(Object? v) => v is _Name ? v.name : null;

double _num(Object? v, [double fallback = 0]) =>
    v is num ? v.toDouble() : fallback;

// ---------------------------------------------------------------------------
// Fontes
// ---------------------------------------------------------------------------

class _Font {
  _Font({
    required this.twoBytes,
    required this.toUnicode,
    required this.widths,
    required this.defaultWidth,
    required this.differences,
  });

  final bool twoBytes;
  final Map<int, String> toUnicode;
  final Map<int, double> widths;
  final double defaultWidth;
  final Map<int, String> differences;

  /// (texto, largura em milésimos, é espaço) de cada código.
  Iterable<(String, double, bool)> glyphs(List<int> bytes) sync* {
    final step = twoBytes ? 2 : 1;
    for (var i = 0; i + step - 1 < bytes.length; i += step) {
      final code = twoBytes ? (bytes[i] << 8) | bytes[i + 1] : bytes[i];
      var text = toUnicode[code];
      if (text == null && !twoBytes) {
        text = differences[code] ?? _winAnsi(code);
      }
      text ??= '';
      final w = widths[code] ?? defaultWidth;
      yield (text, w, !twoBytes && code == 32);
    }
  }

  static _Font fallback() => _Font(
    twoBytes: false,
    toUnicode: const {},
    widths: const {},
    defaultWidth: 500,
    differences: const {},
  );
}

/// WinAnsiEncoding (quase Latin-1, com alguns símbolos em 0x80–0x9F).
String _winAnsi(int code) {
  const extra = {
    0x80: '€',
    0x82: '‚',
    0x84: '„',
    0x85: '…',
    0x8C: 'Œ',
    0x91: '‘',
    0x92: '’',
    0x93: '“',
    0x94: '”',
    0x95: '•',
    0x96: '–',
    0x97: '—',
    0x99: '™',
    0x9C: 'œ',
  };
  if (code < 32) return '';
  return extra[code] ?? String.fromCharCode(code);
}

/// Nomes de glifo mais comuns em português (para /Differences).
const _glyphNames = {
  'space': ' ',
  'aacute': 'á',
  'agrave': 'à',
  'acircumflex': 'â',
  'atilde': 'ã',
  'ccedilla': 'ç',
  'eacute': 'é',
  'ecircumflex': 'ê',
  'iacute': 'í',
  'oacute': 'ó',
  'ocircumflex': 'ô',
  'otilde': 'õ',
  'uacute': 'ú',
  'Aacute': 'Á',
  'Agrave': 'À',
  'Acircumflex': 'Â',
  'Atilde': 'Ã',
  'Ccedilla': 'Ç',
  'Eacute': 'É',
  'Ecircumflex': 'Ê',
  'Iacute': 'Í',
  'Oacute': 'Ó',
  'Ocircumflex': 'Ô',
  'Otilde': 'Õ',
  'Uacute': 'Ú',
  'comma': ',',
  'period': '.',
  'slash': '/',
  'hyphen': '-',
  'minus': '-',
  'colon': ':',
  'asterisk': '*',
  'dollar': r'$',
  'bullet': '•',
  'parenleft': '(',
  'parenright': ')',
  'zero': '0',
  'one': '1',
  'two': '2',
  'three': '3',
  'four': '4',
  'five': '5',
  'six': '6',
  'seven': '7',
  'eight': '8',
  'nine': '9',
};

_Font _readFont(_PdfDocument doc, Object? ref) {
  final f = doc.dict(ref);
  if (f == null) return _Font.fallback();
  final subtype = _nameOf(doc.resolve(f['Subtype']));
  final type0 = subtype == 'Type0';
  final toUnicode = <int, String>{};
  var twoBytes = type0;
  final cmap = doc.streamBytes(f['ToUnicode']);
  if (cmap != null) {
    final oneByteSpace = _parseCMap(cmap, toUnicode);
    if (oneByteSpace) twoBytes = false;
  }
  final widths = <int, double>{};
  var defaultWidth = 500.0;
  final differences = <int, String>{};
  if (type0) {
    final descendants = doc.resolve(f['DescendantFonts']);
    final cid = descendants is List && descendants.isNotEmpty
        ? doc.dict(descendants.first)
        : null;
    defaultWidth = _num(doc.resolve(cid?['DW']), 1000);
    final w = doc.resolve(cid?['W']);
    if (w is List) {
      var i = 0;
      while (i < w.length) {
        final a = doc.resolve(w[i]);
        final b = i + 1 < w.length ? doc.resolve(w[i + 1]) : null;
        if (a is int && b is List) {
          for (var k = 0; k < b.length; k++) {
            widths[a + k] = _num(doc.resolve(b[k]));
          }
          i += 2;
        } else if (a is int && b is int && i + 2 < w.length) {
          final v = _num(doc.resolve(w[i + 2]));
          for (var c = a; c <= b && c - a < 65536; c++) {
            widths[c] = v;
          }
          i += 3;
        } else {
          i++;
        }
      }
    }
  } else {
    final first = doc.resolve(f['FirstChar']);
    final list = doc.resolve(f['Widths']);
    if (first is int && list is List) {
      for (var k = 0; k < list.length; k++) {
        widths[first + k] = _num(doc.resolve(list[k]));
      }
      defaultWidth = _num(
        doc.resolve(doc.dict(f['FontDescriptor'])?['MissingWidth']),
        500,
      );
    }
    final enc = doc.dict(f['Encoding']);
    final diffs = doc.resolve(enc?['Differences']);
    if (diffs is List) {
      var code = 0;
      for (final d in diffs) {
        final v = doc.resolve(d);
        if (v is int) {
          code = v;
        } else if (v is _Name) {
          final ch =
              _glyphNames[v.name] ?? (v.name.length == 1 ? v.name : null);
          if (ch != null) differences[code] = ch;
          code++;
        }
      }
    }
  }
  return _Font(
    twoBytes: twoBytes,
    toUnicode: toUnicode,
    widths: widths,
    defaultWidth: defaultWidth,
    differences: differences,
  );
}

/// Lê bfchar e bfrange de uma CMap ToUnicode. Devolve true quando os
/// códigos têm um byte só.
bool _parseCMap(List<int> data, Map<int, String> out) {
  final lexer = _Lexer(data);
  var oneByte = false;
  String unicode(List<int> b) {
    final units = <int>[];
    for (var i = 0; i + 1 < b.length; i += 2) {
      units.add((b[i] << 8) | b[i + 1]);
    }
    if (b.length == 1) units.add(b[0]);
    return String.fromCharCodes(units);
  }

  int code(List<int> b) => b.fold(0, (v, x) => (v << 8) | x);

  final tokens = <Object?>[];
  while (!lexer.done) {
    final t = lexer.next(refs: false);
    if (t is _Op) {
      switch (t.name) {
        case 'endcodespacerange':
          if (tokens.isNotEmpty && tokens.first is _Str) {
            oneByte = (tokens.first! as _Str).bytes.length == 1;
          }
        case 'endbfchar':
          for (var i = 0; i + 1 < tokens.length; i += 2) {
            final src = tokens[i];
            final dst = tokens[i + 1];
            if (src is _Str && dst is _Str) {
              out[code(src.bytes)] = unicode(dst.bytes);
            }
          }
        case 'endbfrange':
          for (var i = 0; i + 2 < tokens.length; i += 3) {
            final lo = tokens[i];
            final hi = tokens[i + 1];
            final dst = tokens[i + 2];
            if (lo is! _Str || hi is! _Str) continue;
            final a = code(lo.bytes);
            final b = code(hi.bytes);
            if (b < a || b - a > 65535) continue;
            if (dst is _Str) {
              final base = List<int>.of(dst.bytes);
              for (var c = a; c <= b; c++) {
                out[c] = unicode(base);
                // Soma 1 no último par de bytes.
                if (base.length >= 2) {
                  var v = ((base[base.length - 2] << 8) | base.last) + 1;
                  base[base.length - 2] = (v >> 8) & 0xFF;
                  base[base.length - 1] = v & 0xFF;
                } else if (base.isNotEmpty) {
                  base[0] = (base[0] + 1) & 0xFF;
                }
              }
            } else if (dst is List) {
              for (var k = 0; k < dst.length && a + k <= b; k++) {
                final d = dst[k];
                if (d is _Str) out[a + k] = unicode(d.bytes);
              }
            }
          }
      }
      tokens.clear();
    } else {
      tokens.add(t);
    }
  }
  return oneByte;
}

// ---------------------------------------------------------------------------
// Conteúdo das páginas
// ---------------------------------------------------------------------------

/// Um pedaço de texto já posicionado na página.
class _Run {
  _Run(this.x0, this.x1, this.y, this.size, this.text);
  final double x0;
  final double x1;
  final double y;
  final double size;
  final String text;
}

typedef _M = List<double>;

_M _mul(_M a, _M b) => [
  a[0] * b[0] + a[1] * b[2],
  a[0] * b[1] + a[1] * b[3],
  a[2] * b[0] + a[3] * b[2],
  a[2] * b[1] + a[3] * b[3],
  a[4] * b[0] + a[5] * b[2] + b[4],
  a[4] * b[1] + a[5] * b[3] + b[5],
];

const _identity = <double>[1, 0, 0, 1, 0, 0];

class _TextReader {
  _TextReader(this.doc, this.runs);

  final _PdfDocument doc;
  final List<_Run> runs;
  final _fonts = <Object, _Font>{};

  void readPage(Map<String, Object?> page) {
    final contents = doc.resolve(page['Contents']);
    final parts = contents is List ? contents : [page['Contents']];
    final data = <int>[];
    for (final p in parts) {
      final bytes = doc.streamBytes(p);
      if (bytes != null) {
        data
          ..addAll(bytes)
          ..add(0x0A);
      }
    }
    _run(data, doc.dict(page['Resources']), _identity, 0);
  }

  _Font _font(Map<String, Object?>? resources, String name) {
    final fonts = doc.dict(resources?['Font']);
    final ref = fonts?[name];
    final key = ref is _Ref ? ref.number : (ref ?? name);
    return _fonts.putIfAbsent(key, () => _readFont(doc, ref));
  }

  void _run(
    List<int> data,
    Map<String, Object?>? resources,
    _M startCtm,
    int depth,
  ) {
    if (depth > 6) return;
    final lexer = _Lexer(data);
    final stack = <Object?>[];
    var ctm = startCtm;
    final saved = <_M>[];
    var tm = _identity;
    var tlm = _identity;
    var font = _Font.fallback();
    var size = 10.0;
    var charSpace = 0.0;
    var wordSpace = 0.0;
    var scale = 1.0;
    var leading = 0.0;
    var rise = 0.0;

    void show(List<int> bytes) {
      final m = _mul(tm, ctm);
      final buf = StringBuffer();
      var advance = 0.0;
      for (final (text, w, isSpace) in font.glyphs(bytes)) {
        buf.write(text);
        advance +=
            (w / 1000 * size + charSpace + (isSpace ? wordSpace : 0)) * scale;
      }
      final start = _mul([1, 0, 0, 1, 0, rise], m);
      tm = _mul([1, 0, 0, 1, advance, 0], tm);
      final end = _mul([1, 0, 0, 1, 0, rise], _mul(tm, ctm));
      final dev = size * math.sqrt(m[2] * m[2] + m[3] * m[3]);
      final text = buf.toString();
      if (text.trim().isEmpty && text.isEmpty) return;
      runs.add(_Run(start[4], end[4], start[5], dev <= 0 ? size : dev, text));
    }

    void nextLine(double tx, double ty) {
      tlm = _mul([1, 0, 0, 1, tx, ty], tlm);
      tm = tlm;
    }

    while (!lexer.done) {
      final t = lexer.next(refs: false);
      if (t is! _Op) {
        stack.add(t);
        continue;
      }
      double n(int i) => i < stack.length ? _num(stack[i]) : 0;
      switch (t.name) {
        case 'q':
          saved.add(ctm);
        case 'Q':
          if (saved.isNotEmpty) ctm = saved.removeLast();
        case 'cm':
          if (stack.length >= 6) {
            ctm = _mul([n(0), n(1), n(2), n(3), n(4), n(5)], ctm);
          }
        case 'BT':
          tm = _identity;
          tlm = _identity;
        case 'Tf':
          if (stack.length >= 2 && stack[0] is _Name) {
            font = _font(resources, (stack[0]! as _Name).name);
            size = n(1);
          }
        case 'Tc':
          charSpace = n(0);
        case 'Tw':
          wordSpace = n(0);
        case 'Tz':
          scale = n(0) / 100;
        case 'TL':
          leading = n(0);
        case 'Ts':
          rise = n(0);
        case 'Td':
          nextLine(n(0), n(1));
        case 'TD':
          leading = -n(1);
          nextLine(n(0), n(1));
        case 'Tm':
          if (stack.length >= 6) {
            tlm = [n(0), n(1), n(2), n(3), n(4), n(5)];
            tm = tlm;
          }
        case 'T*':
          nextLine(0, -leading);
        case 'Tj':
          if (stack.isNotEmpty && stack.last is _Str) {
            show((stack.last! as _Str).bytes);
          }
        case "'":
          nextLine(0, -leading);
          if (stack.isNotEmpty && stack.last is _Str) {
            show((stack.last! as _Str).bytes);
          }
        case '"':
          if (stack.length >= 3) {
            wordSpace = n(0);
            charSpace = n(1);
          }
          nextLine(0, -leading);
          if (stack.isNotEmpty && stack.last is _Str) {
            show((stack.last! as _Str).bytes);
          }
        case 'TJ':
          final list = stack.isNotEmpty ? stack.last : null;
          if (list is List) {
            for (final item in list) {
              if (item is _Str) {
                show(item.bytes);
              } else if (item is num) {
                final tx = -item / 1000 * size * scale;
                tm = _mul([1, 0, 0, 1, tx, 0], tm);
              }
            }
          }
        case 'Do':
          if (stack.isNotEmpty && stack.last is _Name) {
            final xobjects = doc.dict(resources?['XObject']);
            final ref = xobjects?[(stack.last! as _Name).name];
            final form = doc.resolve(ref);
            if (form is _Stream && _nameOf(form.dict['Subtype']) == 'Form') {
              final bytes = doc.streamBytes(ref);
              if (bytes != null) {
                final mx = doc.resolve(form.dict['Matrix']);
                final matrix = mx is List && mx.length == 6
                    ? [for (final v in mx) _num(doc.resolve(v))]
                    : _identity;
                _run(
                  bytes,
                  doc.dict(form.dict['Resources']) ?? resources,
                  _mul(matrix, ctm),
                  depth + 1,
                );
              }
            }
          }
        case 'BI':
          // Imagem no meio do conteúdo: pula até o EI.
          while (lexer.pos < data.length - 2) {
            if (data[lexer.pos] == 0x45 &&
                data[lexer.pos + 1] == 0x49 &&
                (lexer.pos == 0 || _isSpace(data[lexer.pos - 1])) &&
                (lexer.pos + 2 >= data.length ||
                    _isSpace(data[lexer.pos + 2]))) {
              lexer.pos += 2;
              break;
            }
            lexer.pos++;
          }
      }
      stack.clear();
    }
  }
}

/// Junta os pedaços em linhas: mesma altura, da esquerda para a direita.
/// Um vão grande entre dois pedaços vira três espaços (costuma separar
/// colunas).
List<String> _layout(List<_Run> runs) {
  final visible = runs.where((r) => r.text.trim().isNotEmpty).toList()
    ..sort((a, b) {
      final dy = b.y.compareTo(a.y);
      return dy != 0 ? dy : a.x0.compareTo(b.x0);
    });
  final lines = <List<_Run>>[];
  for (final r in visible) {
    final last = lines.isEmpty ? null : lines.last;
    if (last != null &&
        (last.first.y - r.y).abs() <= math.max(1.0, 0.45 * r.size)) {
      last.add(r);
    } else {
      lines.add([r]);
    }
  }
  final out = <String>[];
  for (final line in lines) {
    line.sort((a, b) => a.x0.compareTo(b.x0));
    final buf = StringBuffer();
    double? end;
    for (final r in line) {
      if (end != null) {
        final gap = r.x0 - end;
        if (gap > 2 * r.size) {
          buf.write('   ');
        } else if (gap > 0.2 * r.size &&
            !buf.toString().endsWith(' ') &&
            !r.text.startsWith(' ')) {
          buf.write(' ');
        }
      }
      buf.write(r.text);
      end = end == null ? r.x1 : math.max(end, r.x1);
    }
    final text = buf.toString().replaceAll(RegExp(r'[ \t]+$'), '');
    if (text.trim().isNotEmpty) out.add(text);
  }
  return out;
}
