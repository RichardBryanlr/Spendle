import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/models.dart';
import 'household_actions.dart';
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
    required this.cards,
    required this.households,
    required this.members,
    required this.products,
    required this.householdActions,
    TableRepository<Financing>? financings,
    TableRepository<Company>? companies,
    TableRepository<Market>? markets,
  }) : financings = financings ?? MemoryTableRepository(),
       companies = companies ?? MemoryTableRepository(),
       markets = markets ?? MemoryTableRepository();

  factory SpendleRepository.supabase(SupabaseClient client) =>
      SpendleRepository(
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
        cards: SupabaseTableRepository(
          client: client,
          table: 'cards',
          fromMap: SpendleCard.fromMap,
        ),
        households: SupabaseTableRepository(
          client: client,
          table: 'households',
          fromMap: Household.fromMap,
        ),
        members: SupabaseTableRepository(
          client: client,
          table: 'household_members',
          fromMap: HouseholdMember.fromMap,
        ),
        products: SupabaseTableRepository(
          client: client,
          table: 'products',
          fromMap: Product.fromMap,
        ),
        financings: SupabaseTableRepository(
          client: client,
          table: 'financings',
          fromMap: Financing.fromMap,
        ),
        companies: SupabaseTableRepository(
          client: client,
          table: 'companies',
          fromMap: Company.fromMap,
        ),
        markets: SupabaseTableRepository(
          client: client,
          table: 'markets',
          fromMap: Market.fromMap,
        ),
        householdActions: SupabaseHouseholdActions(client),
      );

  factory SpendleRepository.memory() {
    final households = MemoryTableRepository<Household>();
    final members = MemoryTableRepository<HouseholdMember>();
    return SpendleRepository(
      settings: MemoryTableRepository(),
      expenses: MemoryTableRepository(),
      oneOffs: MemoryTableRepository(),
      vouchers: MemoryTableRepository(),
      voucherExpenses: MemoryTableRepository(),
      shoppingItems: MemoryTableRepository(),
      extraIncomes: MemoryTableRepository(),
      cards: MemoryTableRepository(),
      households: households,
      members: members,
      products: MemoryTableRepository(),
      financings: MemoryTableRepository(),
      companies: MemoryTableRepository(),
      markets: MemoryTableRepository(),
      householdActions: MemoryHouseholdActions(
        households: households,
        members: members,
      ),
    );
  }

  final TableRepository<UserSettings> settings;
  final TableRepository<Expense> expenses;
  final TableRepository<OneOffExpense> oneOffs;
  final TableRepository<Voucher> vouchers;
  final TableRepository<VoucherExpense> voucherExpenses;
  final TableRepository<ShoppingItem> shoppingItems;
  final TableRepository<ExtraIncome> extraIncomes;
  final TableRepository<SpendleCard> cards;
  final TableRepository<Household> households;
  final TableRepository<HouseholdMember> members;
  final TableRepository<Product> products;
  final TableRepository<Financing> financings;

  /// Empresas do usuário (tabela da migração 0006).
  final TableRepository<Company> companies;
  final TableRepository<Market> markets;
  final HouseholdActions householdActions;
}
