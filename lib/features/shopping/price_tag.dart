/// Leitura da etiqueta de preço da prateleira: do texto que a câmera achou
/// na foto, tira o preço, o nome do produto e o código de barras.
///
/// Na etiqueta o preço é o número maior; o preço por quilo ou por litro vem
/// pequeno, e na promoção ("de R$ 9,99 por R$ 7,99") vale o do "por".
///
/// No atacarejo a etiqueta traz dois preços: o de varejo e o "a partir de 3
/// un", às vezes também a caixa ("CX/24 UN R$ 83,76"). O preço do item é o
/// de varejo, e os outros viram preços por quantidade ([PriceTier]).
/// Função pura, testada em `test/price_tag_test.dart`.
library;

import '../../data/models/models.dart' show PriceTier, cleanPriceTiers;
import '../receipts/nfce.dart';

/// Uma linha de texto da foto: o texto, a altura das letras e onde fica
/// (de cima para baixo).
class TagLine {
  const TagLine(
    this.text, {
    required this.height,
    required this.top,
    this.left = 0,
    this.width,
  });

  final String text;
  final double height;
  final double top;

  /// Onde a linha começa e a largura dela, para saber de que coluna da
  /// etiqueta é cada preço. Sem a largura, conta pelo número de letras.
  final double left;
  final double? width;

  double get _width => width ?? text.length * height * 0.55;

  /// Meio horizontal do trecho [start, end) do texto.
  double xOf(int start, int end) {
    final n = text.isEmpty ? 1 : text.length;
    return left + _width * ((start + end) / 2) / n;
  }
}

/// O que deu para ler da etiqueta.
class PriceTag {
  const PriceTag({
    this.priceCents,
    this.name,
    this.barcode,
    this.tiers = const [],
  });

  /// Preço de uma unidade (o de varejo, no atacarejo).
  final int? priceCents;
  final String? name;
  final String? barcode;

  /// Preços por quantidade: "a partir de 3 un", a caixa com 24...
  final List<PriceTier> tiers;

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
  r'^(oferta|promo[cç][aã]o|pre[cç]o|unidade|unit[aá]rio|c[oó]d|validade|v[aá]lido|leve|pague|r\$|varejo|atacado|atacarejo|a\s*partir|acima|compre|levando|comprando|cx\b|caixa|fardo)',
  caseSensitive: false,
);

// Faixas do atacarejo. Cada uma acha a quantidade mínima no texto.
final _fromQty = [
  RegExp(r'a\s*partir\s*d[eao]\s*(\d{1,3})', caseSensitive: false),
  RegExp(r'acima\s*d[eao]\s*(\d{1,3})', caseSensitive: false),
  RegExp(
    r'(?:levando|comprando|leve|compre)\s*(\d{1,3})(?!\s*pague)',
    caseSensitive: false,
  ),
  RegExp(
    r'(\d{1,3})\s*(?:un\w*\.?|p[cç]\w*)?\s*ou\s*mais',
    caseSensitive: false,
  ),
];
final _retail = RegExp(
  r'\bvarejo\b|\bpre[cç]o\s*normal\b',
  caseSensitive: false,
);
// "Leve 3 pague 2": cada uma sai por 2/3 do preço normal.
final _takePay = RegExp(
  r'leve\s*(\d{1,3})\s*(?:un\w*)?\s*pague\s*(\d{1,3})',
  caseSensitive: false,
);
// "CX/24 UN R$ 83,76", "Caixa c/ 12 R$ 40,00", "Fardo com 6 un 23,94".
final _box = RegExp(
  r'(?:cx|caixa|fardo|pct|pacote|emb)\.?\s*(?:c\s*/|com|/|c\.?)?\s*(\d{1,3})\s*(?:un\w*)?\s*(?:r\s*\$)?\s*(\d{1,4})\s*[,.]\s*(\d{2})(?!\d)',
  caseSensitive: false,
);

/// Um preço achado na etiqueta.
class _Candidate {
  _Candidate(this.cents, this.line, this.x, this.score);

  final int cents;
  final int line;
  final double x;
  final double score;
}

/// Onde começa uma faixa (ou o "varejo") na etiqueta.
class _Header {
  _Header(this.minQty, this.line, this.x);

  /// null = o preço de varejo.
  final int? minQty;
  final int line;
  final double x;
}

