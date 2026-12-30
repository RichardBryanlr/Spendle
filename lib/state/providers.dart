/// Estado global do app (Riverpod).
///
/// As telas só leem estes providers e chamam os métodos dos repositórios;
/// nenhuma tela fala direto com o banco.
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../core/benefit_payments.dart';
import '../core/household_split.dart';
import '../core/i18n.dart';
import '../core/insights.dart';
import '../core/month_carry.dart';
import '../core/month_summary.dart';
import '../core/return_reserve.dart';
import '../core/voucher_cycle.dart';
import '../core/year_month.dart';
import '../data/friendly_error.dart';
import '../data/models/models.dart';
import '../data/repositories/spendle_repository.dart';
import 'goals_providers.dart';

/// Substituído em `main.dart` pelo repositório real (Supabase) ou em memória.
final repositoryProvider = Provider<SpendleRepository>(
  (ref) => throw UnimplementedError('repositoryProvider não foi configurado'),
);

/// Id do usuário logado (`'local'` no modo demonstração).
final userIdProvider = Provider<String>((ref) => 'local');

const _uuid = Uuid();
String newId() => _uuid.v4();

// ---------------------------------------------------------------------------
// Mês selecionado
// ---------------------------------------------------------------------------

class SelectedMonth extends Notifier<YearMonth> {
  @override
  YearMonth build() => YearMonth.now();

  void next() => _go(state.next);
  void previous() => _go(state.previous);
  void goTo(YearMonth month) => _go(month);
  void today() => _go(YearMonth.now());

  /// Chegar no mês atual vibra o celular (uma vez, mesmo com várias telas
  /// mostrando o seletor de mês).
  void _go(YearMonth month) {
    if (month == state) return;
    state = month;
    if (month == YearMonth.now()) HapticFeedback.mediumImpact();
  }
}

final selectedMonthProvider = NotifierProvider<SelectedMonth, YearMonth>(
  SelectedMonth.new,
);

// ---------------------------------------------------------------------------
// Dados em tempo real
// ---------------------------------------------------------------------------

final settingsProvider = StreamProvider<UserSettings>((ref) {
  final repo = ref.watch(repositoryProvider);
  final userId = ref.watch(userIdProvider);
  return repo.settings.watchAll().map(
    (rows) => rows.isEmpty ? UserSettings(id: userId) : rows.first,
  );
});

final expensesProvider = StreamProvider<List<Expense>>(
  (ref) => ref.watch(repositoryProvider).expenses.watchAll(),
);

final oneOffsProvider = StreamProvider<List<OneOffExpense>>(
  (ref) => ref.watch(repositoryProvider).oneOffs.watchAll(),
);

final vouchersProvider = StreamProvider<List<Voucher>>((ref) {
  return ref
      .watch(repositoryProvider)
      .vouchers
      .watchAll()
      .map(
        (list) => [...list]..sort((a, b) => a.position.compareTo(b.position)),
      );
});

final voucherExpensesProvider = StreamProvider<List<VoucherExpense>>(
  (ref) => ref.watch(repositoryProvider).voucherExpenses.watchAll(),
);

final shoppingItemsProvider = StreamProvider<List<ShoppingItem>>(
  (ref) => ref.watch(repositoryProvider).shoppingItems.watchAll(),
);

final extraIncomesProvider = StreamProvider<List<ExtraIncome>>(
  (ref) => ref.watch(repositoryProvider).extraIncomes.watchAll(),
);

/// Id fixo da receita extra de um mês para o usuário atual (ou para uma
/// das empresas dele).
String extraIncomeId(String userId, YearMonth month, {String? companyId}) =>
    _uuid.v5(
      Namespace.url.value,
      companyId == null
          ? 'spendle:extra:$userId:${month.toKey()}'
          : 'spendle:extra:$userId:company:$companyId:${month.toKey()}',
    );

/// Id fixo de um produto (por código de barras ou nome), para que dois
/// aparelhos atualizem o mesmo registro.
String productId(
  String userId, {
  String? barcode,
  required String name,
}) => _uuid.v5(
  Namespace.url.value,
  'spendle:product:$userId:${barcode != null && barcode.isNotEmpty ? 'b:$barcode' : 'n:${normalizeProductName(name)}'}',
);

final cardsProvider = StreamProvider<List<SpendleCard>>((ref) {
  return ref
      .watch(repositoryProvider)
      .cards
      .watchAll()
      .map(
        (list) => [...list]..sort((a, b) => a.position.compareTo(b.position)),
      );
});

final householdsProvider = StreamProvider<List<Household>>((ref) {
  return ref
      .watch(repositoryProvider)
      .households
      .watchAll()
      .map((list) => [...list]..sort((a, b) => a.name.compareTo(b.name)));
});

final membersProvider = StreamProvider<List<HouseholdMember>>(
  (ref) => ref.watch(repositoryProvider).members.watchAll(),
);

final productsProvider = StreamProvider<List<Product>>(
  (ref) => ref.watch(repositoryProvider).products.watchAll(),
);

/// Financiamentos. Se a tabela ainda não existe no banco (migração 0005 não
/// aplicada), a lista fica vazia em vez de travar o app inteiro.
final financingsProvider = StreamProvider<List<Financing>>((ref) {
  return ref
      .watch(repositoryProvider)
      .financings
      .watchAll()
      .map((list) => [...list]..sort((a, b) => a.name.compareTo(b.name)))
      .transform(_optionalTable(ref, financingsUnavailableProvider));
});

class _Flag extends Notifier<bool> {
  @override
  bool build() => false;

  void set(bool value) => state = value;
}

/// Tabela que veio numa migração mais nova (financiamentos, empresas,
/// mercados). Se ela ainda não existe no servidor, a lista fica vazia e
/// [flag] avisa a tela, sem travar o resto do app. Qualquer outro erro (uma
/// queda de internet, por exemplo) segue como erro normal: a tela continua
/// com os dados que já tinha e a tabela não é dada como "não ativada".
/// Quando os dados voltam a chegar, o aviso some sozinho.
StreamTransformer<List<T>, List<T>> _optionalTable<T>(
  Ref ref,
  NotifierProvider<_Flag, bool> flag,
) => StreamTransformer<List<T>, List<T>>.fromHandlers(
  handleData: (list, sink) {
    if (ref.read(flag)) ref.read(flag.notifier).set(false);
    sink.add(list);
  },
  handleError: (error, stack, sink) {
    if (isMissingTableError(error)) {
      if (!ref.read(flag)) ref.read(flag.notifier).set(true);
      sink.add(const []);
    } else {
      sink.addError(error, stack);
    }
  },
);

