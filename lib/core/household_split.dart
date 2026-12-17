/// Divisão das despesas de uma casa entre os membros.
library;

import '../data/models/models.dart';

class HouseholdSplit {
  const HouseholdSplit({
    required this.mode,
    required this.totalCents,
    required this.incomeCents,
    required this.shares,
    this.leisurePerPersonCents,
  });

  /// Calcula quanto cada pessoa paga de [totalCents] no modo [mode].
  ///
  /// * none: sem divisão, cada um paga o que lançou ([authoredCents]);
  /// * equal: total ÷ pessoas;
  /// * proportional: cada um paga a fração da própria renda na renda total
  ///   (sem renda informada, cai para partes iguais);
  /// * pooled: todos juntam a renda, a casa é paga e a sobra é dividida
  ///   igualmente para o lazer; a "parte" de cada um é o quanto da própria
  ///   renda vai para o caixa comum (renda − lazer).
  factory HouseholdSplit.compute({
    required SplitMode mode,
    required int totalCents,
    required List<HouseholdMember> members,
    Map<String, int> authoredCents = const {},
  }) {
    final people = [...members]..sort((a, b) => a.userId.compareTo(b.userId));
    final income = people.fold<int>(0, (s, m) => s + m.incomeCents);
    if (people.isEmpty) {
      return HouseholdSplit(
        mode: mode,
        totalCents: totalCents,
        incomeCents: 0,
        shares: const {},
      );
    }

    Map<String, int> equalShares() {
      final base = totalCents ~/ people.length;
      var rest = totalCents - base * people.length;
      return {for (final m in people) m.userId: base + (rest-- > 0 ? 1 : 0)};
    }

    switch (mode) {
      case SplitMode.none:
        return HouseholdSplit(
          mode: mode,
          totalCents: totalCents,
          incomeCents: income,
          shares: {
            for (final m in people) m.userId: authoredCents[m.userId] ?? 0,
          },
        );
      case SplitMode.equal:
        return HouseholdSplit(
          mode: mode,
          totalCents: totalCents,
          incomeCents: income,
          shares: equalShares(),
        );
      case SplitMode.proportional:
        if (income <= 0) {
          return HouseholdSplit(
            mode: mode,
            totalCents: totalCents,
            incomeCents: income,
            shares: equalShares(),
          );
        }
        final shares = <String, int>{};
        var assigned = 0;
        for (var i = 0; i < people.length; i++) {
          final m = people[i];
          final share = i == people.length - 1
              ? totalCents - assigned
              : (totalCents * m.incomeCents / income).round();
          shares[m.userId] = share;
          assigned += share;
        }
        return HouseholdSplit(
          mode: mode,
          totalCents: totalCents,
          incomeCents: income,
          shares: shares,
        );
      case SplitMode.pooled:
        final leftover = income - totalCents;
        final leisure = leftover ~/ people.length;
        return HouseholdSplit(
          mode: mode,
          totalCents: totalCents,
          incomeCents: income,
          leisurePerPersonCents: leisure,
          shares: {for (final m in people) m.userId: m.incomeCents - leisure},
        );
    }
  }

  final SplitMode mode;
  final int totalCents;

  /// Soma das rendas informadas.
  final int incomeCents;

  /// Quanto cada usuário paga (por user_id).
  final Map<String, int> shares;

  /// Modo "renda junta": quanto sobra para cada pessoa.
  final int? leisurePerPersonCents;

  int shareOf(String userId) => shares[userId] ?? 0;
}
