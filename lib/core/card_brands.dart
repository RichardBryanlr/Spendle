/// Cores dos bancos mais comuns no Brasil, para o cartão ficar com a cara do
/// cartão de verdade. As cores são aproximadas das marcas (não são os
/// arquivos oficiais) e servem só para desenhar o cartão no app.
class CardBrand {
  const CardBrand({
    required this.name,
    required this.color,
    required this.aliases,
  });

  /// Nome mostrado no botão do banco (e sugerido como apelido).
  final String name;

  /// Cor ARGB do cartão.
  final int color;

  /// Jeitos de escrever o nome do banco no apelido, já sem acento e em
  /// minúsculas. Basta o apelido conter um deles como palavra.
  final List<String> aliases;
}

const cardBrands = <CardBrand>[
  CardBrand(
    name: 'Nubank',
    color: 0xFF820AD1,
    aliases: ['nubank', 'nu', 'roxinho', 'ultravioleta'],
  ),
  CardBrand(
    name: 'Itaú',
    color: 0xFFEC7000,
    aliases: ['itau', 'personnalite', 'iti'],
  ),
  CardBrand(name: 'Inter', color: 0xFFFF7A00, aliases: ['inter']),
  CardBrand(name: 'Santander', color: 0xFFEC0000, aliases: ['santander']),
  CardBrand(name: 'Bradesco', color: 0xFFCC092F, aliases: ['bradesco']),
  CardBrand(
    name: 'Banco do Brasil',
    color: 0xFFFCD800,
    aliases: ['banco do brasil', 'bb', 'ourocard'],
  ),
  CardBrand(name: 'Caixa', color: 0xFF005CA9, aliases: ['caixa', 'cef']),
  CardBrand(name: 'C6 Bank', color: 0xFF242424, aliases: ['c6']),
  CardBrand(name: 'PicPay', color: 0xFF11C76F, aliases: ['picpay']),
  CardBrand(
    name: 'Mercado Pago',
    color: 0xFF009EE3,
    aliases: ['mercado pago', 'mercadopago', 'mercado livre'],
  ),
  CardBrand(name: 'BTG', color: 0xFF0B2A4A, aliases: ['btg']),
  CardBrand(name: 'XP', color: 0xFF1D1D1B, aliases: ['xp']),
  CardBrand(name: 'Neon', color: 0xFF00C2D1, aliases: ['neon']),
  CardBrand(name: 'Next', color: 0xFF00D65F, aliases: ['next']),
  CardBrand(
    name: 'Will Bank',
    color: 0xFFFFD100,
    aliases: ['will', 'willbank'],
  ),
  CardBrand(
    name: 'PagBank',
    color: 0xFF1BB99A,
    aliases: ['pagbank', 'pagseguro'],
  ),
  CardBrand(name: 'Sicredi', color: 0xFF3FA110, aliases: ['sicredi']),
  CardBrand(name: 'Sicoob', color: 0xFF00A091, aliases: ['sicoob']),
  CardBrand(name: 'Banrisul', color: 0xFF0060A9, aliases: ['banrisul']),
  CardBrand(name: 'Original', color: 0xFF00A859, aliases: ['original']),
];

/// Outras cores para quem não quer a cor do banco.
const classicCardColors = <int>[
  0xFF4A6B32, // musgo
  0xFFC6F432, // lima
  0xFF1C1C1E, // preto
  0xFF3A3F44, // grafite
  0xFF9AA3AD, // prata
  0xFFB8924A, // dourado
  0xFF1F3A5F, // marinho
  0xFF1E6F8C, // oceano
  0xFF1F7A6D, // petróleo
  0xFF7A1F3D, // vinho
  0xFFB5532E, // terracota
  0xFF5B3FA0, // roxo
  0xFFC2577A, // rosé
  0xFFE8A0BF, // rosa claro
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

/// O banco que o apelido indica, ou `null`. "Nubank Ultravioleta", "meu itaú"
/// e "Cartão BB" são reconhecidos; "Internet" não vira Inter, porque o nome
/// precisa aparecer como palavra inteira.
CardBrand? brandForNickname(String nickname) {
  final words = ' ${_plain(nickname).replaceAll(RegExp(r'[^a-z0-9]+'), ' ')} ';
  if (words.trim().isEmpty) return null;
  for (final brand in cardBrands) {
    for (final alias in brand.aliases) {
      if (words.contains(' $alias ')) return brand;
    }
  }
  return null;
}