/// true quando a tabela de financiamentos não pôde ser lida.
final financingsUnavailableProvider = NotifierProvider<_Flag, bool>(_Flag.new);

/// Férias e 13º. Sem a migração 0011 no servidor, a lista fica vazia e
/// [salaryBenefitsUnavailableProvider] avisa a tela.
final salaryBenefitsProvider = StreamProvider<List<SalaryBenefit>>((ref) {
  return ref
      .watch(repositoryProvider)
      .salaryBenefits
      .watchAll()
      .transform(_optionalTable(ref, salaryBenefitsUnavailableProvider));
});

/// true quando a tabela de férias e 13º não pôde ser lida.
final salaryBenefitsUnavailableProvider = NotifierProvider<_Flag, bool>(
  _Flag.new,
);

/// Reserva de emergência da pessoa (uma linha só). Sem a migração 0018 no
/// servidor fica vazia e [emergencyFundUnavailableProvider] avisa a tela.
final emergencyFundProvider = StreamProvider<EmergencyFund>((ref) {
  final userId = ref.watch(userIdProvider);
  return ref
      .watch(repositoryProvider)
      .emergencyFunds
      .watchAll()
      .transform(_optionalTable(ref, emergencyFundUnavailableProvider))
      .map((rows) => rows.isEmpty ? EmergencyFund(id: userId) : rows.first);
});

/// O que entrou e saiu da reserva de emergência. Sem a migração 0018 fica
/// vazia, como a reserva.
final emergencyMovesProvider = StreamProvider<List<EmergencyMove>>((ref) {
  return ref
      .watch(repositoryProvider)
      .emergencyMoves
      .watchAll()
      .transform(_optionalTable(ref, emergencyFundUnavailableProvider));
});

/// true quando a tabela da reserva de emergência não pôde ser lida.
final emergencyFundUnavailableProvider = NotifierProvider<_Flag, bool>(
  _Flag.new,
);

/// O nome que a pessoa escolheu para si em Ajustes. null quando ainda não
/// escolheu (ou sem a migração 0022 no servidor).
final myProfileProvider = StreamProvider<Profile?>((ref) {
  final userId = ref.watch(userIdProvider);
  return ref
      .watch(repositoryProvider)
      .profiles
      .watchAll()
      .transform(_optionalTable(ref, namesUnavailableProvider))
      .map((rows) => rows.where((p) => p.id == userId).firstOrNull);
});

/// Os apelidos que a pessoa deu, com a linha inteira (para trocar ou tirar).
final contactNicknamesProvider = StreamProvider<List<ContactNickname>>((ref) {
  return ref
      .watch(repositoryProvider)
      .nicknames
      .watchAll()
      .transform(_optionalTable(ref, namesUnavailableProvider));
});

/// Apelido de cada pessoa (id da conta → apelido). Vazio enquanto carrega:
/// a tela mostra o nome de sempre e troca pelo apelido quando ele chega.
final nicknamesProvider = Provider<Map<String, String>>((ref) {
  final rows = ref.watch(contactNicknamesProvider).value ?? const [];
  return {
    for (final n in rows)
      if (n.nickname.trim().isNotEmpty) n.contactId: n.nickname.trim(),
  };
});

/// true quando as tabelas de nome e apelidos (migração 0022) não existem.
final namesUnavailableProvider = NotifierProvider<_Flag, bool>(_Flag.new);

/// Id fixo do apelido que [userId] deu a [contactId], para dois aparelhos
/// mexerem na mesma linha.
String nicknameId(String userId, String contactId) =>
    _uuid.v5(Namespace.url.value, 'spendle:nickname:$userId:$contactId');

/// O nome que aparece para uma pessoa: o apelido que você deu a ela, senão
/// o nome que ela usa na casa ou meta. Vazio quando não há nenhum.
String shownPersonName(
  Map<String, String> nicknames,
  String userId,
  String displayName,
) {
  final nick = nicknames[userId]?.trim() ?? '';
  return nick.isNotEmpty ? nick : displayName.trim();
}

/// Empresas do usuário. Se a tabela ainda não existe no banco (migração 0006
/// não aplicada), a lista fica vazia e o resto do app continua igual.
final companiesProvider = StreamProvider<List<Company>>((ref) {
  return ref
      .watch(repositoryProvider)
      .companies
      .watchAll()
      .map(
        (list) => [...list]
          ..sort((a, b) {
            final p = a.position.compareTo(b.position);
            return p != 0 ? p : a.name.compareTo(b.name);
          }),
      )
      .transform(_optionalTable(ref, companiesUnavailableProvider));
});

/// true quando a tabela de empresas não pôde ser lida.
final companiesUnavailableProvider = NotifierProvider<_Flag, bool>(_Flag.new);

/// Vales que as empresas pagam para as pessoas. Sem a migração 0024 no
/// servidor, a lista fica vazia e [companyVouchersUnavailableProvider] avisa
/// a tela.
final companyVouchersProvider = StreamProvider<List<CompanyVoucher>>((ref) {
  return ref
      .watch(repositoryProvider)
      .companyVouchers
      .watchAll()
      .map(
        (list) => [...list]..sort((a, b) => a.position.compareTo(b.position)),
      )
      .transform(_optionalTable(ref, companyVouchersUnavailableProvider));
});

/// true quando a tabela de vales das empresas (migração 0024) não existe.
final companyVouchersUnavailableProvider = NotifierProvider<_Flag, bool>(
  _Flag.new,
);

// ---------------------------------------------------------------------------
// Espaço (pessoal ou casa) e cartão selecionados
// ---------------------------------------------------------------------------

class _Selection extends Notifier<String?> {
  @override
  String? build() => null;

  void select(String? id) => state = id;
}

/// Espaço aberto na tela inicial: o id de uma casa ou de uma empresa
/// (null = finanças pessoais).
final selectedSpaceProvider = NotifierProvider<_Selection, String?>(
  _Selection.new,
);

