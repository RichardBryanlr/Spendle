import 'dart:math';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/i18n.dart';
import '../../core/year_month.dart';
import '../models/models.dart';
import 'invite_codes.dart';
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

  /// Gera um código de convite novo; o antigo deixa de valer. Só quem criou a
  /// meta pode. Devolve o código novo.
  Future<String> rotateCode(String goalId);

  /// Tira alguém da meta. Só quem criou a meta pode, e não a si mesmo.
  Future<void> removeMember(String goalId, String userId);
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
    final String? id;
    try {
      id = await _client.rpc(
        'join_goal',
        params: {'p_code': code, 'p_display_name': displayName},
      ) as String?;
    } on PostgrestException catch (e) {
      throw Exception(serverMessage(e.message));
    }
    // O banco devolve vazio para código errado (e conta a tentativa).
    if (id == null) throw Exception(tr('Código de convite inválido'));
    return id;
  }

  @override
  Future<void> leave(String goalId) =>
      _client.rpc('leave_goal', params: {'p_goal_id': goalId});

  @override
  Future<String> rotateCode(String goalId) async {
    try {
      return await _client.rpc(
        'rotate_goal_invite',
        params: {'p_goal_id': goalId},
      ) as String;
    } on PostgrestException catch (e) {
      throw Exception(serverMessage(e.message));
    }
  }

  @override
  Future<void> removeMember(String goalId, String userId) async {
    try {
      await _client.rpc(
        'remove_goal_member',
        params: {'p_goal_id': goalId, 'p_user_id': userId},
      );
    } on PostgrestException catch (e) {
      throw Exception(serverMessage(e.message));
    }
  }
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
    final code = await _freeCode();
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

  Future<String> _freeCode() async {
    final existing = (await goals.watchAll().first)
        .map((g) => g.inviteCode)
        .toSet();
    String code;
    do {
      code = newInviteCode(_random);
    } while (existing.contains(code));
    return code;
  }

  @override
  Future<String> join(String code, String displayName) async {
    final wanted = normalizeInviteCode(code);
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

  Future<Goal> _ownGoal(String goalId, String deniedMessage) async {
    final g = (await goals.watchAll().first)
        .where((g) => g.id == goalId)
        .firstOrNull;
    if (g == null || g.createdBy != userId) throw Exception(deniedMessage);
    return g;
  }

  @override
  Future<String> rotateCode(String goalId) async {
    final g = await _ownGoal(
      goalId,
      tr('Só quem criou a meta pode trocar o código.'),
    );
    final code = await _freeCode();
    await goals.upsert(
      Goal(
        id: g.id,
        name: g.name,
        targetCents: g.targetCents,
        targetMonth: g.targetMonth,
        inviteCode: code,
        createdBy: g.createdBy,
        createdAt: g.createdAt,
      ),
    );
    return code;
  }

  @override
  Future<void> removeMember(String goalId, String userId) async {
    await _ownGoal(goalId, tr('Só quem criou a meta pode remover alguém.'));
    if (userId == this.userId) {
      throw Exception(tr('Para sair da meta, use "Sair da meta".'));
    }
    final all = await members.watchAll().first;
    for (final m in all.where(
      (m) => m.goalId == goalId && m.userId == userId,
    )) {
      await members.delete(m.id);
    }
  }
}
