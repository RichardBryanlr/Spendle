import 'dart:math';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/models.dart';
import 'table_repository.dart';
import '../../core/i18n.dart';

/// Ações de casa que não são um simples "salvar linha": criar com código de
/// convite, entrar com o código e sair.
abstract class HouseholdActions {
  /// Cria a casa já com o usuário atual como membro. Devolve o id.
  Future<String> create(String name, String displayName);

  /// Entra numa casa pelo código de convite. Devolve o id.
  Future<String> join(String code, String displayName);

  /// Sai da casa (as despesas da casa continuam para os outros membros).
  Future<void> leave(String householdId);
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
    try {
      return await _client.rpc(
        'join_household',
        params: {'p_code': code, 'p_display_name': displayName},
      ) as String;
    } on PostgrestException catch (e) {
      throw Exception(e.message);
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
  final String userId;
  final _random = Random();
  final Map<String, Household> _byCode = {};

  String _id() =>
      List.generate(16, (_) => _random.nextInt(16).toRadixString(16)).join();

  @override
  Future<String> create(String name, String displayName) async {
    const chars = 'ABCDEF0123456789';
    final code = List.generate(
      6,
      (_) => chars[_random.nextInt(chars.length)],
    ).join();
    final h = Household(
      id: _id(),
      name: name.trim().isEmpty ? tr('Casa') : name.trim(),
      inviteCode: code,
    );
    _byCode[code] = h;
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
    final h = _byCode[code.trim().toUpperCase()];
    if (h == null) throw Exception(tr('Código de convite inválido'));
    return h.id;
  }

  @override
  Future<void> leave(String householdId) async {
    final all = await members.watchAll().first;
    for (final m in all.where(
      (m) => m.householdId == householdId && m.userId == userId,
    )) {
      await members.delete(m.id);
    }
    if (!all.any((m) => m.householdId == householdId && m.userId != userId)) {
      await households.delete(householdId);
    }
  }
}