/// Cartão escolhido no carrossel (null = "Todos").
final selectedCardProvider = NotifierProvider<_Selection, String?>(
  _Selection.new,
);

/// Último cartão usado num gasto novo, em cada espaço (chave em
/// [lastCardSpaceKey]). Fica guardado neste aparelho, para o próximo gasto já
/// vir com ele e não precisar escolher toda vez.
class LastCards extends Notifier<Map<String, String>> {
  static const _prefix = 'expenses.lastCard.';

  @override
  Map<String, String> build() {
    _load();
    return const {};
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = {
        for (final k in prefs.getKeys())
          if (k.startsWith(_prefix))
            k.substring(_prefix.length): ?prefs.getString(k),
      };
      // O que foi usado enquanto carregava vale mais.
      if (saved.isNotEmpty) state = {...saved, ...state};
    } catch (_) {
      // Sem armazenamento: vale até fechar o app.
    }
  }

  /// Guarda [cardId] como o último usado no espaço da empresa [companyId]
  /// (null = finanças pessoais). "Sem cartão" não apaga o último cartão.
  void remember(String? companyId, String? cardId) {
    if (cardId == null) return;
    final key = lastCardSpaceKey(companyId);
    if (state[key] == cardId) return;
    state = {...state, key: cardId};
    SharedPreferences.getInstance()
        .then((p) => p.setString('$_prefix$key', cardId))
        .catchError((_) => true);
  }
}

/// Espaço do último cartão: cada empresa tem os seus cartões.
String lastCardSpaceKey(String? companyId) => companyId ?? 'pessoal';

final lastCardsProvider = NotifierProvider<LastCards, Map<String, String>>(
  LastCards.new,
);

/// Cartão que já vem escolhido num gasto novo: o filtrado no carrossel, se
/// houver; senão o último usado neste espaço, se ainda existir. Nas casas não
/// há cartão.
final newExpenseCardProvider = Provider<String?>((ref) {
  if (ref.watch(activeHouseholdProvider) != null) return null;
  final selected = ref.watch(selectedCardProvider);
  if (selected != null) return selected;
  final company = ref.watch(activeCompanyProvider)?.id;
  final last = ref.watch(lastCardsProvider)[lastCardSpaceKey(company)];
  if (last == null) return null;
  final cards = ref.watch(spendleDataProvider).value?.cardsFor(company);
  return cards?.any((c) => c.id == last) ?? false ? last : null;
});

/// Casa aberta, se ainda existir (alguém pode ter saído dela).
final activeHouseholdProvider = Provider<Household?>((ref) {
  final id = ref.watch(selectedSpaceProvider);
  if (id == null) return null;
  return ref
      .watch(householdsProvider)
      .value
      ?.where((h) => h.id == id)
      .firstOrNull;
});

/// Empresa aberta, se ainda existir (pode ter sido excluída em outro
/// aparelho).
final activeCompanyProvider = Provider<Company?>((ref) {
  final id = ref.watch(selectedSpaceProvider);
  if (id == null) return null;
  return ref
      .watch(companiesProvider)
      .value
      ?.where((c) => c.id == id)
      .firstOrNull;
});

// ---------------------------------------------------------------------------
// Resumos
// ---------------------------------------------------------------------------

/// Todos os dados já carregados, para os cálculos.
/// Resumos pessoais já calculados de cada [SpendleData] (os dados não mudam
/// depois de criados: uma mudança cria outro).
final _personalCache = Expando<Map<YearMonth, MonthSummary>>();
final _carryStartCache = Expando<(YearMonth?,)>();
final _reserveReleaseCache = Expando<Map<String, YearMonth>>();

class SpendleData {
  const SpendleData({
    required this.userId,
    required this.settings,
    required this.expenses,
    required this.oneOffs,
    required this.vouchers,
    required this.voucherExpenses,
    required this.extras,
    required this.cards,
    required this.households,
    required this.members,
    required this.products,
    this.financings = const [],
    this.companies = const [],
    this.companyVouchers = const [],
    this.salaryBenefits = const [],
    this.emergencyMoves = const [],
    this.goalContributions = const [],
    this.nicknames = const {},
  });

  final String userId;
  final UserSettings settings;
  final List<Expense> expenses;
  final List<OneOffExpense> oneOffs;
  final List<Voucher> vouchers;
  final List<VoucherExpense> voucherExpenses;
  final List<ExtraIncome> extras;
  final List<SpendleCard> cards;
  final List<Household> households;
  final List<HouseholdMember> members;
  final List<Product> products;
  final List<Financing> financings;
  final List<Company> companies;

  /// Vales que as empresas pagam para as pessoas.
  final List<CompanyVoucher> companyVouchers;

  /// Vales que a empresa [companyId] paga, na ordem da lista.
  List<CompanyVoucher> companyVouchersOf(String companyId) =>
      companyVouchers.where((v) => v.companyId == companyId).toList();

  /// Férias e 13º que o usuário lançou (só no pessoal).
  final List<SalaryBenefit> salaryBenefits;

  /// O que entrou e saiu da reserva de emergência (só a pessoa).
  final List<EmergencyMove> emergencyMoves;

  /// Valores guardados e retirados das metas, de todos os participantes.
  final List<GoalContribution> goalContributions;

  /// Só o que a própria pessoa guardou e retirou das metas.
  List<GoalContribution> get myGoalContributions =>
      goalContributions.where((c) => c.userId == userId).toList();

  /// Quanto a pessoa guardou nas metas no mês menos quanto retirou delas.
  /// Sai do Saldo como o que vai para a reserva de emergência. Numa meta de
  /// reserva da volta das férias, só contam os meses antes da volta (ver
  /// `return_reserve.dart`).
  int goalSavedIn(YearMonth month) => goalContributions
      .where(
        (c) =>
            c.userId == userId &&
            YearMonth.fromDate(c.date) == month &&
            goalMoveCounts(c, reserveReleases),
      )
      .fold<int>(0, (s, c) => s + c.amountCents);

  /// Mês em que entra cada meta de reserva da volta das férias da pessoa.
  Map<String, YearMonth> get reserveReleases =>
      _reserveReleaseCache[this] ??= reserveReleaseByGoal(salaryBenefits);

