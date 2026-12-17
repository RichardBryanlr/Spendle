/// Cores dos mercados da lista de compras: uma cor principal e uma cor de
/// destaque para cada mercado, como as cores das redes mais conhecidas. As
/// cores são aproximadas (não são as marcas oficiais), servem só para
/// pintar o cartão do mercado no app e a pessoa pode trocar as duas.
library;

import '../data/models/models.dart';

class MarketColorPair {
  const MarketColorPair(this.color, this.accent);

  /// Cor principal (ARGB): o fundo do cartão do mercado.
  final int color;

  /// Cor de destaque (ARGB): a faixa e os detalhes do cartão.
  final int accent;
}

/// Redes conhecidas: o nome do mercado contém um destes nomes (sem acento,
/// em minúsculas, como palavra) e o cartão já nasce com as cores da rede.
const knownMarketColors = <(List<String>, MarketColorPair)>[
  // Azul com o amarelo do sol.
  (['assai'], MarketColorPair(0xFF15428E, 0xFFF6A800)),
  // Verde do nome com o laranja do "A".
  (['atacadao'], MarketColorPair(0xFF009846, 0xFFEF7F1A)),
  // Azul e vermelho.
  (['carrefour'], MarketColorPair(0xFF005BAD, 0xFFE30613)),
  // Azul com branco.
  (['sams', 'sam s'], MarketColorPair(0xFF0067A0, 0xFFFFFFFF)),
];

/// Combinações prontas para os outros mercados, pela posição na lista.
const classicMarketColors = <MarketColorPair>[
  MarketColorPair(0xFF4A6B32, 0xFFC6F432), // musgo e lima
  MarketColorPair(0xFF2E8B57, 0xFFF4A62A), // verde e laranja
  MarketColorPair(0xFF1F3A5F, 0xFFB8924A), // marinho e dourado
  MarketColorPair(0xFF7A1F3D, 0xFFF2C14E), // vinho e mostarda
  MarketColorPair(0xFF1F7A6D, 0xFFF7E7B4), // petróleo e creme
  MarketColorPair(0xFF5B3FA0, 0xFFF5A6C8), // roxo e rosa
  MarketColorPair(0xFFB5532E, 0xFFFFE08A), // terracota e amarelo
  MarketColorPair(0xFF3A3F44, 0xFF9BE15D), // grafite e verde-limão
];

/// Cores que as bolinhas do editor oferecem para cada uma das duas partes.
const marketColorChoices = <int>[
  0xFF4A6B32,
  0xFF2E8B57,
  0xFF1F7A6D,
  0xFF1E6F8C,
  0xFF1F4FA8,
  0xFF1F3A5F,
  0xFF5B3FA0,
  0xFF7A1F3D,
  0xFFE0452B,
  0xFFB5532E,
  0xFF3A3F44,
  0xFF1C1C1E,
];
const marketAccentChoices = <int>[
  0xFFFFC72C,
  0xFFFFD23F,
  0xFFF4A62A,
  0xFFE63B3B,
  0xFFC6F432,
  0xFF9BE15D,
  0xFFBFE3FF,
  0xFFF5A6C8,
  0xFFF7E7B4,
  0xFFB8924A,
  0xFFFFFFFF,
  0xFF1C1C1E,
];

String _plain(String text) {
  const from = 'áàâãäéèêëíìîïóòôõöúùûüçñ';
  const to = 'aaaaaeeeeiiiiooooouuuucn';
  final buffer = StringBuffer();
  for (final ch in text.toLowerCase().split('')) {
    final i = from.indexOf(ch);
    buffer.write(i < 0 ? ch : to[i]);
  }
  return buffer.toString();
}

/// As cores da rede que o nome indica, ou null. "Assaí Atacadista" e
/// "assai da marginal" viram Assaí; "Sam's Club" vira Sams.
MarketColorPair? knownColorsFor(String name) {
  final words = ' ${_plain(name).replaceAll(RegExp(r'[^a-z0-9]+'), ' ')} ';
  if (words.trim().isEmpty) return null;
  for (final (aliases, pair) in knownMarketColors) {
    for (final alias in aliases) {
      if (words.contains(' $alias ')) return pair;
    }
  }
  return null;
}

/// Cores sugeridas para um mercado novo: as da rede, se o nome for de uma
/// rede conhecida, ou uma combinação pronta pela posição.
MarketColorPair suggestedMarketColors(String name, int position) =>
    knownColorsFor(name) ??
    classicMarketColors[position.abs() % classicMarketColors.length];

/// Cores com que o mercado aparece: as escolhidas, ou as sugeridas.
MarketColorPair marketColorsOf(Market market) {
  final fallback = suggestedMarketColors(market.name, market.position);
  return MarketColorPair(
    market.color ?? fallback.color,
    market.accentColor ?? fallback.accent,
  );
}
