import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendle/core/money.dart';
import 'package:spendle/core/year_month.dart';
import 'package:spendle/data/models/models.dart';

import 'mobile_shell_test.dart' show field;
import 'usability_test.dart' show openPhone;

/// Gasto avulso no cartão feito no dia do fechamento ou depois entra na
/// fatura do mês seguinte, como as compras parceladas.
void main() {
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await initializeDateFormatting('pt_BR');
  });
  setUp(
    () => SharedPreferences.setMockInitialValues({
      'tutorial.welcome_seen': true,
      'tutorial.about_you_seen': true,
      'tutorial.intros_seen': [
        'home',
        'shopping',
        'vouchers',
        'settings',
        'plan',
        'goals',
        'households',
        'financing',
        'cards',
        'billImport',
      ],
    }),
  );

  // O cartão fecha hoje: o gasto de hoje já é da fatura seguinte.
  final today = DateTime.now();
  final now = YearMonth.fromDate(today);

  Future<void> add(WidgetTester tester, String name, {String? card}) async {
    await tester.tap(find.byTooltip('Adicionar gasto avulso'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Ex.: Cinema'), name);
    await tester.enterText(field(formatCents(0)), '${formatCents(0)}1000');
    await tester.pumpAndSettle();
    if (card != null) {
      await tester.tap(find.text('Sem cartão definido'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(card).last);
      await tester.pumpAndSettle();
    }
  }

  testWidgets('no cartão, depois do fechamento vai para o mês seguinte', (
    tester,
  ) async {
    final repo = await openPhone(tester);
    await repo.cards.upsert(
      SpendleCard(id: 'nu', name: 'Nubank', closingDay: today.day),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gastos Avulsos'));
    await tester.pumpAndSettle();

    await add(tester, 'Cinema', card: 'Nubank');
    // O painel avisa antes de salvar.
    expect(
      find.text(
        'Depois do fechamento: entra na fatura de ${now.next.longLabel()}.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Adicionar'));
    await tester.pumpAndSettle();

    final saved = (await repo.oneOffs.watchAll().first).single;
    expect(saved.month, now.next);
    expect(saved.cardId, 'nu');
  });

  testWidgets('sem cartão, o gasto fica no mês de hoje', (tester) async {
    final repo = await openPhone(tester);
    await repo.cards.upsert(
      SpendleCard(id: 'nu', name: 'Nubank', closingDay: today.day),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gastos Avulsos'));
    await tester.pumpAndSettle();

    await add(tester, 'Feira');
    expect(find.textContaining('Depois do fechamento'), findsNothing);
    await tester.tap(find.text('Adicionar'));
    await tester.pumpAndSettle();

    final saved = (await repo.oneOffs.watchAll().first).single;
    expect(saved.month, now);
    expect(saved.cardId, isNull);
  });
}