  /// Reserva da volta das férias que entra no Saldo de [month].
  int reserveReleaseInMonth(YearMonth month) =>
      reserveReleaseIn(month, myGoalContributions, reserveReleases);

  /// Como está a reserva da volta das férias [vacation]: quanto guardar,
  /// quanto já guardou e a meta ligada (procurada em [goals]). null quando
  /// as férias não pedem reserva (os dias caem todos no mês do pagamento).
  ReturnReserve? returnReserveOf(
    SalaryBenefit vacation, {
    List<Goal> goals = const [],
  }) {
    final calc = vacationCalcOf(vacation);
    if (calc == null) return null;
    final month = reserveReleaseMonth(calc);
    if (month == null) return null;
    // Com as férias como estão agora (o formulário pede a conta antes de
    // salvar).
    final data = salaryBenefits.any((b) => b == vacation)
        ? this
        : withSalaryBenefit(vacation);
    final s = data.personalSummary(month);
    final goalId = vacation.reserveGoalId;
    final goal = goalId == null
        ? null
        : goals.where((g) => g.id == goalId).firstOrNull;
    final saved = goal == null
        ? 0
        : myGoalContributions
              .where(
                (c) =>
                    c.goalId == goal.id &&
                    YearMonth.fromDate(c.date).isBefore(month),
              )
              .fold<int>(0, (t, c) => t + c.amountCents);
    final own = s.ownBalance;
    final spent = s.income - own;
    // Sem nenhuma conta do mês da volta lançada ainda, a sugestão é o
    // salário dos dias que vieram nas férias (o mês fica como um mês normal).
    final fromSalary = spent <= 0;
    final needed = fromSalary
        ? calc.reserve(netSalaryCents: settings.salaryCents).byMonth[month] ?? 0
        : (own < 0 ? -own : 0);
    return ReturnReserve(
      vacation: vacation,
      month: month,
      neededCents: needed,
      fromSalary: fromSalary,
      savedCents: saved < 0 ? 0 : saved,
      incomeCents: s.income,
      spentCents: spent,
      goal: goal,
    );
  }

  /// Os mesmos dados com [benefit] no lugar do registro de mesmo id (ou a
  /// mais, se é novo).
  SpendleData withSalaryBenefit(SalaryBenefit benefit) => SpendleData(
    userId: userId,
    settings: settings,
    expenses: expenses,
    oneOffs: oneOffs,
    vouchers: vouchers,
    voucherExpenses: voucherExpenses,
    extras: extras,
    cards: cards,
    households: households,
    members: members,
    products: products,
    financings: financings,
    companies: companies,
    companyVouchers: companyVouchers,
    salaryBenefits: [
      for (final b in salaryBenefits)
        if (b.id != benefit.id) b,
      benefit,
    ],
    emergencyMoves: emergencyMoves,
    goalContributions: goalContributions,
    nicknames: nicknames,
  );

  /// Apelidos que a pessoa deu a quem divide casas com ela (só ela vê).
  final Map<String, String> nicknames;

  /// Quanto entrou na reserva menos quanto saiu, no mês.
  int emergencySavedIn(YearMonth month) => emergencyMoves
      .where((m) => m.month == month)
      .fold<int>(0, (s, m) => s + m.amountCents);

  /// Quanto tem na reserva hoje (soma de tudo que entrou e saiu).
  int get emergencyBalance =>
      emergencyMoves.fold<int>(0, (s, m) => s + m.amountCents);

  /// Despesas mensais pessoais ([companyId] null) ou de uma empresa.
  List<Expense> expensesOf({String? companyId}) => expenses
      .where((e) => e.householdId == null && e.companyId == companyId)
      .toList();

  /// Gastos avulsos pessoais ([companyId] null) ou de uma empresa.
  List<OneOffExpense> oneOffsOf({String? companyId}) => oneOffs
      .where((e) => e.householdId == null && e.companyId == companyId)
      .toList();

  /// Cartões pessoais ([companyId] null) ou de uma empresa.
  List<SpendleCard> cardsFor(String? companyId) =>
      cards.where((c) => c.companyId == companyId).toList();

  /// Receitas extras pessoais ([companyId] null) ou de uma empresa.
  List<ExtraIncome> extrasOf({String? companyId}) =>
      extras.where((e) => e.companyId == companyId).toList();

  List<Expense> get personalExpenses => expensesOf();
  List<OneOffExpense> get personalOneOffs => oneOffsOf();
  List<SpendleCard> get personalCards => cardsFor(null);

  Company? companyById(String? id) =>
      id == null ? null : companies.where((c) => c.id == id).firstOrNull;

  List<HouseholdMember> membersOf(String householdId) =>
      members.where((m) => m.householdId == householdId).toList();

  /// Vales pessoais ([householdId] null) ou de uma casa.
  List<Voucher> vouchersOf({String? householdId}) =>
      vouchers.where((v) => v.householdId == householdId).toList();

  /// Gastos com vale pessoais ([householdId] null) ou de uma casa.
  List<VoucherExpense> voucherExpensesOf({String? householdId}) =>
      voucherExpenses.where((e) => e.householdId == householdId).toList();

  /// Só os vales do mês: os pessoais ou os de uma casa (o que a tela de
  /// gastos com vale mostra).
  MonthSummary voucherSummary(YearMonth month, {String? householdId}) =>
      householdId == null
      ? personalSummary(month)
      : MonthSummary.compute(
          month: month,
          settings: settings,
          allExpenses: const [],
          allOneOffs: const [],
          vouchers: vouchersOf(householdId: householdId),
          allVoucherExpenses: voucherExpensesOf(householdId: householdId),
        );

  /// Vales pessoais e os das casas da pessoa: os que ela usa no dia a dia.
  List<Voucher> get myVouchers {
    final houses = {for (final h in myHouseholds) h.id};
    return vouchers
        .where((v) => v.householdId == null || houses.contains(v.householdId))
        .toList();
  }

  /// A tela de gastos com vale no pessoal: os vales pessoais e os das casas,
  /// com todos os gastos deles. O Saldo continua só com os vales pessoais
  /// ([personalSummary]).
  MonthSummary myVoucherSummary(YearMonth month) {
    final houses = {for (final h in myHouseholds) h.id};
    return MonthSummary.compute(
      month: month,
      settings: settings,
      allExpenses: const [],
      allOneOffs: const [],
      vouchers: myVouchers,
      allVoucherExpenses: voucherExpenses
          .where((e) => e.householdId == null || houses.contains(e.householdId))
          .toList(),
    );
  }

