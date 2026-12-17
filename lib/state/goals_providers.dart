/// Estado das metas (Riverpod). Fica num arquivo próprio para não misturar
/// com o resto do estado do app.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/goals.dart';
import '../core/year_month.dart';
import '../data/friendly_error.dart';
import '../data/models/models.dart';
import 'providers.dart';

class _GoalsFlag extends Notifier<bool> {
  @override
  bool build() => false;

  void set(bool value) => state = value;
}

/// true quando as tabelas de metas não existem no servidor (migração 0008
/// ainda não aplicada). As telas mostram um aviso em vez de travar.
final goalsUnavailableProvider = NotifierProvider<_GoalsFlag, bool>(
  _GoalsFlag.new,
);

/// Só o erro de "tabela não existe" vira o aviso de metas não ativadas.
/// Qualquer outro erro (a internet caiu, a conexão em tempo real fechou, o
/// login estava sendo renovado) segue como erro normal: a tela continua com
/// as metas que já tinha, ou mostra o erro com "Tentar de novo". Quando os
/// dados voltam a chegar, o aviso some sozinho.
StreamTransformer<List<T>, List<T>> _emptyOnError<T>(Ref ref) =>
    StreamTransformer<List<T>, List<T>>.fromHandlers(
      handleData: (list, sink) {
        if (ref.read(goalsUnavailableProvider)) {
          ref.read(goalsUnavailableProvider.notifier).set(false);
        }
        sink.add(list);
      },
      handleError: (error, stack, sink) {
        if (isMissingTableError(error)) {
          if (!ref.read(goalsUnavailableProvider)) {
            ref.read(goalsUnavailableProvider.notifier).set(true);
          }
          sink.add(const []);
        } else {
          sink.addError(error, stack);
        }
      },
    );

/// Metas que o usuário participa, da mais antiga para a mais nova.
final goalsProvider = StreamProvider<List<Goal>>((ref) {
  return ref
      .watch(repositoryProvider)
      .goals
      .watchAll()
      .map(
        (list) => [...list]
          ..sort((a, b) {
            final ac = a.createdAt, bc = b.createdAt;
            if (ac != null && bc != null) {
              final c = ac.compareTo(bc);
              if (c != 0) return c;
            }
            return a.name.compareTo(b.name);
          }),
      )
      .transform(_emptyOnError<Goal>(ref));
});

final goalMembersProvider = StreamProvider<List<GoalMember>>((ref) {
  return ref
      .watch(repositoryProvider)
      .goalMembers
      .watchAll()
      .transform(_emptyOnError<GoalMember>(ref));
});

/// Valores guardados, do mais recente para o mais antigo.
final goalContributionsProvider = StreamProvider<List<GoalContribution>>((ref) {
  return ref
      .watch(repositoryProvider)
      .goalContributions
      .watchAll()
      .map(
        (list) => [...list]
          ..sort((a, b) {
            final d = b.date.compareTo(a.date);
            return d != 0 ? d : b.id.compareTo(a.id);
          }),
      )
      .transform(_emptyOnError<GoalContribution>(ref));
});

/// Recarrega as metas. Depois de criar ou entrar numa meta o Realtime nem
/// sempre manda as linhas novas (ele só acompanha o que já estava na lista).
void refreshGoals(WidgetRef ref) {
  ref.invalidate(goalsProvider);
  ref.invalidate(goalMembersProvider);
  ref.invalidate(goalContributionsProvider);
}

/// Tudo o que a tela precisa saber de uma meta.
class GoalView {
  const GoalView({
    required this.goal,
    required this.members,
    required this.contributions,
    required this.progress,
    this.nicknames = const {},
  });

  final Goal goal;
  final List<GoalMember> members;

  /// Do mais recente para o mais antigo.
  final List<GoalContribution> contributions;
  final GoalProgress progress;

  /// Apelidos que a pessoa deu aos outros participantes (só ela vê).
  final Map<String, String> nicknames;

  bool get isJoint => members.length > 1;

  /// Nome que a pessoa usa na meta, sem o apelido.
  String ownNameOf(String userId) =>
      members.where((m) => m.userId == userId).firstOrNull?.displayName ?? '';

  /// Como a pessoa aparece: o apelido que você deu, senão o nome que ela usa
  /// na meta. Vazio se ela saiu da meta e não tem apelido.
  String nameOf(String userId) {
    final own = ownNameOf(userId);
    final nick = nicknames[userId]?.trim() ?? '';
    if (nick.isNotEmpty && hasMember(userId)) return nick;
    return own;
  }

  bool hasMember(String userId) => members.any((m) => m.userId == userId);
}

GoalView buildGoalView(
  Goal goal,
  List<GoalMember> allMembers,
  List<GoalContribution> allContributions, {
  YearMonth? today,
  Map<String, String> nicknames = const {},
}) {
  String shown(GoalMember m) =>
      shownPersonName(nicknames, m.userId, m.displayName);
  final members = allMembers.where((m) => m.goalId == goal.id).toList()
    ..sort((a, b) => shown(a).compareTo(shown(b)));
  final contributions = allContributions
      .where((c) => c.goalId == goal.id)
      .toList();
  return GoalView(
    goal: goal,
    members: members,
    contributions: contributions,
    nicknames: nicknames,
    progress: GoalProgress.compute(
      targetCents: goal.targetCents,
      movements: contributions.map(
        (c) => (userId: c.userId, amountCents: c.amountCents),
      ),
      members: members.map((m) => m.userId).toList(),
      targetMonth: goal.targetMonth,
      today: today ?? YearMonth.now(),
    ),
  );
}

/// Todas as metas com participantes e valores já juntados.
final goalViewsProvider = Provider<AsyncValue<List<GoalView>>>((ref) {
  final goals = ref.watch(goalsProvider);
  final members = ref.watch(goalMembersProvider);
  final contributions = ref.watch(goalContributionsProvider);
  final nicknames = ref.watch(nicknamesProvider);
  for (final v in [goals, members, contributions]) {
    if (v.hasError) return AsyncValue.error(v.error!, v.stackTrace!);
  }
  if (!goals.hasValue || !members.hasValue || !contributions.hasValue) {
    return const AsyncValue.loading();
  }
  return AsyncValue.data([
    for (final g in goals.value!)
      buildGoalView(
        g,
        members.value!,
        contributions.value!,
        nicknames: nicknames,
      ),
  ]);
});
