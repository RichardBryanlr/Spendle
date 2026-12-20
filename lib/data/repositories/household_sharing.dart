import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/i18n.dart';
import '../models/models.dart';
import 'invite_codes.dart';
import 'table_repository.dart';

/// O que dá para levar de "só meu" para uma casa (e trazer de volta).
enum SharedKind {
  /// Vale, junto com os gastos lançados nele.
  voucher('voucher'),

  /// Mercado da lista de compras, junto com os itens dele.
  market('market'),

  /// Conta do mês (fixa ou parcela).
  expense('expense'),

  /// Gasto avulso.
  oneOff('one_off'),

  /// Financiamento (migração 0031): a casa vê, só quem lançou muda.
  financing('financing');

  const SharedKind(this.wire);

  /// Como o banco recebe (função share_with_household).
  final String wire;
}

/// Escolher o que a casa vê: cada pessoa leva para a casa só o que quiser
/// dividir (o vale, a lista do mercado, as contas do carro) e o resto
/// continua só dela. Só quem lançou o item muda onde ele fica.
abstract class HouseholdSharing {
  /// Leva o item para a casa [householdId], ou de volta para o pessoal
  /// quando [householdId] é null. Vales levam junto os gastos lançados neles
  /// e mercados os itens da lista; ao sair da casa, o que os outros lançaram
  /// neles fica com o dono.
  Future<void> move(SharedKind kind, String id, String? householdId);
}

/// Usa a função `share_with_household` do banco (migração 0021).
class SupabaseHouseholdSharing implements HouseholdSharing {
  SupabaseHouseholdSharing(this._client);

  final SupabaseClient _client;

  @override
  Future<void> move(SharedKind kind, String id, String? householdId) async {
    try {
      await _client.rpc(
        'share_with_household',
        params: {
          'p_kind': kind.wire,
          'p_id': id,
          'p_household_id': householdId,
        },
      );
    } on PostgrestException catch (e) {
      if (kind == SharedKind.financing &&
          (e.message.contains('Tipo inválido') || e.code == '42703')) {
        throw Exception(
          tr(
            'Falta atualizar o banco do Spendle (migração 0031) para pôr financiamentos na casa.',
          ),
        );
      }
      if (e.code == 'PGRST202' || e.code == '42883') {
        throw Exception(
          tr(
            'Falta atualizar o banco do Spendle (migração 0021) para escolher o que a casa vê.',
          ),
        );
      }
      throw Exception(serverMessage(e.message));
    }
  }
}

/// Versão em memória (testes e modo demonstração), com as mesmas regras do
/// banco.
class MemoryHouseholdSharing implements HouseholdSharing {
  MemoryHouseholdSharing({
    required this.vouchers,
    required this.voucherExpenses,
    required this.markets,
    required this.shoppingItems,
    required this.expenses,
    required this.oneOffs,
    this.financings,
    required this.userId,
  });

  final TableRepository<Voucher> vouchers;
  final TableRepository<VoucherExpense> voucherExpenses;
  final TableRepository<Market> markets;
  final TableRepository<ShoppingItem> shoppingItems;
  final TableRepository<Expense> expenses;
  final TableRepository<OneOffExpense> oneOffs;
  final TableRepository<Financing>? financings;

  /// Quem está usando o app (os testes trocam para simular outra pessoa).
  final String Function() userId;

  /// Em memória, item sem autor é de quem usa o app.
  bool _mine(String? createdBy) => createdBy == null || createdBy == userId();

  Future<T> _find<T extends Entity>(TableRepository<T> table, String id) async {
    final row = (await table.watchAll().first)
        .where((r) => r.id == id)
        .firstOrNull;
    if (row == null) throw Exception(tr('Item não encontrado'));
    return row;
  }

  void _checkOwner(String? createdBy) {
    if (!_mine(createdBy)) {
      throw Exception(tr('Só quem lançou pode mudar onde isso fica.'));
    }
  }

  @override
  Future<void> move(SharedKind kind, String id, String? householdId) async {
    switch (kind) {
      case SharedKind.voucher:
        final v = await _find(vouchers, id);
        _checkOwner(v.createdBy);
        if (v.householdId == householdId) return;
        for (final e in await voucherExpenses.watchAll().first) {
          if (e.voucherId != id || e.householdId != v.householdId) continue;
          await voucherExpenses.upsert(
            VoucherExpense.fromMap({
              ...e.toMap(),
              'household_id': householdId,
              'user_id': v.householdId != null ? v.createdBy : e.userId,
            }),
          );
        }
        await vouchers.upsert(
          Voucher.fromMap({
            ...v.toMap(),
            'household_id': householdId,
            'user_id': v.createdBy,
          }),
        );
      case SharedKind.market:
        final m = await _find(markets, id);
        _checkOwner(m.createdBy);
        if (m.companyId != null) {
          throw Exception(tr('Itens de empresa não vão para casas.'));
        }
        if (m.householdId == householdId) return;
        for (final i in await shoppingItems.watchAll().first) {
          if (i.marketId != id || i.householdId != m.householdId) continue;
          await shoppingItems.upsert(
            ShoppingItem.fromMap({...i.toMap(), 'household_id': householdId}),
          );
        }
        await markets.upsert(
          Market.fromMap({
            ...m.toMap(),
            'household_id': householdId,
            'user_id': m.createdBy,
          }),
        );
      case SharedKind.expense:
        final e = await _find(expenses, id);
        _checkOwner(e.createdBy);
        if (e.companyId != null) {
          throw Exception(tr('Itens de empresa não vão para casas.'));
        }
        await expenses.upsert(
          Expense.fromMap({
            ...e.toMap(),
            'household_id': householdId,
            'user_id': e.createdBy,
          }),
        );
      case SharedKind.oneOff:
        final o = await _find(oneOffs, id);
        _checkOwner(o.createdBy);
        if (o.companyId != null) {
          throw Exception(tr('Itens de empresa não vão para casas.'));
        }
        await oneOffs.upsert(
          OneOffExpense.fromMap({
            ...o.toMap(),
            'household_id': householdId,
            'user_id': o.createdBy,
          }),
        );
      case SharedKind.financing:
        final table = financings;
        if (table == null) throw Exception(tr('Item não encontrado'));
        final f = await _find(table, id);
        _checkOwner(f.createdBy);
        await table.upsert(
          Financing.fromMap({
            ...f.toMap(),
            'household_id': householdId,
            'user_id': f.createdBy,
          }),
        );
    }
  }
}