  /// Nome de quem lançou um gasto na casa: o apelido que você deu, senão o
  /// que a pessoa pôs em "seu nome na casa". null quando não dá para saber.
  String? memberName(String householdId, String? userId) {
    final who = userId ?? this.userId;
    final m = membersOf(householdId).where((m) => m.userId == who).firstOrNull;
    if (m == null) return null;
    final name = who == this.userId
        ? m.displayName.trim()
        : shownPersonName(nicknames, who, m.displayName);
    return name.isEmpty ? null : name;
  }

  /// Financiamentos que são só de quem usa o app (sem casa). Os que estão
  /// numa casa entram pela parte da pessoa na casa ([myHouseholdShare]).
  List<Financing> get personalFinancings => financings
      .where((f) => f.householdId == null && (f.createdBy ?? userId) == userId)
      .toList();

  /// Financiamentos de uma casa (migração 0031).
  List<Financing> financingsOf(String householdId) =>
      financings.where((f) => f.householdId == householdId).toList();

  static int _installmentIn(Financing f, YearMonth month) =>
      f.plan.rowFor(month)?.paymentCents ?? 0;

  /// Total das despesas da casa no mês (mensais + avulsos + parcelas dos
  /// financiamentos da casa).
  int householdTotal(String householdId, YearMonth month) {
    final e = expenses
        .where((x) => x.householdId == householdId && x.appearsIn(month))
        .fold<int>(0, (s, x) => s + x.amountCents);
    final o = oneOffs
        .where((x) => x.householdId == householdId && x.month == month)
        .fold<int>(0, (s, x) => s + x.amountCents);
    final f = financingsOf(householdId)
        .fold<int>(0, (s, x) => s + _installmentIn(x, month));
    return e + o + f;
  }

  HouseholdSplit splitOf(Household h, YearMonth month) =>
      HouseholdSplit.compute(
        mode: h.splitMode,
        totalCents: householdTotal(h.id, month),
        members: membersOf(h.id),
        authoredCents: h.splitMode == SplitMode.none
            ? householdAuthored(h.id, month)
            : const {},
      );

  /// Quanto cada pessoa lançou na casa no mês (mensais + avulsos), para o
  /// modo "sem divisão". Sem autor (dados locais) conta como de quem usa.
  Map<String, int> householdAuthored(String householdId, YearMonth month) {
    final out = <String, int>{};
    void add(String? who, int cents) =>
        out.update(who ?? userId, (v) => v + cents, ifAbsent: () => cents);
    for (final x in expenses) {
      if (x.householdId == householdId && x.appearsIn(month)) {
        add(x.createdBy, x.amountCents);
      }
    }
    for (final x in oneOffs) {
      if (x.householdId == householdId && x.month == month) {
        add(x.createdBy, x.amountCents);
      }
    }
    for (final x in financingsOf(householdId)) {
      final cents = _installmentIn(x, month);
      if (cents > 0) add(x.createdBy, cents);
    }
    return out;
  }

  /// Casas de que o usuário faz parte.
  List<Household> get myHouseholds => households
      .where((h) => membersOf(h.id).any((m) => m.userId == userId))
      .toList();

  /// Quanto o usuário paga, somando todas as casas.
  int myHouseholdShare(YearMonth month) => myHouseholds.fold<int>(
    0,
    (s, h) => s + splitOf(h, month).shareOf(userId),
  );

  /// Se um item da casa aparece na lista pessoal como bolha: numa casa sem
  /// divisão, só o que a própria pessoa lançou (é o que ela paga); nas outras,
  /// tudo, porque ela paga uma parte de cada conta.
  bool _showsInPersonal(String? householdId, String? createdBy) {
    final h = myHouseholds.where((h) => h.id == householdId).firstOrNull;
    if (h == null) return false;
    if (h.splitMode != SplitMode.none) return true;
    return (createdBy ?? userId) == userId;
  }

  /// Despesas mensais das casas que entram como bolhas na lista pessoal.
  List<Expense> get houseExpensesForPersonal => expenses
      .where((e) => _showsInPersonal(e.householdId, e.createdBy))
      .toList();

  /// Gastos avulsos das casas que entram como bolhas na lista pessoal.
  List<OneOffExpense> get houseOneOffsForPersonal => oneOffs
      .where((e) => _showsInPersonal(e.householdId, e.createdBy))
      .toList();

  /// Etiqueta da bolha de um item da casa na lista pessoal: o nome da casa e,
  /// quando foi outra pessoa que lançou, o nome dela.
  String houseBadge(String householdId, String? createdBy) {
    final house =
        households.where((h) => h.id == householdId).firstOrNull?.name ??
        tr('Casa');
    final who = createdBy ?? userId;
    if (who == userId) return house;
    final name = memberName(householdId, who);
    return name == null ? house : '$house · $name';
  }

  /// O que passou dos vales das casas da pessoa em [month] e aparece na lista
  /// dela: enquanto ninguém marcou que pagou, para todos da casa; depois,
  /// só para quem pagou. Só os vales (o que passou de gastos sem vale da
  /// casa não tem onde guardar quem pagou).
  List<VoucherOverflow> houseVoucherOverflows(YearMonth month) => [
    for (final h in myHouseholds)
      for (final o in voucherSummary(month, householdId: h.id).voucherOverflows)
        if (o.voucher != null &&
            (o.voucher!.payerIn(month) ?? userId) == userId)
          o,
  ];

  /// Primeiro mês de onde a sobra passa para o seguinte (ver
  /// `month_carry.dart`).
  YearMonth? get carryStart => carryStartMonth(
    oneOffs: personalOneOffs,
    voucherExpenses: voucherExpensesOf(),
    vouchers: vouchersOf(),
    extraIncomes: extrasOf(),
    emergencyMoves: emergencyMoves,
    goalContributions: myGoalContributions,
  );

  /// O que sobrou do mês anterior a [month] e entra nele.
  int carryInto(YearMonth month) {
    final start = _carryStartCache[this] ??= (carryStart,);
    final from = start.$1;
    if (from == null || !month.isAfter(from)) return 0;
    return carryOf(personalSummary(month.previous).balance);
  }

