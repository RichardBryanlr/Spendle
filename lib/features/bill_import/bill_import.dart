/// Do arquivo da fatura para o Spendle: em qual fatura (mês) as linhas
/// caem, o que cada linha vira, e quais já parecem estar lançadas.
///
/// Tudo aqui é conta pura (sem tela e sem banco de dados), coberta por
/// testes em test/bill_import_test.dart.
library;

import '../../core/billing.dart';
import '../../core/year_month.dart';
import '../../data/models/models.dart';
import '../notifications/purchase_parser.dart' show plainText;
import 'bill_parser.dart';

/// Fatura em que o arquivo cai.
///
/// Quando o arquivo diz o fechamento (como o Excel do Itaú), é o mês do
/// último dia antes dele. Só com o vencimento, o mês de uma semana antes
/// do vencimento (é a distância comum entre os dois). Sem nenhum dos dois,
/// o mês mais comum entre as datas das compras, pelo dia de fechamento do
/// cartão; num empate, o mais recente.
///
/// Uma fatura aberta do Nubank vai do dia seguinte ao fechamento até hoje,
/// então quase todas as datas caem no mesmo mês mesmo que o dia de
/// fechamento cadastrado no Spendle esteja um dia diferente do banco.
///
/// Parcelas só contam quando não há compras à vista: alguns bancos (como o
/// Itaú) mostram a data da compra original, e aí a parcela 10/10 cai nove
/// meses depois dela.
YearMonth? guessBillMonth(
  List<BillLine> lines,
  int closingDay, {
  DateTime? closingDate,
  DateTime? dueDate,
}) {
  if (closingDate != null) {
    return YearMonth.fromDate(closingDate.subtract(const Duration(days: 1)));
  }
  if (dueDate != null) {
    return YearMonth.fromDate(dueDate.subtract(const Duration(days: 8)));
  }
  final charges = lines.where((l) => !l.credit).toList();
  final single = charges.where((l) => !l.isInstallment).toList();
  final counts = <YearMonth, int>{};
  for (final l in single.isNotEmpty ? single : charges) {
    var m = billMonthFor(l.date, closingDay);
    if (single.isEmpty && l.isInstallment) m = m.addMonths(l.installment! - 1);
    counts[m] = (counts[m] ?? 0) + 1;
  }
  if (counts.isEmpty) return null;
  YearMonth? best;
  var most = 0;
  for (final e in counts.entries) {
    if (e.value > most || (e.value == most && e.key.isAfter(best!))) {
      best = e.key;
      most = e.value;
    }
  }
  return best;
}

/// O que uma linha vira.
enum ImportKind { oneOff, installments }

/// Uma linha da fatura na tela de revisão.
class ImportItem {
  const ImportItem({
    required this.id,
    required this.line,
    required this.name,
    required this.kind,
    this.installment,
    this.installments,
    this.selected = true,
    this.duplicateOf,
  });

  final String id;
  final BillLine line;
  final String name;
  final ImportKind kind;

  /// Parcela que aparece nesta fatura (1 = primeira).
  final int? installment;
  final int? installments;
  final bool selected;

  /// Nome do que já está no Spendle e parece ser esta mesma compra.
  final String? duplicateOf;

  int get cents => line.cents;
  bool get isDuplicate => duplicateOf != null;

  ImportItem copyWith({
    String? name,
    ImportKind? kind,
    int? installment,
    int? installments,
    bool? selected,
  }) => ImportItem(
    id: id,
    line: line,
    name: name ?? this.name,
    kind: kind ?? this.kind,
    installment: installment ?? this.installment,
    installments: installments ?? this.installments,
    selected: selected ?? this.selected,
    duplicateOf: duplicateOf,
  );
}

/// Monta os itens da revisão. Linhas que parecem já estar no Spendle vêm
/// desmarcadas, com o nome do que parece ser a mesma compra.
List<ImportItem> buildImportItems({
  required List<BillLine> lines,
  required YearMonth billMonth,
  required String? cardId,
  required List<Expense> expenses,
  required List<OneOffExpense> oneOffs,
  required String Function() newId,
}) {
  final charges = [
    for (final l in lines)
      if (!l.credit) l,
  ];
  final duplicates = findDuplicates(
    lines: charges,
    billMonth: billMonth,
    cardId: cardId,
    expenses: expenses,
    oneOffs: oneOffs,
  );
  return [
    for (var i = 0; i < charges.length; i++)
      ImportItem(
        id: newId(),
        line: charges[i],
        name: charges[i].name,
        kind: charges[i].isInstallment
            ? ImportKind.installments
            : ImportKind.oneOff,
        installment: charges[i].isInstallment ? charges[i].installment : null,
        installments: charges[i].isInstallment ? charges[i].installments : null,
        selected: duplicates[i] == null,
        duplicateOf: duplicates[i],
      ),
  ];
}

