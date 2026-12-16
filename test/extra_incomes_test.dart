import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spendle/app.dart';
import 'package:spendle/core/money.dart';
import 'package:spendle/core/year_month.dart';
import 'package:spendle/data/models/models.dart';
import 'package:spendle/data/repositories/spendle_repository.dart';
import 'package:spendle/features/home/extra_incomes.dart';
import 'package:spendle/state/providers.dart';

Future<SpendleRepository> _open(WidgetTester tester) async {
  tester.view.physicalSize = const Size(390, 844) * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  final repo = SpendleRepository.memory();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [repositoryProvider.overrideWithValue(repo)],
      child: const SpendleApp(),
    ),
  );
  await tester.pumpAndSettle();
  return repo;
}

Future<void> _add(WidgetTester tester, String name, String value) async {
  await tester.tap(find.byKey(const ValueKey('receita-adicionar')));
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(const ValueKey('receita-nome')), name);
  await tester.enterText(
    find.byKey(const ValueKey('receita-valor')),
    '${formatCents(0)}$value',
  );
  await tester.tap(find.text('Adicionar').last);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await initializeDateFormatting('pt_BR');
  });

  testWidgets('receitas extras entram uma de cada vez, com o nome', (
    tester,
  ) async {
    final repo = await _open(tester);
    final now = YearMonth.now();
    // Valor de antes (um só por mês): vira a primeira receita da lista.
    await repo.extraIncomes.upsert(
      ExtraIncome(
        id: extraIncomeId('local', now),
        month: now,
        amountCents: 3000,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Receita extra do mês'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Receitas extras de'));
    await tester.pumpAndSettle();
    // A antiga aparece como a primeira receita e é o total do mês.
    expect(find.text(formatCents(3000)), findsNWidgets(2));

    await _add(tester, 'Presente da mãe', '20000');
    await _add(tester, 'Amigo', '5000');

    expect(find.text('Presente da mãe'), findsOneWidget);
    expect(find.text('Amigo'), findsOneWidget);
    expect(find.text(formatCents(28000)), findsOneWidget);

    final rows = await repo.extraIncomes.watchAll().first;
    expect(rows.where((e) => e.month == now), hasLength(3));
    expect(rows.map((e) => e.name), containsAll(['Presente da mãe', 'Amigo']));

    // A lista segue a ordem em que foram lançadas, a antiga primeiro.
    final names = tester
        .widgetList<Text>(
          find.descendant(
            of: find.byType(ExtraIncomesSheet),
            matching: find.byType(Text),
          ),
        )
        .map((t) => t.data)
        .toList();
    expect(names.indexOf('Receita extra'), lessThan(names.indexOf('Amigo')));
    expect(names.indexOf('Presente da mãe'), lessThan(names.indexOf('Amigo')));
  });
}
