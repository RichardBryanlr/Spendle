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

  /// Abre o app numa tela de celular com três despesas no mês.
  Future<void> openWithThreeExpenses(WidgetTester tester) async {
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
  }

  Future<void> deleteTwoAndCheck(WidgetTester tester) async {
    await tester.tap(find.text('Excluir (2)'));
    await tester.pumpAndSettle();
    expect(find.text('Excluir 2 despesas de uma vez?'), findsOneWidget);
    await tester.tap(find.text('Excluir'));
    await tester.pumpAndSettle();

    // Sai do modo de seleção e só a Academia fica.
    expect(find.text('Cancelar'), findsNothing);
    expect(find.text('Internet'), findsNothing);
    expect(find.text('Luz'), findsNothing);
    expect(find.text('Academia'), findsOneWidget);
  }

  testWidgets(
    'computador: exclui várias pelo botão de lixeira, sem botão da câmera',
    (tester) async {
      await openWithThreeExpenses(tester);
      expect(find.byTooltip('Ler nota fiscal (QR Code)'), findsNothing);

      await tester.tap(find.byTooltip('Excluir várias'));
      await tester.pumpAndSettle();
      expect(find.text('Excluir'), findsOneWidget); // nada marcado ainda

      await tester.tap(find.text('Internet'));
      await tester.tap(find.text('Luz'));
      await tester.pumpAndSettle();
      await deleteTwoAndCheck(tester);
      expect(find.byTooltip('Excluir várias'), findsOneWidget);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  testWidgets(
    'celular: segurar uma despesa entra na seleção já com ela marcada',
    (tester) async {
      await openWithThreeExpenses(tester);
      // No celular não tem lixeira no rodapé; a câmera continua.
      expect(find.byTooltip('Excluir várias'), findsNothing);
      expect(find.byTooltip('Ler nota fiscal (QR Code)'), findsOneWidget);

      await tester.longPress(find.text('Internet'));
      await tester.pumpAndSettle();
      expect(find.text('Excluir (1)'), findsOneWidget);

      await tester.tap(find.text('Luz'));
      await tester.pumpAndSettle();
      await deleteTwoAndCheck(tester);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets('celular: Voltar sai da seleção sem excluir nada', (
    tester,
  ) async {
    await openWithThreeExpenses(tester);
    await tester.longPress(find.text('Academia'));
    await tester.pumpAndSettle();
    expect(find.text('Excluir (1)'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Cancelar'), findsNothing);
    expect(find.text('Internet'), findsOneWidget);
    expect(find.text('Academia'), findsOneWidget);
    expect(find.text('Luz'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}
