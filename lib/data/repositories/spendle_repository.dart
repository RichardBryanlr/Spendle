import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/models.dart';
import '../offline/offline_sync.dart';
import '../offline/offline_table_repository.dart';
import '../offline/supabase_remote_rows.dart';
import 'goal_actions.dart';
import 'household_actions.dart';
import 'memory_table_repository.dart';
import 'support_repository.dart';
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
    TableRepository<Goal>? goals,
    TableRepository<GoalMember>? goalMembers,
    TableRepository<GoalContribution>? goalContributions,
    GoalActions? goalActions,
    TableRepository<SalaryBenefit>? salaryBenefits,
    SupportRepository? support,
    this.offline,
  }) : support = support ?? MemorySupportRepository(),
       financings = financings ?? MemoryTableRepository(),
       salaryBenefits = salaryBenefits ?? MemoryTableRepository(),
       companies = companies ?? MemoryTableRepository(),
       markets = markets ?? MemoryTableRepository(),
       goals = goals ?? MemoryTableRepository(),
       goalMembers = goalMembers ?? MemoryTableRepository(),
       goalContributions = goalContributions ?? MemoryTableRepository() {
    this.goalActions =
        goalActions ??
        MemoryGoalActions(goals: this.goals, members: this.goalMembers);
  }

  /// Com [offline], cada tabela abre com a última cópia salva no aparelho e
  /// aceita alterações sem internet (ver [OfflineSync]).
  factory SpendleRepository.supabase(
    SupabaseClient client, {
    OfflineSync? offline,
    String? userId,
  }) {
    // Tabelas em que toda linha é de uma pessoa só (sem casa nem meta).
    // Sem a conta, a escuta fica sem filtro (o RLS continua valendo).
    final ownerId = userId ?? client.auth.currentUser?.id;
    const personal = {
      'user_settings',
      'extra_incomes',
      'cards',
      'products',
      'financings',
      'companies',
      'salary_benefits',
    };
    TableRepository<T> table<T extends Entity>(
      String name,
      T Function(Map<String, dynamic>) fromMap, {
      String primaryKey = 'id',
    }) => offline == null
        ? SupabaseTableRepository<T>(
            client: client,
            table: name,
            primaryKey: primaryKey,
            fromMap: fromMap,
            ownerId: personal.contains(name) ? ownerId : null,
          )
        : OfflineTableRepository<T>(
            remote: SupabaseRemoteRows(
              client: client,
              table: name,
              primaryKey: primaryKey,
              ownerId: personal.contains(name) ? ownerId : null,
            ),
            sync: offline,
            fromMap: fromMap,
          );

    return SpendleRepository(
      settings: table(
        'user_settings',
        UserSettings.fromMap,
        primaryKey: 'user_id',
      ),
      expenses: table('expenses', Expense.fromMap),
      oneOffs: table('one_off_expenses', OneOffExpense.fromMap),
      vouchers: table('vouchers', Voucher.fromMap),
      voucherExpenses: table('voucher_expenses', VoucherExpense.fromMap),
      shoppingItems: table('shopping_items', ShoppingItem.fromMap),
      extraIncomes: table('extra_incomes', ExtraIncome.fromMap),
      cards: table('cards', SpendleCard.fromMap),
      households: table('households', Household.fromMap),
      members: table('household_members', HouseholdMember.fromMap),
      products: table('products', Product.fromMap),
      financings: table('financings', Financing.fromMap),
      companies: table('companies', Company.fromMap),
      markets: table('markets', Market.fromMap),
      goals: table('goals', Goal.fromMap),
      goalMembers: table('goal_members', GoalMember.fromMap),
      goalContributions: table('goal_contributions', GoalContribution.fromMap),
      salaryBenefits: table('salary_benefits', SalaryBenefit.fromMap),
      goalActions: SupabaseGoalActions(client),
      householdActions: SupabaseHouseholdActions(client),
      support: SupabaseSupportRepository(client),
      offline: offline,
    );
  }

  factory SpendleRepository.memory({SupportRepository? support}) {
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
      support: support,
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

  /// Férias e 13º (tabela da migração 0011).
  final TableRepository<SalaryBenefit> salaryBenefits;

  /// Empresas do usuário (tabela da migração 0006).
  final TableRepository<Company> companies;
  final TableRepository<Market> markets;
  final HouseholdActions householdActions;

  /// Metas e quanto cada pessoa guardou nelas (tabelas da migração 0008).
  final TableRepository<Goal> goals;
  final TableRepository<GoalMember> goalMembers;
  final TableRepository<GoalContribution> goalContributions;
  late final GoalActions goalActions;

  /// Dados do apoio por Pix (migração 0012). Fora da cópia offline: é uma
  /// linha só, do dono do app, lida na hora.
  final SupportRepository support;

  /// Fila e cópia offline (null no modo demonstração e nos testes).
  final OfflineSync? offline;
}
