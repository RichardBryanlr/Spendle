import 'dart:math';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/i18n.dart';
import '../../core/year_month.dart';
import '../models/models.dart';
import 'table_repository.dart';

/// Ações de meta que não são um simples "salvar linha": criar com código de
/// convite, entrar com o código e sair.
abstract class GoalActions {
  /// Cria a meta já com o usuário atual como participante. Devolve o id.
  Future<String> create({
    required String name,
    required int targetCents,
    YearMonth? targetMonth,
    required String displayName,
  });

  /// Entra numa meta pelo código de convite. Devolve o id.
  Future<String> join(String code, String displayName);

  /// Sai da meta. Os valores que a pessoa guardou continuam na meta para quem
  /// fica; se ninguém sobrar, a meta é apagada.
  Future<void> leave(String goalId);
}

/// Usa as funções `create_goal`, `join_goal` e `leave_goal` do banco
/// (migração 0008), que geram e validam o código no servidor.
class SupabaseGoalActions implements GoalActions {
  SupabaseGoalActions(this._client);

  final SupabaseClient _client;

  @override
  Future<String> create({
    required String name,
    required int targetCents,
    YearMonth? targetMonth,
    required String displayName,
  }) async => await _client.rpc(
    'create_goal',
    params: {
      'p_name': name,
      'p_target_cents': targetCents,
      'p_target_month': targetMonth?.toKey(),
      'p_display_name': displayName,
    },
  ) as String;

  @override
  Future<String> join(String code, String displayName) async {
    try {
      return await _client.rpc(
        'join_goal',
        params: {'p_code': code, 'p_display_name': displayName},
      ) as String;
    } on PostgrestException catch (e) {
      throw Exception(e.message);
    }
  }

  @override
  Future<void> leave(String goalId) =>
      _client.rpc('leave_goal', params: {'p_goal_id': goalId});
}

/// Versão em memória (testes e modo demonstração).
class MemoryGoalActions implements GoalActions {
  MemoryGoalActions({
    required this.goals,
    required this.members,
    this.userId = 'local',
  });

  final TableRepository<Goal> goals;
  final TableRepository<GoalMember> members;

  /// Quem está usando o app. Os testes trocam para simular outra pessoa.
  String userId;
  final _random = Random();

  String _id() =>
      List.generate(16, (_) => _random.nextInt(16).toRadixString(16)).join();

  @override
  Future<String> create({
    required String name,
    required int targetCents,
    YearMonth? targetMonth,
    required String displayName,
  }) async {
    const chars = 'ABCDEF0123456789';
    final existing = (await goals.watchAll().first)
        .map((g) => g.inviteCode)
        .toSet();
    String code;
    do {
      code = List.generate(
        6,
        (_) => chars[_random.nextInt(chars.length)],
      ).join();
    } while (existing.contains(code));
    final goal = Goal(
      id: _id(),
      name: name.trim().isEmpty ? tr('Meta') : name.trim(),
      targetCents: max(0, targetCents),
      targetMonth: targetMonth,
      inviteCode: code,
      createdBy: userId,
      createdAt: DateTime.now(),
    );
    await goals.upsert(goal);
    await members.upsert(
      GoalMember(
        id: _id(),
        goalId: goal.id,
        userId: userId,
        displayName: displayName,
      ),
    );
    return goal.id;
  }

  @override
  Future<String> join(String code, String displayName) async {
    final wanted = code.trim().toUpperCase();
    final all = await goals.watchAll().first;
    final goal = all.where((g) => g.inviteCode == wanted).firstOrNull;
    if (goal == null) throw Exception(tr('Código de convite inválido'));
    final current = await members.watchAll().first;
    if (!current.any((m) => m.goalId == goal.id && m.userId == userId)) {
      await members.upsert(
        GoalMember(
          id: _id(),
          goalId: goal.id,
          userId: userId,
          displayName: displayName,
        ),
      );
    }
    return goal.id;
  }

  @override
  Future<void> leave(String goalId) async {
    final all = await members.watchAll().first;
    for (final m in all.where(
      (m) => m.goalId == goalId && m.userId == userId,
    )) {
      await members.delete(m.id);
    }
    final rest = all.where((m) => m.goalId == goalId && m.userId != userId);
    if (rest.isEmpty) {
      await goals.delete(goalId);
      return;
    }
    final goal = (await goals.watchAll().first)
        .where((g) => g.id == goalId)
        .firstOrNull;
    if (goal != null && goal.createdBy == userId) {
      await goals.upsert(
        Goal(
          id: goal.id,
          name: goal.name,
          targetCents: goal.targetCents,
          targetMonth: goal.targetMonth,
          inviteCode: goal.inviteCode,
          createdBy: rest.first.userId,
          createdAt: goal.createdAt,
        ),
      );
    }
  }
}