/// Valores que podem ser a mesma compra: até 1% ou 2 centavos de diferença
/// (o Spendle divide parcelas arredondando; o banco às vezes põe os
/// centavos que sobram na primeira).
bool amountsClose(int a, int b) {
  final diff = (a - b).abs();
  final tolerance = (a.abs() / 100).round();
  return diff <= (tolerance < 2 ? 2 : tolerance);
}

/// Nomes parecidos: "Paesedoceslas" e "Paes e Doces Las", "MLP *KABUM" e
/// "Kabum". Compara só letras e números.
bool namesSimilar(String a, String b) {
  String squash(String s) => plainText(s).replaceAll(RegExp('[^a-z0-9]'), '');
  final sa = squash(a);
  final sb = squash(b);
  if (sa.isEmpty || sb.isEmpty) return false;
  if (sa.contains(sb) || sb.contains(sa)) return true;
  Set<String> words(String s) => {
    for (final w in plainText(s).split(RegExp('[^a-z0-9]+')))
      if (w.length >= 4) w,
  };
  return words(a).intersection(words(b)).isNotEmpty;
}

/// Para cada linha, o nome do registro do Spendle que parece ser a mesma
/// compra (ou null). Cada registro casa com uma linha só, então duas
/// compras iguais na fatura com uma só lançada deixam a outra marcada.
///
/// Conta como a mesma compra:
/// - gasto avulso do mesmo cartão, no mês da fatura ou no anterior (as
///   compras pelas notificações entram no mês da compra), com valor perto;
/// - despesa mensal ou parcelada do mesmo cartão que aparece nesta fatura,
///   com a parcela (ou o valor) perto do da linha.
///
/// Registros sem cartão só contam se o nome também for parecido.
List<String?> findDuplicates({
  required List<BillLine> lines,
  required YearMonth billMonth,
  required String? cardId,
  required List<Expense> expenses,
  required List<OneOffExpense> oneOffs,
}) {
  // (linha, registro, força): quanto maior, melhor o par.
  final pairs = <(int, String, int, String)>[];
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    for (final o in oneOffs) {
      if (o.month != billMonth && o.month != billMonth.previous) continue;
      if (!amountsClose(line.cents, o.amountCents)) continue;
      final similar = namesSimilar(line.name, o.name);
      final sameCard = cardId != null && o.cardId == cardId;
      if (!sameCard && !(o.cardId == null && similar)) continue;
      var score = 1;
      if (similar) score += 4;
      if (o.amountCents == line.cents) score += 2;
      if (line.isInstallment) score -= 1;
      pairs.add((i, 'o:${o.id}', score, o.name));
    }
    for (final e in expenses) {
      if (!e.appearsIn(billMonth)) continue;
      if (!amountsClose(line.cents, e.amountCents)) continue;
      final similar = namesSimilar(line.name, e.name);
      final sameCard = cardId != null && e.cardId == cardId;
      if (!sameCard && !(e.cardId == null && similar)) continue;
      var score = 1;
      if (similar) score += 4;
      if (e.amountCents == line.cents) score += 2;
      if (line.isInstallment &&
          e.installmentLabel(billMonth) ==
              '${line.installment}/${line.installments}') {
        score += 3;
      }
      pairs.add((i, 'e:${e.id}', score, e.name));
    }
  }
  pairs.sort((a, b) => b.$3.compareTo(a.$3));
  final result = List<String?>.filled(lines.length, null);
  final used = <String>{};
  for (final (i, key, _, name) in pairs) {
    if (result[i] != null || used.contains(key)) continue;
    result[i] = name;
    used.add(key);
  }
  return result;
}

/// O registro que o item vira no Spendle.
///
/// - Avulso: gasto avulso no mês da fatura.
/// - Parcela X de Y: despesa parcelada que começou X-1 faturas antes desta,
///   então esta fatura mostra "X/Y" como no banco e as parcelas que faltam
///   caem nos meses certos. As faturas anteriores (já fechadas) ficam
///   marcadas como pagas.
Entity recordForItem(
  ImportItem item, {
  required String id,
  required YearMonth billMonth,
  required String? cardId,
  required String? companyId,
}) {
  final n = item.installments ?? 0;
  if (item.kind == ImportKind.installments && n > 1) {
    final x = (item.installment ?? 1).clamp(1, n);
    final start = billMonth.addMonths(-(x - 1));
    return Expense(
      id: id,
      name: item.name,
      amountCents: item.cents,
      startMonth: start,
      installments: n,
      purchaseDate: x == 1 ? item.line.date : null,
      paidMonths: {for (var k = 0; k < x - 1; k++) start.addMonths(k).toKey()},
      cardId: cardId,
      companyId: companyId,
    );
  }
  return OneOffExpense(
    id: id,
    month: billMonth,
    name: item.name,
    amountCents: item.cents,
    cardId: cardId,
    companyId: companyId,
  );
}