  /// Resumo pessoal (o que a tela inicial mostra sem filtro de cartão), com
  /// o que sobrou do mês anterior. Guardado por mês enquanto os dados são
  /// os mesmos, porque cada mês depende do anterior.
  MonthSummary personalSummary(YearMonth month) {
    final cache = _personalCache[this] ??= <YearMonth, MonthSummary>{};
    final cached = cache[month];
    if (cached != null) return cached;
    // Do primeiro mês para a frente, para não empilhar uma chamada por mês.
    final from = (_carryStartCache[this] ??= (carryStart,)).$1;
    if (from != null && month.isAfter(from)) {
      for (var m = from; m.isBefore(month); m = m.next) {
        if (!cache.containsKey(m)) cache[m] = _personalSummary(m);
      }
    }
    return cache[month] = _personalSummary(month);
  }

  MonthSummary _personalSummary(YearMonth month) => MonthSummary.compute(
    carryIn: carryInto(month),
    month: month,
    settings: settings,
    allExpenses: personalExpenses,
    allOneOffs: personalOneOffs,
    // Os vales de uma casa não entram no saldo pessoal de ninguém; só o que
    // passou deles ([houseVoucherOverflows]).
    vouchers: vouchersOf(),
    allVoucherExpenses: voucherExpensesOf(),
    allExtraIncomes: extrasOf(),
    householdShare: myHouseholdShare(month),
    allFinancings: personalFinancings,
    benefitPayments: benefitPayments(salaryBenefits),
    emergencySaved: emergencySavedIn(month),
    goalSaved: goalSavedIn(month),
    reserveIn: reserveReleaseInMonth(month),
    allHouseExpenses: houseExpensesForPersonal,
    allHouseOneOffs: houseOneOffsForPersonal,
    houseVoucherOverflows: houseVoucherOverflows(month),
  );

  /// Só as despesas de um cartão (para o carrossel), pessoal ou da
  /// empresa [company].
  MonthSummary cardSummary(
    YearMonth month,
    String cardId, {
    Company? company,
  }) => MonthSummary.compute(
    month: month,
    settings: company?.asSettings() ?? settings,
    allExpenses: expensesOf(companyId: company?.id)
        .where((e) => e.cardId == cardId)
        .toList(),
    allOneOffs: oneOffsOf(companyId: company?.id)
        .where((e) => e.cardId == cardId)
        .toList(),
    vouchers: const [],
    allVoucherExpenses: const [],
  );

  /// Resumo de uma empresa: receita no lugar do salário, sem vales, casas
  /// nem financiamentos (esses continuam no pessoal). Os vales que a empresa
  /// paga ficam só na aba Vales, fora das despesas.
  MonthSummary companySummary(Company company, YearMonth month) =>
      MonthSummary.compute(
        month: month,
        settings: company.asSettings(),
        allExpenses: expensesOf(companyId: company.id),
        allOneOffs: oneOffsOf(companyId: company.id),
        vouchers: const [],
        allVoucherExpenses: const [],
        allExtraIncomes: extrasOf(companyId: company.id),
      );

  /// Resumo de uma casa: renda = soma das rendas informadas.
  MonthSummary householdSummary(Household h, YearMonth month) =>
      MonthSummary.compute(
        month: month,
        settings: settings,
        allExpenses: expenses.where((e) => e.householdId == h.id).toList(),
        allOneOffs: oneOffs.where((e) => e.householdId == h.id).toList(),
        vouchers: const [],
        allVoucherExpenses: const [],
        allFinancings: financingsOf(h.id),
        incomeOverride: membersOf(h.id)
            .fold<int>(0, (s, m) => s + m.incomeCents),
      );

  /// Dia de fechamento que vale para uma despesa: o do cartão, senão o da
  /// empresa (quando é de uma), senão o das configurações.
  int closingDayFor(String? cardId, {String? companyId}) =>
      cards.where((c) => c.id == cardId).firstOrNull?.closingDay ??
      companyById(companyId)?.closingDay ??
      settings.closingDay;

  /// Dia de fechamento do cartão [cardId], ou null quando o gasto não está
  /// num cartão (sem cartão definido, débito, Pix). Usado nos gastos
  /// avulsos, que só pulam para a fatura seguinte quando são no cartão.
  int? cardClosingDay(String? cardId) => cardId == null
      ? null
      : cards.where((c) => c.id == cardId).firstOrNull?.closingDay;
}

/// Busca de novo todos os dados do servidor. Usado pelo botão "Tentar de
/// novo" quando a tela não conseguiu carregar (sem internet ao abrir o app,
/// por exemplo).
void reloadAllData(WidgetRef ref) {
  ref.invalidate(settingsProvider);
  ref.invalidate(expensesProvider);
  ref.invalidate(oneOffsProvider);
  ref.invalidate(vouchersProvider);
  ref.invalidate(voucherExpensesProvider);
  ref.invalidate(extraIncomesProvider);
  ref.invalidate(cardsProvider);
  ref.invalidate(householdsProvider);
  ref.invalidate(membersProvider);
  ref.invalidate(productsProvider);
  ref.invalidate(financingsProvider);
  ref.invalidate(companiesProvider);
  ref.invalidate(companyVouchersProvider);
  ref.invalidate(shoppingItemsProvider);
  ref.invalidate(marketsProvider);
  ref.invalidate(salaryBenefitsProvider);
  ref.invalidate(emergencyFundProvider);
  ref.invalidate(emergencyMovesProvider);
  refreshGoals(ref);
}

