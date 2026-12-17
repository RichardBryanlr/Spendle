import 'dart:math';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/year_month.dart';
import '../models/models.dart';
import 'invite_codes.dart';
import 'table_repository.dart';
import '../../core/i18n.dart';

/// O que acontece com uma conta da casa quando alguém sai.
enum LeaveChoice {
  /// Só comigo: a conta sai da casa e vira pessoal de quem sai. Só vale para
  /// contas que a pessoa lançou; numa conta de outra pessoa vale como
  /// [both].
  mine('mine'),

  /// Nós dois: quem sai leva uma cópia pessoal; a casa continua com a
  /// original.
  both('both'),

  /// Fica na casa: quem sai não leva nada.
  house('house');

  const LeaveChoice(this.wire);

  /// Como o banco recebe (função leave_household).
  final String wire;
}

/// Conta da casa que quem sai ainda vai pagar: parcela ou conta que não
/// terminou, e avulsos deste mês em diante. As outras (histórico) ficam com
/// a casa e não aparecem na escolha.
bool householdExpenseStillRunning(Expense e, YearMonth now) {
  final last = e.lastMonth;
  return last == null || !last.isBefore(now);
}

/// O padrão de cada conta ao sair, igual ao do banco quando ninguém escolhe,
/// com uma diferença: a conta lançada no próprio cartão de quem sai vai só
/// com ela ("Só comigo"), porque a dívida é dela.
///
/// * Conta de outra pessoa: fica na casa.
/// * Conta própria no próprio cartão: só comigo.
/// * Parcela ou conta com fim, e avulso: nós dois (ninguém perde nada).
/// * Conta fixa sem fim (aluguel, internet): fica na casa.
LeaveChoice defaultLeaveChoice({
  required bool mine,
  required bool onMyCard,
  required bool hasEnd,
}) {
  if (!mine) return LeaveChoice.house;
  if (onMyCard) return LeaveChoice.mine;
  return hasEnd ? LeaveChoice.both : LeaveChoice.house;
}

/// Ações de casa que não são um simples "salvar linha": criar com código de
/// convite, entrar com o código, sair e, para quem criou, trocar o código e
/// tirar alguém.
abstract class HouseholdActions {
  /// Cria a casa já com o usuário atual como membro. Devolve o id.
  Future<String> create(String name, String displayName);

  /// Entra numa casa pelo código de convite. Devolve o id.
  Future<String> join(String code, String displayName);

  /// Sai da casa. [choices] diz, pelo id da despesa ou do avulso, o que
  /// acontece com cada conta (ver [LeaveChoice]); as que ficarem de fora
  /// seguem o padrão do banco: quem sai leva uma cópia das parcelas e contas
  /// com fim que lançou e que ainda estão rolando, e o resto fica na casa.
  Future<void> leave(
    String householdId, {
    Map<String, LeaveChoice> choices = const {},
  });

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
  Future<void> leave(
    String householdId, {
    Map<String, LeaveChoice> choices = const {},
  }) async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) return;
    try {
      await _client.rpc(
        'leave_household',
        params: {
          'p_household_id': householdId,
          'p_choices': {for (final e in choices.entries) e.key: e.value.wire},
        },
      );
      return;
    } on PostgrestException catch (e) {
      // Banco sem a migração 0019: faz as escolhas daqui e sai como antes.
      if (!_missingFunction(e)) throw Exception(serverMessage(e.message));
    }
    await _applyChoicesHere(householdId, uid, choices);
    await _client
        .from('household_members')
        .delete()
        .eq('household_id', householdId)
        .eq('user_id', uid);
  }

  static bool _missingFunction(PostgrestException e) =>
      e.code == 'PGRST202' || e.code == '42883';

  /// Sem a função do banco: tira da casa as contas "só comigo" e copia as
  /// "nós dois", com as permissões de sempre (cada um mexe no que lançou).
  Future<void> _applyChoicesHere(
    String householdId,
    String uid,
    Map<String, LeaveChoice> choices,
  ) async {
    if (choices.isEmpty) return;
    final myCards = {
      for (final c
          in await _client.from('cards').select('id').eq('user_id', uid))
        c['id'] as String,
    };
    for (final table in const ['expenses', 'one_off_expenses']) {
      final rows = await _client
          .from(table)
          .select()
          .eq('household_id', householdId)
          .inFilter('id', choices.keys.toList());
      for (final row in rows) {
        final choice = choices[row['id']]!;
        final mine = row['user_id'] == uid;
        if (choice == LeaveChoice.house) continue;
        if (choice == LeaveChoice.mine && mine) {
          await _client
              .from(table)
              .update({'household_id': null})
              .eq('id', row['id'] as String);
          continue;
        }
        final copy = {...row}
          ..remove('user_id')
          ..remove('updated_at')
          ..remove('company_id')
          ..['id'] = _uuid()
          ..['household_id'] = null;
        if (!myCards.contains(copy['card_id'])) copy['card_id'] = null;
        await _client.from(table).insert(copy);
      }
    }
  }

  static final _random = Random.secure();

  static String _uuid() {
    final b = List<int>.generate(16, (_) => _random.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-'
        '${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
  }
}

