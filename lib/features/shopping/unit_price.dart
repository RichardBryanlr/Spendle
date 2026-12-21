/// Preço por quilo, litro ou unidade: tira o tamanho da embalagem do nome
/// do produto ("Nescau 990g", "Leite 12x1L", "Achocolatado 2,01KG") e diz
/// qual tamanho sai mais em conta. Funções puras, testadas em
/// `test/unit_price_test.dart`.
library;

/// O que a embalagem mede.
enum PackKind {
  /// Peso, guardado em gramas; o preço é por kg.
  mass,

  /// Volume, guardado em ml; o preço é por litro.
  volume,

  /// Unidades; o preço é por unidade.
  count,
}

/// Tamanho de uma embalagem, já na unidade base (g, ml ou unidades).
class PackSize {
  const PackSize(this.kind, this.amount, {required this.text});

  final PackKind kind;

  /// Em gramas, ml ou unidades.
  final double amount;

  /// Como estava escrito no nome ("990g", "2,01 kg").
  final String text;

  /// Quantas unidades de preço (kg, L ou un.) a embalagem tem.
  double get perUnitBase => kind == PackKind.count ? amount : amount / 1000;
}

final _size = RegExp(
  r'(?:(\d{1,3})\s*[x×]\s*)?(\d+(?:[.,]\d+)?)\s*'
  r'(kg|kgs|quilos?|g|gr|grs|gramas?|mg|l|lt|lts|litros?|ml|un|und|unid|unidades?)'
  r'(?![a-z])',
  caseSensitive: false,
);

/// Tamanho da embalagem escrito em [name], ou null. Com mais de um, vale o
/// último ("Nescau 2,01kg Rende 22L" é raro; "Leite 6x1L" vira 6 litros).
PackSize? packSizeOf(String name) {
  PackSize? found;
  for (final m in _size.allMatches(name)) {
    final times = int.tryParse(m[1] ?? '') ?? 1;
    final n = double.tryParse(m[2]!.replaceAll(',', '.'));
    if (n == null || n <= 0 || times <= 0) continue;
    final unit = m[3]!.toLowerCase();
    final (kind, factor) = switch (unit) {
      'kg' || 'kgs' || 'quilo' || 'quilos' => (PackKind.mass, 1000.0),
      'mg' => (PackKind.mass, 0.001),
      'g' || 'gr' || 'grs' || 'grama' || 'gramas' => (PackKind.mass, 1.0),
      'l' || 'lt' || 'lts' || 'litro' || 'litros' => (PackKind.volume, 1000.0),
      'ml' => (PackKind.volume, 1.0),
      _ => (PackKind.count, 1.0),
    };
    found = PackSize(kind, n * factor * times, text: m[0]!.trim());
  }
  return found;
}

/// Preço por kg, litro ou unidade, em centavos (arredondado).
int unitPriceCents(int priceCents, PackSize size) =>
    (priceCents / size.perUnitBase).round();

/// Rótulo da unidade do preço: "kg", "L" ou "un.".
String unitLabel(PackKind kind) => switch (kind) {
  PackKind.mass => 'kg',
  PackKind.volume => 'L',
  PackKind.count => 'un.',
};

/// Resultado da comparação entre duas embalagens do mesmo produto.
class SizeComparison {
  const SizeComparison({
    required this.kind,
    required this.aPerUnit,
    required this.bPerUnit,
  });

  final PackKind kind;

  /// Preço por kg, L ou unidade de cada opção, em centavos.
  final int aPerUnit;
  final int bPerUnit;

  /// A opção B sai mais em conta.
  bool get bCheaper => bPerUnit < aPerUnit;

  /// As duas saem igual por kg, L ou unidade.
  bool get same => aPerUnit == bPerUnit;

  /// Quantos % a mais em conta (sobre o preço por unidade da mais cara).
  double get percent {
    final hi = aPerUnit > bPerUnit ? aPerUnit : bPerUnit;
    final lo = aPerUnit > bPerUnit ? bPerUnit : aPerUnit;
    return hi == 0 ? 0 : (hi - lo) * 100 / hi;
  }
}

/// Compara a opção A ([aCents] em [a]) com a B ([bCents] em [b]). null
/// quando falta preço ou as duas não medem a mesma coisa (peso com volume).
SizeComparison? compareSizes(PackSize a, int aCents, PackSize b, int bCents) {
  if (a.kind != b.kind || aCents <= 0 || bCents <= 0) return null;
  return SizeComparison(
    kind: a.kind,
    aPerUnit: unitPriceCents(aCents, a),
    bPerUnit: unitPriceCents(bCents, b),
  );
}

/// O nome do produto com o tamanho trocado ("Nescau 990g" → "Nescau
/// 2,01kg"). Sem tamanho no nome, o novo vai no fim.
String renameWithSize(String name, String newSize) {
  final matches = _size.allMatches(name).toList();
  if (matches.isEmpty) return '${name.trim()} $newSize';
  final m = matches.last;
  return name.replaceRange(m.start, m.end, newSize).trim();
}
