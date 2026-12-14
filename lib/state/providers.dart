/// Estado global do app (Riverpod).
///
/// As telas só leem estes providers e chamam os métodos dos repositórios;
/// nenhuma tela fala direto com o banco.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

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

  void next() => state = state.next;
  void previous() => state = state.previous;
  void goTo(YearMonth month) => state = month;
  void today() => state = YearMonth.now();
}

final selectedMonthProvider =
    NotifierProvider<SelectedMonth, YearMonth>(SelectedMonth.new);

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
  return ref.watch(repositoryProvider).vouchers.watchAll().map(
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

/// Resumo do mês selecionado. Fica em "carregando" até todos os streams
/// terem emitido pelo menos uma vez.
final monthSummaryProvider = Provider<AsyncValue<MonthSummary>>((ref) {
  final month = ref.watch(selectedMonthProvider);
  final settings = ref.watch(settingsProvider);
  final expenses = ref.watch(expensesProvider);
  final oneOffs = ref.watch(oneOffsProvider);
  final vouchers = ref.watch(vouchersProvider);
  final voucherExpenses = ref.watch(voucherExpensesProvider);
  final extras = ref.watch(extraIncomesProvider);

  final all = [settings, expenses, oneOffs, vouchers, voucherExpenses, extras];
  for (final value in all) {
    if (value.hasError) {
      return AsyncValue.error(value.error!, value.stackTrace ?? StackTrace.current);
    }
  }
  if (all.any((v) => !v.hasValue)) return const AsyncValue.loading();

  return AsyncValue.data(
    MonthSummary.compute(
      month: month,
      settings: settings.requireValue,
      allExpenses: expenses.requireValue,
      allOneOffs: oneOffs.requireValue,
      vouchers: vouchers.requireValue,
      allVoucherExpenses: voucherExpenses.requireValue,
      allExtraIncomes: extras.requireValue,
    ),
  );
});

/// Itens da lista de compras do mês selecionado.
final monthShoppingItemsProvider = Provider<AsyncValue<List<ShoppingItem>>>((ref) {
  final month = ref.watch(selectedMonthProvider);
  return ref
      .watch(shoppingItemsProvider)
      .whenData((items) => items.where((i) => i.month == month).toList());
});

/// Meses anteriores ao atual são só leitura (regra do protótipo:
/// "despesas de outros meses ficam cinza e não são editáveis").
final isReadOnlyMonthProvider = Provider<bool>(
  (ref) => ref.watch(selectedMonthProvider).isBefore(YearMonth.now()),
);
