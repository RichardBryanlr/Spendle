import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/models.dart';
import '../offline/offline_sync.dart';
import '../offline/offline_table_repository.dart';
import '../offline/supabase_remote_rows.dart';
import 'account_repository.dart';
import 'goal_actions.dart';
import 'household_actions.dart';
import 'household_sharing.dart';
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
    TableRepository<CompanyVoucher>? companyVouchers,
    TableRepository<Market>? markets,
    TableRepository<Goal>? goals,
    TableRepository<GoalMember>? goalMembers,
    TableRepository<GoalContribution>? goalContributions,
    GoalActions? goalActions,
    HouseholdSharing? sharing,
    TableRepository<SalaryBenefit>? salaryBenefits,
    TableRepository<EmergencyFund>? emergencyFunds,
    TableRepository<EmergencyMove>? emergencyMoves,
    TableRepository<Profile>? profiles,
    TableRepository<ContactNickname>? nicknames,
    SupportRepository? support,
    AccountRepository? account,
    this.offline,
  }) : support = support ?? MemorySupportRepository(),
       financings = financings ?? MemoryTableRepository(),
       salaryBenefits = salaryBenefits ?? MemoryTableRepository(),
       emergencyFunds = emergencyFunds ?? MemoryTableRepository(),
       emergencyMoves = emergencyMoves ?? MemoryTableRepository(),
       profiles = profiles ?? MemoryTableRepository(),
       nicknames = nicknames ?? MemoryTableRepository(),
       companies = companies ?? MemoryTableRepository(),
       companyVouchers = companyVouchers ?? MemoryTableRepository(),
       markets = markets ?? MemoryTableRepository(),
       goals = goals ?? MemoryTableRepository(),
       goalMembers = goalMembers ?? MemoryTableRepository(),
       goalContributions = goalContributions ?? MemoryTableRepository() {
    this.goalActions =
        goalActions ??
        MemoryGoalActions(goals: this.goals, members: this.goalMembers);
    this.account = account ?? MemoryAccountRepository(_exportFromTables);
    final actions = householdActions;
    this.sharing =
        sharing ??
        MemoryHouseholdSharing(
          vouchers: vouchers,
          voucherExpenses: voucherExpenses,
          markets: this.markets,
          shoppingItems: shoppingItems,
          expenses: expenses,
          oneOffs: oneOffs,
          financings: this.financings,
          userId: () =>
              actions is MemoryHouseholdActions ? actions.userId : 'local',
        );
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
      'companies',
      'company_vouchers',
      'salary_benefits',
      'emergency_funds',
      'emergency_moves',
      'profiles',
      'contact_nicknames',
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
      companyVouchers: table('company_vouchers', CompanyVoucher.fromMap),
      markets: table('markets', Market.fromMap),
      goals: table('goals', Goal.fromMap),
      goalMembers: table('goal_members', GoalMember.fromMap),
      goalContributions: table('goal_contributions', GoalContribution.fromMap),
      salaryBenefits: table('salary_benefits', SalaryBenefit.fromMap),
      emergencyFunds: table(
        'emergency_funds',
        EmergencyFund.fromMap,
        primaryKey: 'user_id',
      ),
      emergencyMoves: table('emergency_moves', EmergencyMove.fromMap),
      profiles: table('profiles', Profile.fromMap, primaryKey: 'user_id'),
      nicknames: table('contact_nicknames', ContactNickname.fromMap),
      goalActions: SupabaseGoalActions(client),
      householdActions: SupabaseHouseholdActions(client),
      sharing: SupabaseHouseholdSharing(client),
      support: SupabaseSupportRepository(client),
      account: SupabaseAccountRepository(client),
      offline: offline,
    );
  }

  factory SpendleRepository.memory({SupportRepository? support}) {
    final households = MemoryTableRepository<Household>();
    final members = MemoryTableRepository<HouseholdMember>();
    final expenses = MemoryTableRepository<Expense>();
    final oneOffs = MemoryTableRepository<OneOffExpense>();
    return SpendleRepository(
      settings: MemoryTableRepository(),
      expenses: expenses,
      oneOffs: oneOffs,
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
        expenses: expenses,
        oneOffs: oneOffs,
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

  /// Reserva de emergência (tabela da migração 0018).
  final TableRepository<EmergencyFund> emergencyFunds;

  /// O que entrou e saiu da reserva de emergência, mês a mês (migração
  /// 0018).
  final TableRepository<EmergencyMove> emergencyMoves;

  /// O nome que a pessoa escolheu para si, em Ajustes (migração 0022).
  final TableRepository<Profile> profiles;

  /// Os apelidos que a pessoa deu a quem divide casas e metas com ela. Só
  /// ela vê (migração 0022).
  final TableRepository<ContactNickname> nicknames;

  /// Empresas do usuário (tabela da migração 0006).
  final TableRepository<Company> companies;

  /// Vales que cada empresa paga para as pessoas (migração 0024).
  final TableRepository<CompanyVoucher> companyVouchers;
  final TableRepository<Market> markets;
  final HouseholdActions householdActions;

  /// Metas e quanto cada pessoa guardou nelas (tabelas da migração 0008).
  final TableRepository<Goal> goals;
  final TableRepository<GoalMember> goalMembers;
  final TableRepository<GoalContribution> goalContributions;
  late final GoalActions goalActions;

  /// O que cada pessoa leva para uma casa e traz de volta (migração 0021).
  late final HouseholdSharing sharing;

  /// Dados do apoio por Pix (migração 0012). Fora da cópia offline: é uma
  /// linha só, do dono do app, lida na hora.
  final SupportRepository support;

  /// Baixar os dados e excluir a conta (migração 0015).
  late final AccountRepository account;

  /// Fila e cópia offline (null no modo demonstração e nos testes).
  final OfflineSync? offline;

  /// Os dados das tabelas como estão agora, no mesmo formato do servidor
  /// (modo demonstração).
  Future<Map<String, dynamic>> _exportFromTables() async {
    Future<List<Map<String, dynamic>>> rows<T extends Entity>(
      TableRepository<T> table,
    ) async => [for (final e in await table.watchAll().first) e.toMap()];
    return {
      'formato': 'spendle-dados-v1',
      'gerado_em': DateTime.now().toUtc().toIso8601String(),
      'user_settings': await rows(settings),
      'expenses': await rows(expenses),
      'one_off_expenses': await rows(oneOffs),
      'vouchers': await rows(vouchers),
      'voucher_expenses': await rows(voucherExpenses),
      'shopping_items': await rows(shoppingItems),
      'extra_incomes': await rows(extraIncomes),
      'cards': await rows(cards),
      'products': await rows(products),
      'financings': await rows(financings),
      'companies': await rows(companies),
      'markets': await rows(markets),
      'salary_benefits': await rows(salaryBenefits),
      'goal_contributions': await rows(goalContributions),
      'emergency_funds': await rows(emergencyFunds),
      'emergency_moves': await rows(emergencyMoves),
      'profiles': await rows(profiles),
      'contact_nicknames': await rows(nicknames),
      'company_vouchers': await rows(companyVouchers),
    };
  }
}
