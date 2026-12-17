/// Códigos de barras de produto (EAN-13, EAN-8, UPC-A, UPC-E): conferir o
/// dígito verificador e comparar o mesmo produto escrito de jeitos
/// diferentes (UPC-A com ou sem o zero na frente, UPC-E curto).
library;

/// Só os números do código.
String barcodeDigits(String raw) => raw.replaceAll(RegExp(r'\D'), '');

/// O dígito verificador do GTIN (EAN-8, UPC-A, EAN-13, GTIN-14) bate?
bool isValidGtin(String digits) {
  if (!RegExp(r'^\d+$').hasMatch(digits)) return false;
  if (![8, 12, 13, 14].contains(digits.length)) return false;
  var sum = 0;
  // Da direita para a esquerda, sem o verificador: peso 3, 1, 3, 1...
  for (var i = digits.length - 2, w = 3; i >= 0; i--, w = 4 - w) {
    sum += int.parse(digits[i]) * w;
  }
  final check = (10 - sum % 10) % 10;
  return check == int.parse(digits[digits.length - 1]);
}

/// Abre um UPC-E de 8 números (ex.: 04252614) no UPC-A de 12 que ele
/// representa. Devolve null se não for um UPC-E válido.
String? expandUpcE(String digits) {
  if (digits.length != 8 || !RegExp(r'^[01]\d{7}$').hasMatch(digits)) {
    return null;
  }
  final ns = digits[0];
  final d = digits.substring(1, 7);
  final check = digits[7];
  final last = d[5];
  final String body;
  switch (last) {
    case '0' || '1' || '2':
      body = '${d.substring(0, 2)}${last}0000${d.substring(2, 5)}';
    case '3':
      body = '${d.substring(0, 3)}00000${d.substring(3, 5)}';
    case '4':
      body = '${d.substring(0, 4)}00000${d[4]}';
    default:
      body = '${d.substring(0, 5)}0000$last';
  }
  final upcA = '$ns$body$check';
  return isValidGtin(upcA) ? upcA : null;
}

/// O código lido ou digitado, só com números, se for um código de produto
/// válido; null se não for (um código interno da fábrica, um número
/// incompleto ou com um dígito trocado).
String? productBarcode(String raw) {
  // Aceita espaços, pontos e traços entre os números, nada além disso.
  if (!RegExp(r'^[\d\s.\-]+$').hasMatch(raw.trim())) return null;
  final d = barcodeDigits(raw);
  if (isValidGtin(d)) return d;
  if (expandUpcE(d) != null) return d;
  return null;
}

/// O código no formato de 13 números (ou 8 do EAN-8) que as bases de
/// produtos usam: UPC-A ganha o zero na frente, UPC-E é aberto antes.
String searchBarcode(String code) {
  var d = barcodeDigits(code);
  if (d.length == 8 && !isValidGtin(d)) d = expandUpcE(d) ?? d;
  if (d.length == 12) d = '0$d';
  if (d.length == 14 && d.startsWith('0')) d = d.substring(1);
  return d;
}

/// Chave para comparar códigos: o mesmo produto em UPC-A (12), EAN-13 com
/// zero na frente ou GTIN-14 dá a mesma chave.
String barcodeKey(String code) {
  var d = searchBarcode(code);
  while (d.length > 8 && d.startsWith('0')) {
    d = d.substring(1);
  }
  return d;
}

/// Os dois códigos são do mesmo produto?
bool sameBarcode(String? a, String? b) {
  if (a == null || b == null || a.isEmpty || b.isEmpty) return false;
  if (a == b) return true;
  return barcodeKey(a) == barcodeKey(b);
}