PriceTag readPriceTag(List<TagLine> lines) {
  final sorted = [...lines]..sort((a, b) => a.top.compareTo(b.top));

  // Preço: o candidato com a maior nota (altura das letras, menos se for
  // preço por quilo ou o "de" da promoção, mais se for o "por").
  final candidates = <_Candidate>[];
  final boxes = <PriceTier>[];
  for (var k = 0; k < sorted.length; k++) {
    final l = sorted[k];
    final text = l.text.trim();
    // A caixa fechada: o preço dela é do pacote todo, não de uma unidade.
    final boxAt = <int>{};
    for (final m in _box.allMatches(text)) {
      final qty = int.parse(m[1]!);
      final total = int.parse(m[2]!) * 100 + int.parse(m[3]!);
      if (qty > 1 && total > 0) {
        boxes.add(
          PriceTier(minQuantity: qty, unitCents: (total / qty).round()),
        );
      }
      boxAt.add(m.start + m[0]!.length);
    }
    final found = <(int, int, int)>[]; // (centavos, início, fim)
    for (final m in _price.allMatches(text)) {
      if (boxAt.contains(m.end)) continue;
      found.add((int.parse(m[1]!) * 100 + int.parse(m[2]!), m.start, m.end));
    }
    if (found.isEmpty) {
      final s = _split.firstMatch(text) ?? _glued.firstMatch(text);
      if (s != null) {
        found.add((int.parse(s[1]!) * 100 + int.parse(s[2]!), 0, text.length));
      }
    }
    final prev = k > 0 ? sorted[k - 1].text.toLowerCase() : '';
    final unit = _unit.hasMatch(text) || _unit.hasMatch(prev);
    for (final (cents, at, end) in found) {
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
      candidates.add(_Candidate(cents, k, l.xOf(at, end), unit ? 0 : score));
    }
  }

  // Atacarejo: cada faixa ("a partir de 3 un") e o "varejo" ficam com o
  // preço mais perto, logo abaixo e na mesma coluna.
  final headers = <_Header>[];
  int? takePay; // "leve 3 pague 2": (3 << 8) | 2
  for (var k = 0; k < sorted.length; k++) {
    final l = sorted[k];
    final text = l.text;
    // "A PARTIR DE" numa linha e "3 UN R$" na de baixo, na mesma coluna
    // (a linha seguinte na leitura pode ser a da outra coluna).
    final center = l.xOf(0, text.length);
    final below =
        [
          for (var j = k + 1; j < sorted.length; j++)
            if (sorted[j].top - l.top <= l.height * 2.2) sorted[j],
        ]..sort(
          (a, b) => (a.xOf(0, a.text.length) - center).abs().compareTo(
            (b.xOf(0, b.text.length) - center).abs(),
          ),
        );
    final next = below.isEmpty ? '' : below.first.text;
    final joined = '$text $next';
    final tp = _takePay.firstMatch(joined);
    if (tp != null) {
      final take = int.parse(tp[1]!);
      final pay = int.parse(tp[2]!);
      if (take > pay && pay > 0) takePay = (take << 8) | pay;
      continue;
    }
    for (final re in _fromQty) {
      final m = re.firstMatch(joined);
      if (m == null || m.start >= text.length) continue;
      final qty = int.parse(m[1]!);
      if (qty > 1) {
        final end = m.end.clamp(0, text.length).toInt();
        headers.add(_Header(qty, k, l.xOf(m.start, end)));
      }
      break;
    }
    for (final m in _retail.allMatches(text)) {
      headers.add(_Header(null, k, l.xOf(m.start, m.end)));
    }
  }

  final taken = <_Candidate>{};
  final tiers = <PriceTier>[...boxes];
  int? retail;
  if (headers.isNotEmpty) {
    // A distância de cada preço até a faixa: linhas abaixo e colunas ao lado.
    double cost(_Header h, _Candidate c) {
      final dy = sorted[c.line].top - sorted[h.line].top;
      final lh = sorted[h.line].height;
      if (dy < -lh * 0.5) return double.infinity; // acima da faixa
      return dy.abs() + 1.5 * (c.x - h.x).abs();
    }

    // Os pares mais perto primeiro, cada preço numa faixa só.
    final pairs = <(double, _Header, _Candidate)>[
      for (final h in headers)
        for (final c in candidates)
          if (c.score > 0 && cost(h, c).isFinite) (cost(h, c), h, c),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    final done = <_Header>{};
    for (final (_, h, c) in pairs) {
      if (done.contains(h) || taken.contains(c)) continue;
      done.add(h);
      taken.add(c);
      if (h.minQty == null) {
        retail = c.cents;
      } else {
        tiers.add(PriceTier(minQuantity: h.minQty!, unitCents: c.cents));
      }
    }
  }

  // Preço: o candidato com a maior nota que não é de uma faixa.
  int? price = retail;
  if (price == null) {
    var best = 0.0;
    for (final c in candidates) {
      if (taken.contains(c) || c.score <= best) continue;
      best = c.score;
      price = c.cents;
    }
  }
  if (takePay != null && price != null) {
    final take = takePay >> 8;
    final pay = takePay & 0xff;
    tiers.add(
      PriceTier(minQuantity: take, unitCents: (price * pay / take).round()),
    );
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

  return PriceTag(
    priceCents: price,
    name: name,
    barcode: barcode,
    tiers: cleanPriceTiers(tiers, normalCents: price),
  );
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