final spendleDataProvider = Provider<AsyncValue<SpendleData>>((ref) {
  final userId = ref.watch(userIdProvider);
  final values = [
    ref.watch(settingsProvider),
    ref.watch(expensesProvider),
    ref.watch(oneOffsProvider),
    ref.watch(vouchersProvider),
    ref.watch(voucherExpensesProvider),
    ref.watch(extraIncomesProvider),
    ref.watch(cardsProvider),
    ref.watch(householdsProvider),
    ref.watch(membersProvider),
    ref.watch(productsProvider),
    ref.watch(financingsProvider),
    ref.watch(companiesProvider),
    ref.watch(salaryBenefitsProvider),
    ref.watch(emergencyMovesProvider),
    ref.watch(companyVouchersProvider),
  ];
  // Um erro depois que os dados já chegaram (a internet caiu um instante)
  // não apaga a tela: ela continua com o que já tinha e se atualiza quando a
  // conexão volta. Só sem nenhum dado a tela mostra o erro.
  for (final value in values) {
    if (value.hasError && !value.hasValue) {
      return AsyncValue.error(
        value.error!,
        value.stackTrace ?? StackTrace.current,
      );
    }
  }
  if (values.any((v) => !v.hasValue)) return const AsyncValue.loading();
  // As metas tiram do Saldo o que foi guardado nelas. Um erro ao lê-las não
  // derruba a tela: o Saldo fica sem elas até voltarem.
  final goalMoves = ref.watch(goalContributionsProvider);
  if (!goalMoves.hasValue && !goalMoves.hasError) {
    return const AsyncValue.loading();
  }
  return AsyncValue.data(
    SpendleData(
      userId: userId,
      settings: values[0].value as UserSettings,
      expenses: values[1].value as List<Expense>,
      oneOffs: values[2].value as List<OneOffExpense>,
      vouchers: values[3].value as List<Voucher>,
      voucherExpenses: values[4].value as List<VoucherExpense>,
      extras: values[5].value as List<ExtraIncome>,
      cards: values[6].value as List<SpendleCard>,
      households: values[7].value as List<Household>,
      members: values[8].value as List<HouseholdMember>,
      products: values[9].value as List<Product>,
      financings: values[10].value as List<Financing>,
      companies: values[11].value as List<Company>,
      salaryBenefits: values[12].value as List<SalaryBenefit>,
      emergencyMoves: values[13].value as List<EmergencyMove>,
      companyVouchers: values[14].value as List<CompanyVoucher>,
      goalContributions: goalMoves.value ?? const [],
      nicknames: ref.watch(nicknamesProvider),
    ),
  );
});

/// Resumo pessoal do mês selecionado (sem filtro de cartão).
final monthSummaryProvider = Provider<AsyncValue<MonthSummary>>((ref) {
  final month = ref.watch(selectedMonthProvider);
  return ref
      .watch(spendleDataProvider)
      .whenData((d) => d.personalSummary(month));
});

/// O que a lista da tela inicial mostra: a casa aberta, a empresa aberta, o
/// cartão escolhido ou tudo.
final visibleSummaryProvider = Provider<AsyncValue<MonthSummary>>((ref) {
  final month = ref.watch(selectedMonthProvider);
  final house = ref.watch(activeHouseholdProvider);
  final company = ref.watch(activeCompanyProvider);
  final card = ref.watch(selectedCardProvider);
  return ref.watch(spendleDataProvider).whenData((d) {
    if (house != null) return d.householdSummary(house, month);
    if (card != null && d.cardsFor(company?.id).any((c) => c.id == card)) {
      return d.cardSummary(month, card, company: company);
    }
    if (company != null) return d.companySummary(company, month);
    return d.personalSummary(month);
  });
});

/// Resumo do espaço aberto sem filtro de cartão: o da empresa aberta ou o
/// pessoal (o Saldo e a Reserva Livre do topo).
final spaceSummaryProvider = Provider<AsyncValue<MonthSummary>>((ref) {
  final company = ref.watch(activeCompanyProvider);
  if (company == null) return ref.watch(monthSummaryProvider);
  final month = ref.watch(selectedMonthProvider);
  return ref
      .watch(spendleDataProvider)
      .whenData((d) => d.companySummary(company, month));
});

// ---------------------------------------------------------------------------
// Vales (pessoais ou da casa aberta)
// ---------------------------------------------------------------------------

/// Casa cujos vales estão abertos: a casa aberta na tela inicial. No pessoal
/// ficam os vales pessoais. Numa empresa a aba Vales mostra os vales que ela
/// paga ([companyVouchersProvider]), não estes.
final voucherHouseholdIdProvider = Provider<String?>(
  (ref) => ref.watch(activeHouseholdProvider)?.id,
);

/// Vales do espaço aberto, na ordem da lista. No pessoal entram também os
/// vales das casas da pessoa (dividir um vale com quem mora junto é o caso
/// mais comum); numa casa aberta, só os dela.
final spaceVouchersProvider = Provider<AsyncValue<List<Voucher>>>((ref) {
  final house = ref.watch(voucherHouseholdIdProvider);
  if (house != null) {
    return ref
        .watch(vouchersProvider)
        .whenData((list) => list.where((v) => v.householdId == house).toList());
  }
  return ref.watch(spendleDataProvider).whenData((d) => d.myVouchers);
});

/// Gastos com vale do mês selecionado, no espaço aberto (pessoal ou casa).
final voucherSummaryProvider = Provider<AsyncValue<MonthSummary>>((ref) {
  final month = ref.watch(selectedMonthProvider);
  final house = ref.watch(voucherHouseholdIdProvider);
  return ref
      .watch(spendleDataProvider)
      .whenData(
        (d) => house == null
            ? d.myVoucherSummary(month)
            : d.voucherSummary(month, householdId: house),
      );
});

/// Na tela dos vales, os meses antes do mês de vale de hoje são só leitura.
/// Com um vale que cai no dia 5, em 3/12 o mês de novembro ainda está
/// aberto (é dele que sai o gasto).
final voucherReadOnlyMonthProvider = Provider<bool>((ref) {
  final today = DateTime.now();
  final vouchers = ref.watch(spaceVouchersProvider).value ?? const <Voucher>[];
  final open = vouchers.fold<YearMonth>(YearMonth.fromDate(today), (m, v) {
    final c = voucherCycleMonth(today, v.reloadDay);
    return c.isBefore(m) ? c : m;
  });
  return ref.watch(selectedMonthProvider).isBefore(open);
});

/// Dicas do mês selecionado.
final insightsProvider = Provider<AsyncValue<List<Insight>>>((ref) {
  final month = ref.watch(selectedMonthProvider);
  return ref
      .watch(spendleDataProvider)
      .whenData(
        (d) => buildInsights(
          InsightInput(
            month: month,
            today: DateTime.now(),
            summaryFor: d.personalSummary,
            personalExpenses: d.personalExpenses,
            cards: d.personalCards,
            products: d.products,
            householdShares: [
              for (final h in d.households)
                if (d.membersOf(h.id).any((m) => m.userId == d.userId))
                  (h.name, d.splitOf(h, month).shareOf(d.userId), h.splitMode),
            ],
          ),
        ),
      );
});

