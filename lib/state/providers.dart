/// Estado global do app (Riverpod).
///
/// As telas só leem estes providers e chamam os métodos dos repositórios;
/// nenhuma tela fala direto com o banco.
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../core/household_split.dart';
import '../core/insights.dart';
import '../core/month_summary.dart';
import '../core/year_month.dart';
import '../data/models/models.dart';
import '../data/repositories/spendle_repository.dart';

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

/// Id fixo da receita extra de um mês para o usuário atual.
String extraIncomeId(String userId, YearMonth month) =>
    _uuid.v5(Namespace.url.value, 'spendle:extra:$userId:${month.toKey()}');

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
      .transform(
        StreamTransformer<List<Financing>, List<Financing>>.fromHandlers(
          handleError: (error, stack, sink) {
            ref.read(financingsUnavailableProvider.notifier).set(true);
            sink.add(const []);
          },
        ),
      );
});

class _Flag extends Notifier<bool> {
  @override
  bool build() => false;

  void set(bool value) => state = value;
}

/// true quando a tabela de financiamentos não pôde ser lida.
final financingsUnavailableProvider = NotifierProvider<_Flag, bool>(_Flag.new);

// ---------------------------------------------------------------------------
// Espaço (pessoal ou casa) e cartão selecionados
// ---------------------------------------------------------------------------

class _Selection extends Notifier<String?> {
  @override
  String? build() => null;

  void select(String? id) => state = id;
}

/// Casa aberta na tela inicial (null = finanças pessoais).
final selectedSpaceProvider = NotifierProvider<_Selection, String?>(
  _Selection.new,
);

/// Cartão escolhido no carrossel (null = "Todos").
final selectedCardProvider = NotifierProvider<_Selection, String?>(
  _Selection.new,
);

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

// ---------------------------------------------------------------------------
// Resumos
// ---------------------------------------------------------------------------

/// Todos os dados já carregados, para os cálculos.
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

  List<Expense> get personalExpenses =>
      expenses.where((e) => e.householdId == null).toList();
  List<OneOffExpense> get personalOneOffs =>
      oneOffs.where((e) => e.householdId == null).toList();

  List<HouseholdMember> membersOf(String householdId) =>
      members.where((m) => m.householdId == householdId).toList();

  /// Total das despesas da casa no mês (mensais + avulsos).
  int householdTotal(String householdId, YearMonth month) {
    final e = expenses
        .where((x) => x.householdId == householdId && x.appearsIn(month))
        .fold<int>(0, (s, x) => s + x.amountCents);
    final o = oneOffs
        .where((x) => x.householdId == householdId && x.month == month)
        .fold<int>(0, (s, x) => s + x.amountCents);
    return e + o;
  }

  HouseholdSplit splitOf(Household h, YearMonth month) =>
      HouseholdSplit.compute(
        mode: h.splitMode,
        totalCents: householdTotal(h.id, month),
        members: membersOf(h.id),
      );

  /// Quanto o usuário paga, somando todas as casas.
  int myHouseholdShare(YearMonth month) => households
      .where((h) => membersOf(h.id).any((m) => m.userId == userId))
      .fold<int>(0, (s, h) => s + splitOf(h, month).shareOf(userId));

  /// Resumo pessoal (o que a tela inicial mostra sem filtro de cartão).
  MonthSummary personalSummary(YearMonth month) => MonthSummary.compute(
    month: month,
    settings: settings,
    allExpenses: personalExpenses,
    allOneOffs: personalOneOffs,
    vouchers: vouchers,
    allVoucherExpenses: voucherExpenses,
    allExtraIncomes: extras,
    householdShare: myHouseholdShare(month),
    allFinancings: financings,
  );

  /// Só as despesas de um cartão (para o carrossel).
  MonthSummary cardSummary(YearMonth month, String cardId) =>
      MonthSummary.compute(
        month: month,
        settings: settings,
        allExpenses: personalExpenses.where((e) => e.cardId == cardId).toList(),
        allOneOffs: personalOneOffs.where((e) => e.cardId == cardId).toList(),
        vouchers: const [],
        allVoucherExpenses: const [],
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
        incomeOverride: membersOf(h.id)
            .fold<int>(0, (s, m) => s + m.incomeCents),
      );

  /// Dia de fechamento que vale para uma despesa.
  int closingDayFor(String? cardId) =>
      cards.where((c) => c.id == cardId).firstOrNull?.closingDay ??
      settings.closingDay;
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
  ];
  for (final value in values) {
    if (value.hasError) {
      return AsyncValue.error(
        value.error!,
        value.stackTrace ?? StackTrace.current,
      );
    }
  }
  if (values.any((v) => !v.hasValue)) return const AsyncValue.loading();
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

/// O que a lista da tela inicial mostra: a casa aberta, o cartão escolhido
/// ou tudo.
final visibleSummaryProvider = Provider<AsyncValue<MonthSummary>>((ref) {
  final month = ref.watch(selectedMonthProvider);
  final house = ref.watch(activeHouseholdProvider);
  final card = ref.watch(selectedCardProvider);
  return ref.watch(spendleDataProvider).whenData((d) {
    if (house != null) return d.householdSummary(house, month);
    if (card != null && d.cards.any((c) => c.id == card)) {
      return d.cardSummary(month, card);
    }
    return d.personalSummary(month);
  });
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
            cards: d.cards,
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

/// Itens da lista de compras do mês selecionado, no espaço aberto.
final monthShoppingItemsProvider = Provider<AsyncValue<List<ShoppingItem>>>((
  ref,
) {
  final month = ref.watch(selectedMonthProvider);
  final space = ref.watch(activeHouseholdProvider)?.id;
  return ref
      .watch(shoppingItemsProvider)
      .whenData(
        (items) => items
            .where((i) => i.month == month && i.householdId == space)
            .toList(),
      );
});

/// Meses anteriores ao atual são só leitura (regra do protótipo:
/// "despesas de outros meses ficam cinza e não são editáveis").
final isReadOnlyMonthProvider = Provider<bool>(
  (ref) => ref.watch(selectedMonthProvider).isBefore(YearMonth.now()),
);
