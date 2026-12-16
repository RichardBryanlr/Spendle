import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendle/core/money.dart';
import 'package:spendle/core/month_summary.dart';
import 'package:spendle/core/suggestions.dart';
import 'package:spendle/core/year_month.dart';
import 'package:spendle/data/models/models.dart';
import 'package:spendle/features/insights/suggestions_view.dart';
import 'package:spendle/state/suggestions_providers.dart';
import 'package:spendle/ui/theme/spendle_theme.dart';

/// Sugestões: só com os dados do usuário, com nível regulável e sempre
/// marcadas como sugestão.
void main() {
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await initializeDateFormatting('pt_BR');
  });

  const month = YearMonth(2026, 12);
  const settings = UserSettings(id: 'u', salaryCents: 500000);
  final fixed = [
    Expense(
      id: 'aluguel',
      name: 'Aluguel',
      amountCents: 150000,
      startMonth: const YearMonth(2026, 1),
    ),
    Expense(
      id: 'luz',
      name: 'Luz',
      amountCents: 30000,
      startMonth: const YearMonth(2026, 1),
    ),
    Expense(
      id: 'netflix',
      name: 'Netflix',
      amountCents: 4490,
      startMonth: const YearMonth(2026, 1),
    ),
    Expense(
      id: 'spotify',
      name: 'Spotify',
      amountCents: 2190,
      startMonth: const YearMonth(2026, 1),
    ),
    // Parcela não conta como despesa fixa da reserva.
    Expense(
      id: 'tv',
      name: 'TV',
      amountCents: 50000,
      startMonth: const YearMonth(2026, 10),
      installments: 10,
    ),
  ];

  OneOffExpense oneOff(String id, YearMonth m, String name, int cents) =>
      OneOffExpense(id: id, month: m, name: name, amountCents: cents);

  MonthSummary summaryWith(YearMonth m, List<OneOffExpense> oneOffs) =>
      MonthSummary.compute(
        month: m,
        settings: settings,
        allExpenses: fixed,
        allOneOffs: oneOffs,
        vouchers: const [],
        allVoucherExpenses: const [],
      );

  /// Três meses calmos e um dezembro com mais delivery e mais Uber.
  final oneOffs = <OneOffExpense>[
    for (var i = 1; i <= 3; i++) ...[
      oneOff('ifood$i', month.addMonths(-i), 'iFood', 6000),
      oneOff('uber$i', month.addMonths(-i), 'Uber 0$i', 15000),
    ],
    for (var i = 0; i < 8; i++)
      oneOff('pedido$i', month, i.isEven ? 'iFood' : "McDonald's", 9000),
    oneOff('uber', month, 'Uber', 32000),
    for (var i = 0; i < 9; i++) oneOff('cafe$i', month, 'Café', 1200),
  ];
  MonthSummary summary(YearMonth m) => summaryWith(m, oneOffs);

  List<Suggestion> all({int? saved}) => buildSuggestions(
    SuggestionInput(
      month: month,
      today: DateTime(2026, 12, 20),
      summaryFor: summary,
      emergencySavedCents: saved,
    ),
  );

  test('reconhece delivery e assinaturas pelo nome', () {
    expect(isDeliveryName('iFood *Pizzaria'), isTrue);
    expect(isDeliveryName("McDonald's"), isTrue);
    expect(isDeliveryName('BK Paulista'), isTrue);
    expect(isDeliveryName('Mercado'), isFalse);
    // Palavra inteira: "bk" dentro de outra palavra não conta.
    expect(isDeliveryName('Bkraft'), isFalse);
    expect(isSubscriptionName('Netflix'), isTrue);
    expect(isSubscriptionName('Luz'), isFalse);
  });

  test('reserva de emergência: 3 a 6 meses das despesas fixas', () {
    final s = all().firstWhere((s) => s.kind == SuggestionKind.emergency);
    // Fixas: 1.500 + 300 + 44,90 + 21,90 = 1.866,80 (sem a parcela).
    expect(s.title, contains(formatCents(560040)));
    expect(s.title, contains(formatCents(1120080)));
    expect(s.why, contains('regra prática'));
    expect(s.strength, SuggestionStrength.strong);
  });

  test('com reserva guardada, a sugestão fica mais leve', () {
    final some = all(saved: 200000)
        .firstWhere((s) => s.kind == SuggestionKind.emergency);
    expect(some.strength, SuggestionStrength.medium);
    expect(some.why, contains(formatCents(200000)));
    final done = all(saved: 600000)
        .firstWhere((s) => s.kind == SuggestionKind.emergency);
    expect(done.strength, SuggestionStrength.weak);
    expect(done.title, contains('já cobre'));
  });

  test('delivery, gastos pequenos, gasto que subiu e assinaturas', () {
    final list = all();
    final kinds = list.map((s) => s.kind).toSet();
    expect(kinds, containsAll(SuggestionKind.values));
    final delivery = list.firstWhere((s) => s.kind == SuggestionKind.delivery);
    expect(delivery.title, contains(formatCents(72000)));
    expect(delivery.why, contains('8 pedidos'));
    final rising = list.firstWhere((s) => s.kind == SuggestionKind.rising);
    expect(rising.title, startsWith('Uber subiu 113%'));
    final small = list.firstWhere((s) => s.kind == SuggestionKind.smallSpends);
    expect(small.title, '9 gastos pequenos somaram ${formatCents(10800)}');
    // Nada de julgamento no texto.
    for (final s in list) {
      expect('${s.title} ${s.why}'.toLowerCase(), isNot(contains('bobagem')));
    }
  });

  test('sem dados suficientes, nenhuma sugestão', () {
    final empty = buildSuggestions(
      SuggestionInput(
        month: month,
        today: DateTime(2026, 12, 20),
        summaryFor: (m) => MonthSummary.compute(
          month: m,
          settings: const UserSettings(id: 'u'),
          allExpenses: const [],
          allOneOffs: const [],
          vouchers: const [],
          allVoucherExpenses: const [],
        ),
      ),
    );
    expect(empty, isEmpty);
  });

  test('o nível controla quantas aparecem; desligado não mostra nada', () {
    final list = all();
    expect(pickSuggestions(list, SuggestionLevel.off), isEmpty);
    final light = pickSuggestions(list, SuggestionLevel.light);
    expect(light.length, lessThanOrEqualTo(2));
    expect(light.every((s) => s.strength == SuggestionStrength.strong), isTrue);
    final normal = pickSuggestions(list, SuggestionLevel.normal);
    expect(normal.length, greaterThanOrEqualTo(light.length));
    expect(normal.length, lessThanOrEqualTo(4));
    final frequent = pickSuggestions(list, SuggestionLevel.frequent);
    expect(frequent.length, greaterThan(normal.length));
    expect(SuggestionLevel.fromCode(null), SuggestionLevel.light);
  });

  test('tipo silenciado e sugestão dispensada somem', () {
    final list = all();
    final frequent = pickSuggestions(
      list,
      SuggestionLevel.frequent,
      muted: {SuggestionKind.delivery},
      dismissed: {'emergency:${month.toKey()}'},
    );
    expect(frequent.any((s) => s.kind == SuggestionKind.delivery), isFalse);
    expect(frequent.any((s) => s.kind == SuggestionKind.emergency), isFalse);
    // A dispensada volta no mês seguinte (outra chave).
    expect(
      list.firstWhere((s) => s.kind == SuggestionKind.emergency).id,
      'emergency:2026-12',
    );
  });

  testWidgets('a escolha do nível e os tipos ficam guardados no aparelho', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(
      container.read(suggestionPrefsProvider).level,
      SuggestionLevel.light,
    );
    final n = container.read(suggestionPrefsProvider.notifier);
    n.setLevel(SuggestionLevel.off);
    n.setMuted(SuggestionKind.rising, true);
    n.dismiss('delivery:2026-12');
    await tester.pump();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('suggestions.level'), 'off');
    expect(prefs.getStringList('suggestions.muted'), ['rising']);
    expect(prefs.getStringList('suggestions.dismissed'), ['delivery:2026-12']);

    // Abrindo de novo, volta como estava.
    final again = ProviderContainer();
    addTearDown(again.dispose);
    again.read(suggestionPrefsProvider);
    await tester.pump();
    expect(again.read(suggestionPrefsProvider).level, SuggestionLevel.off);
    expect(again.read(suggestionPrefsProvider).muted, {SuggestionKind.rising});
  });

  testWidgets('cada sugestão diz "Sugestão" e o aviso aparece', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final list = pickSuggestions(all(), SuggestionLevel.normal);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          suggestionsProvider.overrideWithValue(AsyncValue.data(list)),
        ],
        child: MaterialApp(
          theme: SpendleColors.all.first.toThemeData(),
          home: const Scaffold(
            body: SingleChildScrollView(child: SuggestionsSection()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Sugestão'), findsNWidgets(list.length));
    expect(find.text(suggestionsDisclaimer()), findsOneWidget);
    expect(find.text('Dispensar'), findsNWidgets(list.length));
    expect(find.text('Não mostrar este tipo'), findsNWidgets(list.length));
  });
}
