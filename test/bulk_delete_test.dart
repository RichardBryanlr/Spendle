import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spendle/app.dart';
import 'package:spendle/core/year_month.dart';
import 'package:spendle/data/models/models.dart';
import 'package:spendle/data/repositories/spendle_repository.dart';
import 'package:spendle/state/providers.dart';

void main() {
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await initializeDateFormatting('pt_BR');
  });

  testWidgets('exclui várias despesas de uma vez', (tester) async {
    // Tela de celular, para as três linhas caberem.
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repo = SpendleRepository.memory();
    final now = YearMonth.now();
    for (final (id, name) in [
      ('1', 'Internet'),
      ('2', 'Academia'),
      ('3', 'Luz'),
    ]) {
      await repo.expenses.upsert(
        Expense(id: id, name: name, amountCents: 1000, startMonth: now),
      );
    }
    await tester.pumpWidget(
      ProviderScope(
        overrides: [repositoryProvider.overrideWithValue(repo)],
        child: const SpendleApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Excluir várias'));
    await tester.pumpAndSettle();
    expect(find.text('Excluir'), findsOneWidget); // nada marcado ainda

    await tester.tap(find.text('Internet'));
    await tester.tap(find.text('Luz'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Excluir (2)'));
    await tester.pumpAndSettle();
    expect(find.text('Excluir 2 despesas de uma vez?'), findsOneWidget);
    await tester.tap(find.text('Excluir'));
    await tester.pumpAndSettle();

    // Sai do modo de seleção e só a Academia fica.
    expect(find.byTooltip('Excluir várias'), findsOneWidget);
    expect(find.text('Internet'), findsNothing);
    expect(find.text('Luz'), findsNothing);
    expect(find.text('Academia'), findsOneWidget);
  });
}
