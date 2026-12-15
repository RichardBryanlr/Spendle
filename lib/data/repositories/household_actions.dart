import 'dart:math';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/models.dart';
import 'invite_codes.dart';
import 'table_repository.dart';
import '../../core/i18n.dart';

/// Ações de casa que não são um simples "salvar linha": criar com código de
/// convite, entrar com o código, sair e, para quem criou, trocar o código e
/// tirar alguém.
abstract class HouseholdActions {
  /// Cria a casa já com o usuário atual como membro. Devolve o id.
  Future<String> create(String name, String displayName);

  /// Entra numa casa pelo código de convite. Devolve o id.
  Future<String> join(String code, String displayName);

  /// Sai da casa (as despesas da casa continuam para os outros membros).
  Future<void> leave(String householdId);

  /// Gera um código de convite novo; o antigo deixa de valer. Só quem criou a
  /// casa pode. Devolve o código novo.
  Future<String> rotateCode(String householdId);

  /// Tira alguém da casa. Só quem criou a casa pode, e não a si mesmo.
  Future<void> removeMember(String householdId, String userId);
}

/// Usa as funções `create_household` / `join_household` do banco, que
/// rodam com permissão especial para gerar e validar o código.
class SupabaseHouseholdActions implements HouseholdActions {
  SupabaseHouseholdActions(this._client);

  final SupabaseClient _client;

  @override
  Future<String> create(String name, String displayName) async =>
      await _client.rpc(
        'create_household',
        params: {'p_name': name, 'p_display_name': displayName},
      ) as String;

  @override
  Future<String> join(String code, String displayName) async {
    final String? id;
    try {
      id = await _client.rpc(
        'join_household',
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
  Future<String> rotateCode(String householdId) async {
    try {
      return await _client.rpc(
        'rotate_household_invite',
        params: {'p_household_id': householdId},
      ) as String;
    } on PostgrestException catch (e) {
      throw Exception(serverMessage(e.message));
    }
  }

  @override
  Future<void> removeMember(String householdId, String userId) async {
    try {
      await _client.rpc(
        'remove_household_member',
        params: {'p_household_id': householdId, 'p_user_id': userId},
      );
    } on PostgrestException catch (e) {
      throw Exception(serverMessage(e.message));
    }
  }

  @override
  Future<void> leave(String householdId) async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) return;
    await _client
        .from('household_members')
        .delete()
        .eq('household_id', householdId)
        .eq('user_id', uid);
  }
}

/// Versão em memória (testes e modo demonstração).
class MemoryHouseholdActions implements HouseholdActions {
  MemoryHouseholdActions({
    required this.households,
    required this.members,
    this.userId = 'local',
  });

  final TableRepository<Household> households;
  final TableRepository<HouseholdMember> members;

  /// Quem está usando o app. Os testes trocam para simular outra pessoa.
  String userId;
  final _random = Random();

  String _id() =>
      List.generate(16, (_) => _random.nextInt(16).toRadixString(16)).join();

  @override
  Future<String> create(String name, String displayName) async {
    final code = newInviteCode(_random);
    final h = Household(
      id: _id(),
      name: name.trim().isEmpty ? tr('Casa') : name.trim(),
      inviteCode: code,
      createdBy: userId,
    );
    await households.upsert(h);
    await members.upsert(
      HouseholdMember(
        id: _id(),
        householdId: h.id,
        userId: userId,
        displayName: displayName,
      ),
    );
    return h.id;
  }

  @override
  Future<String> join(String code, String displayName) async {
    final wanted = normalizeInviteCode(code);
    final h = (await households.watchAll().first)
        .where((h) => h.inviteCode == wanted)
        .firstOrNull;
    if (h == null) throw Exception(tr('Código de convite inválido'));
    final current = await members.watchAll().first;
    if (!current.any((m) => m.householdId == h.id && m.userId == userId)) {
      await members.upsert(
        HouseholdMember(
          id: _id(),
          householdId: h.id,
          userId: userId,
          displayName: displayName,
        ),
      );
    }
    return h.id;
  }

  Future<Household> _ownHouse(String householdId, String deniedMessage) async {
    final h = (await households.watchAll().first)
        .where((h) => h.id == householdId)
        .firstOrNull;
    if (h == null || h.createdBy != userId) throw Exception(deniedMessage);
    return h;
  }

  @override
  Future<String> rotateCode(String householdId) async {
    final h = await _ownHouse(
      householdId,
      tr('Só quem criou a casa pode trocar o código.'),
    );
    final code = newInviteCode(_random);
    final updated = Household(
      id: h.id,
      name: h.name,
      inviteCode: code,
      splitMode: h.splitMode,
      createdBy: h.createdBy,
    );
    await households.upsert(updated);
    return code;
  }

  @override
  Future<void> removeMember(String householdId, String userId) async {
    await _ownHouse(
      householdId,
      tr('Só quem criou a casa pode remover alguém.'),
    );
    if (userId == this.userId) {
      throw Exception(tr('Para sair da casa, use "Sair da casa".'));
    }
    final all = await members.watchAll().first;
    for (final m in all.where(
      (m) => m.householdId == householdId && m.userId == userId,
    )) {
      await members.delete(m.id);
    }
  }

  @override
  Future<void> leave(String householdId) async {
    final all = await members.watchAll().first;
    for (final m in all.where(
      (m) => m.householdId == householdId && m.userId == userId,
    )) {
      await members.delete(m.id);
    }
    final rest = all.where(
      (m) => m.householdId == householdId && m.userId != userId,
    );
    if (rest.isEmpty) {
      await households.delete(householdId);
      return;
    }
    // Como no banco: se quem criou sai, a casa passa para quem ficou.
    final h = (await households.watchAll().first)
        .where((h) => h.id == householdId)
        .firstOrNull;
    if (h != null && h.createdBy == userId) {
      await households.upsert(
        Household(
          id: h.id,
          name: h.name,
          inviteCode: h.inviteCode,
          splitMode: h.splitMode,
          createdBy: rest.first.userId,
        ),
      );
    }
  }
}
