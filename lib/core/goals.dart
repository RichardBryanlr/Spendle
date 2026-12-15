/// Contas das metas de economia: quanto já foi guardado, quanto falta,
/// quanto cada participante colocou e quanto guardar por mês até o prazo.
///
/// Fica separado das telas para ser testado sem interface.
library;

import 'year_month.dart';

/// Um depósito (positivo) ou retirada (negativa) de alguém numa meta.
typedef GoalMovement = ({String userId, int amountCents});

/// Quanto uma pessoa guardou numa meta.
class GoalShare {
  const GoalShare({
    required this.userId,
    required this.savedCents,
    required this.fraction,
  });

  final String userId;
  final int savedCents;

  /// Parte desta pessoa no total guardado (0 a 1). Zero quando o total não
  /// é positivo.
  final double fraction;
}

class GoalProgress {
  const GoalProgress._({
    required this.targetCents,
    required this.savedCents,
    required this.shares,
    required this.targetMonth,
    required this.monthsLeft,
    required this.monthlyNeededCents,
  });

  /// Calcula o progresso de uma meta.
  ///
  /// [members] são os participantes de agora, na ordem em que aparecem; quem
  /// já saiu mas deixou depósitos entra no fim da lista. [today] é o mês de
  /// referência para o "guardar por mês" (o mês atual no app).
  factory GoalProgress.compute({
    required int targetCents,
    required Iterable<GoalMovement> movements,
    List<String> members = const [],
    YearMonth? targetMonth,
    required YearMonth today,
  }) {
    final byPerson = <String, int>{for (final m in members) m: 0};
    var saved = 0;
    for (final m in movements) {
      saved += m.amountCents;
      byPerson[m.userId] = (byPerson[m.userId] ?? 0) + m.amountCents;
    }
    final shares = [
      for (final MapEntry(:key, :value) in byPerson.entries)
        GoalShare(
          userId: key,
          savedCents: value,
          fraction: saved > 0 ? (value / saved).clamp(0.0, 1.0) : 0.0,
        ),
    ];

    final remaining = targetCents - saved;
    int? monthsLeft;
    int? monthly;
    if (targetMonth != null) {
      monthsLeft = targetMonth.monthsSince(today);
      if (remaining > 0 && monthsLeft >= 0) {
        // Conta o mês atual e o mês do prazo: de dezembro a dezembro do ano
        // seguinte são 13 depósitos. No próprio mês do prazo, um só.
        final deposits = monthsLeft + 1;
        monthly = (remaining + deposits - 1) ~/ deposits;
      }
    }

    return GoalProgress._(
      targetCents: targetCents,
      savedCents: saved,
      shares: shares,
      targetMonth: targetMonth,
      monthsLeft: monthsLeft,
      monthlyNeededCents: monthly,
    );
  }

  final int targetCents;

  /// Soma dos depósitos menos as retiradas.
  final int savedCents;

  /// Quanto cada pessoa guardou.
  final List<GoalShare> shares;

  final YearMonth? targetMonth;

  /// Meses do mês atual até o prazo (0 = o prazo é este mês; negativo = o
  /// prazo já passou). Null sem prazo.
  final int? monthsLeft;

  /// Quanto guardar por mês, a partir deste mês, para chegar no prazo.
  /// Null sem prazo, com o prazo vencido ou com a meta alcançada.
  final int? monthlyNeededCents;

  /// Quanto falta (nunca negativo).
  int get remainingCents =>
      targetCents > savedCents ? targetCents - savedCents : 0;

  bool get reached => targetCents > 0 && savedCents >= targetCents;

  /// O prazo passou e a meta não foi alcançada.
  bool get overdue => !reached && (monthsLeft ?? 0) < 0;

  /// Parte já guardada (0 a 1), para a barra de progresso.
  double get fraction {
    if (targetCents <= 0) return savedCents > 0 ? 1 : 0;
    return (savedCents / targetCents).clamp(0.0, 1.0);
  }

  /// Porcentagem inteira, arredondada para baixo (99,6% aparece como 99%,
  /// para não dizer 100% antes da hora).
  int get percent => (fraction * 100).floor();

  int savedBy(String userId) =>
      shares.where((s) => s.userId == userId).firstOrNull?.savedCents ?? 0;
}
