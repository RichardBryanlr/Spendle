/// Utilitários de dinheiro.
///
/// Todos os valores são guardados como **centavos inteiros** (`int`).
/// O protótipo guardava strings formatadas ("R$ 1.234,56") e convertia com
/// regras diferentes em cada tela, o que gerava somas erradas e valores
/// negativos perdidos. Aqui existe uma única forma de formatar e de ler.
library;

import 'package:intl/intl.dart';

final NumberFormat _brl = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');

/// Formata centavos como moeda brasileira: `123456` -> `R$ 1.234,56`.
String formatCents(int cents) => _brl.format(cents / 100);

/// Lê um texto digitado (ex.: "R$ 1.234,56", "-12,30", "1234") e devolve
/// centavos. Os dígitos são lidos da direita para a esquerda, igual ao campo
/// de valor do protótipo (cada dígito digitado empurra os centavos).
int parseCents(String? text) {
  if (text == null) return 0;
  final trimmed = text.trim();
  if (trimmed.isEmpty) return 0;
  final negative =
      trimmed.contains('-') ||
      trimmed.contains('−') ||
      (trimmed.contains('(') && trimmed.contains(')'));
  final digits = trimmed.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.isEmpty) return 0;
  final value = int.parse(digits);
  return negative ? -value : value;
}
