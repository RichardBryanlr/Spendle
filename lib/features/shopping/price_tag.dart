/// Leitura da etiqueta de preço da prateleira: do texto que a câmera achou
/// na foto, tira o preço, o nome do produto e o código de barras.
///
/// Na etiqueta o preço é o número maior; o preço por quilo ou por litro vem
/// pequeno, e na promoção ("de R$ 9,99 por R$ 7,99") vale o do "por".
/// Função pura, testada em `test/price_tag_test.dart`.
library;

import '../receipts/nfce.dart';

/// Uma linha de texto da foto: o texto, a altura das letras e onde fica
/// (de cima para baixo).
class TagLine {
  const TagLine(this.text, {required this.height, required this.top});

  final String text;
  final double height;
  final double top;
}

/// O que deu para ler da etiqueta.
class PriceTag {
  const PriceTag({this.priceCents, this.name, this.barcode});

  final int? priceCents;
  final String? name;
  final String? barcode;

  bool get isEmpty => priceCents == null && name == null && barcode == null;
}

final _price = RegExp(r'(\d{1,4})\s*[,.]\s*(\d{2})(?!\d)');
// "12 99" ou "R$1299": os centavos pequenos no alto da etiqueta.
final _split = RegExp(r'^\D{0,4}(\d{1,3})\s+(\d{2})\D{0,3}$');
final _glued = RegExp(r'R\s*\$\s*(\d{1,3})(\d{2})\b', caseSensitive: false);
final _unit = RegExp(
  r'(/\s*(kg|l|lt|un|100\s*g|ml)\b)|(\bpor\s+(kg|quilo|litro|unidade|100\s*g))|(\bpre[cç]o\s+(por|do|da|unit))',
  caseSensitive: false,
);
final _stop = RegExp(
  r'^(oferta|promo[cç][aã]o|pre[cç]o|unidade|unit[aá]rio|c[oó]d|validade|v[aá]lido|leve|pague|r\$)',
  caseSensitive: false,
);

PriceTag readPriceTag(List<TagLine> lines) {
  final sorted = [...lines]..sort((a, b) => a.top.compareTo(b.top));

  // Preço: o candidato com a maior nota (altura das letras, menos se for
  // preço por quilo ou o "de" da promoção, mais se for o "por").
  int? price;
  var best = 0.0;
  for (var k = 0; k < sorted.length; k++) {
    final l = sorted[k];
    final text = l.text.trim();
    final found = <(int, int)>[]; // (centavos, posição no texto)
    for (final m in _price.allMatches(text)) {
      found.add((int.parse(m[1]!) * 100 + int.parse(m[2]!), m.start));
    }
    if (found.isEmpty) {
      final s = _split.firstMatch(text) ?? _glued.firstMatch(text);
      if (s != null) found.add((int.parse(s[1]!) * 100 + int.parse(s[2]!), 0));
    }
    final prev = k > 0 ? sorted[k - 1].text.toLowerCase() : '';
    final unit = _unit.hasMatch(text) || _unit.hasMatch(prev);
    for (final (cents, at) in found) {
      if (cents <= 0) continue;
      final before = text.substring(0, at).toLowerCase();
      var score = l.height;
      if (unit) score *= 0.3;
      if (RegExp(r'\bpor\b').hasMatch(before) ||
          RegExp(r'^por\b').hasMatch(prev.trim())) {
        score *= 1.5;
      }
      if (RegExp(r'\bde\b').hasMatch(before) && found.length > 1) {
        score *= 0.5;
      }
      if (score > best) {
        best = score;
        price = cents;
      }
    }
  }

  // Código de barras: 8, 12, 13 ou 14 números que conferem.
  String? barcode;
  for (final l in sorted) {
    for (final m in RegExp(r'\d[\d ]{6,17}\d').allMatches(l.text)) {
      final digits = m[0]!.replaceAll(' ', '');
      if (isValidGtin(digits)) {
        barcode = digits;
        break;
      }
    }
    if (barcode != null) break;
  }

  // Nome: a primeira linha (de cima) que é texto de verdade; se a de baixo
  // tiver o mesmo tamanho e vier colada, é a continuação do nome.
  bool isName(TagLine l) {
    final t = l.text.trim();
    final letters = RegExp(r'[A-Za-zÀ-ÿ]').allMatches(t).length;
    return letters >= 3 &&
        letters / t.replaceAll(' ', '').length >= 0.6 &&
        !_stop.hasMatch(t) &&
        !_unit.hasMatch(t) &&
        !_price.hasMatch(t);
  }

  String? name;
  for (var k = 0; k < sorted.length; k++) {
    final l = sorted[k];
    if (!isName(l)) continue;
    final parts = [l.text.trim()];
    if (k + 1 < sorted.length) {
      final n = sorted[k + 1];
      final close = n.top - l.top <= l.height * 1.8;
      final same = (n.height - l.height).abs() <= l.height * 0.3;
      if (close && same && isName(n)) parts.add(n.text.trim());
    }
    name = _tidy(parts.join(' '));
    break;
  }

  return PriceTag(priceCents: price, name: name, barcode: barcode);
}

/// "ARROZ TIO JOAO 5KG" → "Arroz Tio Joao 5kg".
String _tidy(String s) => s
    .replaceAll(RegExp(r'\s+'), ' ')
    .split(' ')
    .map((w) {
      if (w.isEmpty) return w;
      final lower = w.toLowerCase();
      // Medidas ficam minúsculas: 5kg, 500ml, 1l.
      if (RegExp(r'^\d').hasMatch(w)) return lower;
      return lower[0].toUpperCase() + lower.substring(1);
    })
    .join(' ');
