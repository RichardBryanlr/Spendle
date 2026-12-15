import 'package:intl/intl.dart';

import 'i18n.dart';

/// Um mês de referência (ano + mês), sem dia.
///
/// É a "chave" que o protótipo representava com nomes de arquivo como
/// `122025.json`. No banco é guardado como texto `YYYY-MM`.
class YearMonth implements Comparable<YearMonth> {
  const YearMonth(this.year, this.month)
    : assert(month >= 1 && month <= 12, 'mês inválido');

  factory YearMonth.fromDate(DateTime date) => YearMonth(date.year, date.month);

  factory YearMonth.now() => YearMonth.fromDate(DateTime.now());

  /// Lê `YYYY-MM`.
  factory YearMonth.parse(String value) {
    final parts = value.split('-');
    return YearMonth(int.parse(parts[0]), int.parse(parts[1]));
  }

  final int year;
  final int month;

  /// Índice absoluto em meses, útil para diferenças.
  int get index => year * 12 + (month - 1);

  YearMonth addMonths(int count) {
    final total = index + count;
    return YearMonth(total ~/ 12, total % 12 + 1);
  }

  YearMonth get next => addMonths(1);
  YearMonth get previous => addMonths(-1);

  /// Quantos meses de [other] até este (positivo se este for depois).
  int monthsSince(YearMonth other) => index - other.index;

  bool isBefore(YearMonth other) => index < other.index;
  bool isAfter(YearMonth other) => index > other.index;

  /// Último dia do mês (28–31).
  int get daysInMonth => DateTime(year, month + 1, 0).day;

  /// Data dentro do mês, limitando o dia ao último dia existente
  /// (ex.: dia 31 em fevereiro vira 28/29).
  DateTime dateAt(int day) => DateTime(year, month, day.clamp(1, daysInMonth));

  String toKey() =>
      '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}';

  /// "dezembro | 2025"
  String label([String? locale]) =>
      '${DateFormat.MMMM(locale ?? currentIntlLocale).format(DateTime(year, month))} | $year';

  /// "dez. | 2025" (celular estreito).
  String shortLabel([String? locale]) =>
      '${DateFormat.MMM(locale ?? currentIntlLocale).format(DateTime(year, month))} | $year';

  /// "dezembro de 2025"
  /// "dezembro de 2025", "December 2025", "diciembre de 2025".
  String longLabel([String? locale]) {
    final l = locale ?? currentIntlLocale;
    final pattern = l.startsWith('en') ? 'MMMM yyyy' : "MMMM 'de' yyyy";
    return DateFormat(pattern, l).format(DateTime(year, month));
  }

  @override
  int compareTo(YearMonth other) => index.compareTo(other.index);

  @override
  bool operator ==(Object other) =>
      other is YearMonth && other.year == year && other.month == month;

  @override
  int get hashCode => index.hashCode;

  @override
  String toString() => toKey();
}