/// Versão em memória (testes e modo demonstração).
class MemoryHouseholdActions implements HouseholdActions {
  MemoryHouseholdActions({
    required this.households,
    required this.members,
    this.expenses,
    this.oneOffs,
    this.userId = 'local',
  });

  final TableRepository<Household> households;
  final TableRepository<HouseholdMember> members;

  /// As contas, para quem sai levar as suas (como faz o banco).
  final TableRepository<Expense>? expenses;
  final TableRepository<OneOffExpense>? oneOffs;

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
      // Como no banco (0023): casa nova começa sem divisão.
      splitMode: SplitMode.none,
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
  Future<void> leave(
    String householdId, {
    Map<String, LeaveChoice> choices = const {},
  }) async {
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
      // Como no banco: a casa some e cada conta volta para quem a lançou.
      await _releaseRows(householdId);
      await households.delete(householdId);
      return;
    }
    await _keepRows(householdId, rest.first.userId, choices);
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

  /// Em memória, conta sem autor é de quem usa o app.
  bool _mine(String? createdBy) => createdBy == null || createdBy == userId;

  Map<String, dynamic> _copy(
    Map<String, dynamic> row, {
    required String? author,
    bool keepCard = true,
  }) => {
    ...row,
    'id': _id(),
    'household_id': null,
    'user_id': author,
    if (!keepCard) 'card_id': null,
  };

  Map<String, dynamic> _inHouse(Map<String, dynamic> row, String author) => {
    ...row,
    'user_id': author,
  };

  Future<void> _keepRows(
    String householdId,
    String heir,
    Map<String, LeaveChoice> choices,
  ) async {
    final now = YearMonth.now();
    final exp = expenses;
    if (exp != null) {
      for (final e in (await exp.watchAll().first).where(
        (e) => e.householdId == householdId,
      )) {
        final mine = _mine(e.createdBy);
        final choice =
            choices[e.id] ??
            (mine && householdExpenseStillRunning(e, now) && e.lastMonth != null
                ? LeaveChoice.both
                : LeaveChoice.house);
        if (mine && choice == LeaveChoice.mine) {
          await exp.upsert(
            Expense.fromMap({
              ...e.toMap(),
              'household_id': null,
              'user_id': userId,
            }),
          );
          continue;
        }
        if (choice != LeaveChoice.house) {
          await exp.upsert(
            Expense.fromMap(_copy(e.toMap(), author: userId, keepCard: mine)),
          );
        }
        if (mine) await exp.upsert(Expense.fromMap(_inHouse(e.toMap(), heir)));
      }
    }
    final one = oneOffs;
    if (one != null) {
      for (final o in (await one.watchAll().first).where(
        (o) => o.householdId == householdId,
      )) {
        final mine = _mine(o.createdBy);
        final choice =
            choices[o.id] ??
            (mine && !o.month.isBefore(now)
                ? LeaveChoice.both
                : LeaveChoice.house);
        if (mine && choice == LeaveChoice.mine) {
          await one.upsert(
            OneOffExpense.fromMap({
              ...o.toMap(),
              'household_id': null,
              'user_id': userId,
            }),
          );
          continue;
        }
        if (choice != LeaveChoice.house) {
          await one.upsert(
            OneOffExpense.fromMap(
              _copy(o.toMap(), author: userId, keepCard: mine),
            ),
          );
        }
        if (mine) {
          await one.upsert(OneOffExpense.fromMap(_inHouse(o.toMap(), heir)));
        }
      }
    }
  }

  /// A casa vai sumir: cada conta fica pessoal de quem a lançou.
  Future<void> _releaseRows(String householdId) async {
    final exp = expenses;
    if (exp != null) {
      for (final e in (await exp.watchAll().first).where(
        (e) => e.householdId == householdId,
      )) {
        await exp.upsert(
          Expense.fromMap({
            ...e.toMap(),
            'household_id': null,
            'user_id': e.createdBy,
          }),
        );
      }
    }
    final one = oneOffs;
    if (one != null) {
      for (final o in (await one.watchAll().first).where(
        (o) => o.householdId == householdId,
      )) {
        await one.upsert(
          OneOffExpense.fromMap({
            ...o.toMap(),
            'household_id': null,
            'user_id': o.createdBy,
          }),
        );
      }
    }
  }
}