// ---------------------------------------------------------------------------
// Mercados da lista de compras
// ---------------------------------------------------------------------------

/// Todos os mercados que o usuário enxerga (pessoais e das casas). Se a
/// tabela não puder ser lida (migração 0007 ainda não aplicada), a lista fica
/// vazia e a lista de compras funciona como antes, sem mercados.
final marketsProvider = StreamProvider<List<Market>>((ref) {
  return ref
      .watch(repositoryProvider)
      .markets
      .watchAll()
      .transform(_optionalTable(ref, marketsUnavailableProvider));
});

/// true quando a tabela de mercados não pôde ser lida.
final marketsUnavailableProvider = NotifierProvider<_Flag, bool>(_Flag.new);

/// Empresa cuja lista de compras está aberta (null no pessoal e nas casas).
final shoppingCompanyIdProvider = Provider<String?>(
  (ref) => ref.watch(activeHouseholdProvider) == null
      ? ref.watch(activeCompanyProvider)?.id
      : null,
);

/// Chave do espaço onde o mercado escolhido fica guardado: a casa, a
/// empresa ou '' para o pessoal.
String marketSpaceKey(String? householdId, String? companyId) =>
    householdId ?? companyId ?? '';

/// Mercados de um espaço (pessoal, uma casa ou uma empresa), na ordem da
/// barra.
List<Market> marketsOfSpace(
  List<Market> all,
  String? householdId, {
  String? companyId,
}) =>
    all
        .where(
          (m) =>
              m.householdId == householdId &&
              m.companyId == (householdId == null ? companyId : null),
        )
        .toList()
      ..sort(
        (a, b) => a.position != b.position
            ? a.position.compareTo(b.position)
            : a.name.toLowerCase().compareTo(b.name.toLowerCase()),
      );

/// Mercados da barra. No pessoal vêm também os mercados das casas da pessoa
/// (depois dos pessoais), para a lista de compras dividida ficar à mão sem
/// trocar de perfil.
final spaceMarketsProvider = Provider<List<Market>>((ref) {
  final space = ref.watch(activeHouseholdProvider)?.id;
  final company = ref.watch(shoppingCompanyIdProvider);
  final all = ref.watch(marketsProvider).value ?? const <Market>[];
  final own = marketsOfSpace(all, space, companyId: company);
  if (space != null || company != null) return own;
  final houses =
      ref.watch(spendleDataProvider).value?.myHouseholds ?? const <Household>[];
  return [...own, for (final h in houses) ...marketsOfSpace(all, h.id)];
});

/// Em qual mercado o item aparece. Item sem mercado (de antes dos mercados,
/// ou cujo mercado sumiu) aparece no primeiro mercado do espaço dele.
String? effectiveMarketId(ShoppingItem item, List<Market> spaceMarkets) {
  if (spaceMarkets.any((m) => m.id == item.marketId)) return item.marketId;
  return spaceMarkets
      .where((m) => m.householdId == item.householdId)
      .firstOrNull
      ?.id;
}

/// Casa onde fica um item novo da lista de compras: a do mercado aberto
/// (um mercado da casa no pessoal) ou a casa aberta.
final shoppingHouseholdIdProvider = Provider<String?>(
  (ref) =>
      ref.watch(activeMarketProvider)?.householdId ??
      ref.watch(activeHouseholdProvider)?.id,
);

/// Mercado escolhido em cada espaço (chave em [marketSpaceKey]). Fica guardado
/// neste aparelho, para a lista abrir no último mercado usado.
class SelectedMarkets extends Notifier<Map<String, String>> {
  static const _prefix = 'shopping.market.';

  @override
  Map<String, String> build() {
    _load();
    return const {};
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = {
        for (final k in prefs.getKeys())
          if (k.startsWith(_prefix))
            k.substring(_prefix.length): ?prefs.getString(k),
      };
      // O que a pessoa escolheu enquanto carregava vale mais.
      if (saved.isNotEmpty) state = {...saved, ...state};
    } catch (_) {
      // Sem armazenamento: a escolha vale até fechar o app.
    }
  }

  void select(String key, String marketId) {
    state = {...state, key: marketId};
    SharedPreferences.getInstance()
        .then((p) => p.setString('$_prefix$key', marketId))
        .catchError((_) => true);
  }
}

final selectedMarketsProvider =
    NotifierProvider<SelectedMarkets, Map<String, String>>(SelectedMarkets.new);

/// Mercado aberto na lista de compras (null = espaço ainda sem mercados).
final activeMarketProvider = Provider<Market?>((ref) {
  final space = marketSpaceKey(
    ref.watch(activeHouseholdProvider)?.id,
    ref.watch(shoppingCompanyIdProvider),
  );
  final markets = ref.watch(spaceMarketsProvider);
  final chosen = ref.watch(selectedMarketsProvider)[space];
  return markets.where((m) => m.id == chosen).firstOrNull ??
      markets.firstOrNull;
});

/// Itens da lista de compras do mês selecionado, no espaço e no mercado
/// abertos.
final monthShoppingItemsProvider = Provider<AsyncValue<List<ShoppingItem>>>((
  ref,
) {
  final month = ref.watch(selectedMonthProvider);
  final space = ref.watch(shoppingHouseholdIdProvider);
  final company = space == null ? ref.watch(activeCompanyProvider)?.id : null;
  final markets = ref.watch(spaceMarketsProvider);
  final market = ref.watch(activeMarketProvider)?.id;
  return ref
      .watch(shoppingItemsProvider)
      .whenData(
        (items) => items
            .where(
              (i) =>
                  i.month == month &&
                  i.householdId == space &&
                  i.companyId == company &&
                  effectiveMarketId(i, markets) == market &&
                  // O que já foi pago sai da lista da vez e fica no
                  // histórico.
                  i.inList,
            )
            .toList(),
      );
});

/// Meses anteriores ao atual são só leitura (regra do protótipo:
/// "despesas de outros meses ficam cinza e não são editáveis").
final isReadOnlyMonthProvider = Provider<bool>(
  (ref) => ref.watch(selectedMonthProvider).isBefore(YearMonth.now()),
);
