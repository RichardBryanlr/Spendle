import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:intl/date_symbol_data_local.dart';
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

  testWidgets(
    'mudança no repositório aparece na tela (simula outro aparelho)',
    (tester) async {
      final repo = SpendleRepository.memory();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [repositoryProvider.overrideWithValue(repo)],
          child: const SpendleApp(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Despesas mensais'), findsOneWidget);
      expect(find.text('Nenhuma despesa neste mês'), findsOneWidget);

      // Outro "dispositivo" grava uma despesa.
      await repo.expenses.upsert(
        Expense(
          id: '1',
          name: 'Internet',
          amountCents: 9990,
          startMonth: YearMonth.now(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextField, 'Internet'), findsOneWidget);

      // Navega para o próximo mês: recorrente continua aparecendo.
      await tester.tap(find.byTooltip('Próximo mês'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextField, 'Internet'), findsOneWidget);
    },
  );

  testWidgets(
    'tela inicial não refaz desfoques caros a cada quadro',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            repositoryProvider.overrideWithValue(SpendleRepository.memory()),
          ],
          child: const SpendleApp(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Despesas mensais'), findsOneWidget);
      // O fundo ambiente é feito de degradês, e os vidros da tela inicial
      // ficam sobre ele ou sobre outro vidro: nenhum precisa desfocar.
      expect(find.byType(ImageFiltered), findsNothing);
      expect(find.byType(BackdropFilter), findsNothing);
    },
  );
}
