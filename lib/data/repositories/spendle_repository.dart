import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/models.dart';
import 'memory_table_repository.dart';
import 'supabase_table_repository.dart';
import 'table_repository.dart';

/// Reúne o acesso a todas as tabelas do app.
class SpendleRepository {
  SpendleRepository({
    required this.settings,
    required this.expenses,
    required this.oneOffs,
    required this.vouchers,
    required this.voucherExpenses,
    required this.shoppingItems,
    required this.extraIncomes,
  });

  factory SpendleRepository.supabase(SupabaseClient client) => SpendleRepository(
        settings: SupabaseTableRepository(
          client: client,
          table: 'user_settings',
          primaryKey: 'user_id',
          fromMap: UserSettings.fromMap,
        ),
        expenses: SupabaseTableRepository(
          client: client,
          table: 'expenses',
          fromMap: Expense.fromMap,
        ),
        oneOffs: SupabaseTableRepository(
          client: client,
          table: 'one_off_expenses',
          fromMap: OneOffExpense.fromMap,
        ),
        vouchers: SupabaseTableRepository(
          client: client,
          table: 'vouchers',
          fromMap: Voucher.fromMap,
        ),
        voucherExpenses: SupabaseTableRepository(
          client: client,
          table: 'voucher_expenses',
          fromMap: VoucherExpense.fromMap,
        ),
        shoppingItems: SupabaseTableRepository(
          client: client,
          table: 'shopping_items',
          fromMap: ShoppingItem.fromMap,
        ),
        extraIncomes: SupabaseTableRepository(
          client: client,
          table: 'extra_incomes',
          fromMap: ExtraIncome.fromMap,
        ),
      );

  factory SpendleRepository.memory() => SpendleRepository(
        settings: MemoryTableRepository(),
        expenses: MemoryTableRepository(),
        oneOffs: MemoryTableRepository(),
        vouchers: MemoryTableRepository(),
        voucherExpenses: MemoryTableRepository(),
        shoppingItems: MemoryTableRepository(),
        extraIncomes: MemoryTableRepository(),
      );

  final TableRepository<UserSettings> settings;
  final TableRepository<Expense> expenses;
  final TableRepository<OneOffExpense> oneOffs;
  final TableRepository<Voucher> vouchers;
  final TableRepository<VoucherExpense> voucherExpenses;
  final TableRepository<ShoppingItem> shoppingItems;
  final TableRepository<ExtraIncome> extraIncomes;
}
