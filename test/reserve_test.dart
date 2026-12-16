import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spendle/app.dart';
import 'package:spendle/core/insights.dart';
import 'package:spendle/core/month_summary.dart';
import 'package:spendle/core/year_month.dart';
import 'package:spendle/data/models/models.dart';
import 'package:spendle/data/repositories/spendle_repository.dart';
import 'package:spendle/state/providers.dart';
import 'package:spendle/ui/theme/spendle_theme.dart';
import 'package:spendle/ui/widgets/spendle_widgets.dart';

/// Reserva Livre sem valor preenchido: os avulsos do mês não podem deixá-la
/// negativa (antes aparecia -171,43 em vermelho com a reserva em 0,00).
void main() {
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await initializeDateFormatting('pt_BR');
  });

  const month = YearMonth(2026, 12);
  const avulso = OneOffExpense(
    id: 'c',
    month: month,
    name: 'Mercado',
    amountCents: 17143,
  );

  MonthSummary summary(int reserve) => MonthSummary.compute(
    month: month,
    settings: UserSettings(id: 'u', salaryCents: 300000, reserveCents: reserve),
    allExpenses: const [],
    allOneOffs: const [avulso],
    vouchers: const [],
    allVoucherExpenses: const [],
  );

  test('sem reserva preenchida, o Livre para gastar fica em zero', () {
    expect(summary(0).reserveRemaining, 0);
    // O avulso continua na fatura e no saldo.
    expect(summary(0).oneOffTotal, 17143);
    expect(summary(0).balance, 300000 - 17143);
  });

  test('com reserva preenchida, ela ainda desconta os avulsos', () {
    expect(summary(20000).reserveRemaining, 20000 - 17143);
    // Passar da reserva que a pessoa preencheu ainda fica negativo.
    expect(summary(10000).reserveRemaining, 10000 - 17143);
  });

  test('sem reserva, o resumo não fala em reserva estourada', () {
    final list = buildInsights(
      InsightInput(
        month: month,
        today: DateTime(2026, 12, 10),
        summaryFor: (_) => summary(0),
        personalExpenses: const [],
        cards: const [],
        products: const [],
      ),
    );
    final titles = list.map((i) => i.title).join(' | ');
    expect(titles, isNot(contains('Passou')));
    expect(titles, isNot(contains('por dia para gastar')));
  });

  Future<void> openHome(WidgetTester tester, String theme) async {
    tester.view.physicalSize = const Size(390, 844) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final repo = SpendleRepository.memory();
    await repo.settings.upsert(UserSettings(id: 'local', themeName: theme));
    await repo.oneOffs.upsert(
      OneOffExpense(
        id: 'c',
        month: YearMonth.now(),
        name: 'Mercado',
        amountCents: 17143,
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [repositoryProvider.overrideWithValue(repo)],
        child: const SpendleApp(),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('Livre para gastar em zero usa a cor padrão em todos os temas', (
    tester,
  ) async {
    for (final t in SpendleColors.all) {
      await openHome(tester, t.id);
      final label = find.ancestor(
        of: find.text('Livre para gastar'),
        matching: find.byType(Labeled),
      );
      final pill = find.descendant(
        of: label.first,
        matching: find.byType(ValuePill),
      );
      expect(tester.widget<ValuePill>(pill).cents, 0, reason: t.id);
      final text = tester.widget<Text>(
        find.descendant(of: pill, matching: find.byType(Text)).first,
      );
      final c = SpendleColors.of(tester.element(pill));
      expect(text.data, contains('0,00'), reason: t.id);
      expect(text.style?.color, c.onField, reason: t.id);
      expect(text.style?.color, isNot(SpendleColors.dangerText), reason: t.id);
      final bg = tester.widget<Material>(
        find.descendant(of: pill, matching: find.byType(Material)).first,
      );
      expect(bg.color, c.fieldFill, reason: t.id);
      // Desmonta antes do próximo tema.
      await tester.pumpWidget(const SizedBox());
    }
  });
}
