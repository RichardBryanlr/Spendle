import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spendle/app.dart';
import 'package:spendle/core/year_month.dart';
import 'package:spendle/data/models/models.dart';
import 'package:spendle/data/repositories/spendle_repository.dart';
import 'package:spendle/features/expenses/bulk_delete.dart';
import 'package:spendle/state/providers.dart';

void main() {
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await initializeDateFormatting('pt_BR');
  });

  /// Abre o app numa tela de celular com três despesas no mês.
  Future<SpendleRepository> openWithThreeExpenses(WidgetTester tester) async {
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
    return repo;
  }

  Future<Map<String, Expense>> expensesById(SpendleRepository repo) async => {
    for (final e in await repo.expenses.watchAll().first) e.id: e,
  };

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
    'computador: exclui várias pelo lápis do modo de edição, sem câmera',
    (tester) async {
      await openWithThreeExpenses(tester);
      expect(find.byTooltip('Ler nota fiscal (QR Code)'), findsNothing);

      await tester.tap(find.byTooltip('Editar várias'));
      await tester.pumpAndSettle();
      expect(find.text('Excluir'), findsOneWidget); // nada marcado ainda

      await tester.tap(find.text('Internet'));
      await tester.tap(find.text('Luz'));
      await tester.pumpAndSettle();
      await deleteTwoAndCheck(tester);
      expect(find.byTooltip('Editar várias'), findsOneWidget);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  testWidgets(
    'celular: segurar uma despesa entra na seleção já com ela marcada',
    (tester) async {
      await openWithThreeExpenses(tester);
      // No celular não tem o lápis no rodapé; a câmera continua.
      expect(find.byTooltip('Editar várias'), findsNothing);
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

  testWidgets(
    'celular: marca várias como pagas de uma vez e depois desmarca',
    (tester) async {
      final repo = await openWithThreeExpenses(tester);
      final now = YearMonth.now();

      await tester.longPress(find.text('Internet'));
      await tester.pumpAndSettle();
      expect(find.text('Marcar como paga'), findsOneWidget);
      await tester.tap(find.text('Luz'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Marcar como pagas'));
      await tester.pumpAndSettle();

      // Sai do modo de edição; só as duas marcadas ficam pagas neste mês.
      expect(find.text('Cancelar'), findsNothing);
      var byId = await expensesById(repo);
      expect(byId['1']!.isPaidIn(now), isTrue);
      expect(byId['2']!.isPaidIn(now), isFalse);
      expect(byId['3']!.isPaidIn(now), isTrue);
      expect(byId['1']!.isPaidIn(now.next), isFalse);

      // Com as duas já pagas, o mesmo botão desmarca.
      await tester.longPress(find.text('Internet'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Luz'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Marcar como não pagas'));
      await tester.pumpAndSettle();
      byId = await expensesById(repo);
      expect(byId['1']!.isPaidIn(now), isFalse);
      expect(byId['3']!.isPaidIn(now), isFalse);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'celular: renomeia várias de uma vez',
    (tester) async {
      final repo = await openWithThreeExpenses(tester);

      await tester.longPress(find.text('Internet'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Luz'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Renomear'));
      await tester.pumpAndSettle();
      expect(find.text('Renomear 2 despesas'), findsOneWidget);

      await tester.enterText(find.byType(TextField).last, 'Contas da casa');
      await tester.tap(find.text('Salvar'));
      await tester.pumpAndSettle();

      expect(find.text('Cancelar'), findsNothing);
      final byId = await expensesById(repo);
      expect(byId['1']!.name, 'Contas da casa');
      expect(byId['2']!.name, 'Academia');
      expect(byId['3']!.name, 'Contas da casa');
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  group('ações em massa', () {
    const month = YearMonth(2026, 12);

    test('pagar marca só o mês aberto', () async {
      final repo = SpendleRepository.memory();
      final luz = Expense(
        id: 'luz',
        name: 'Luz',
        amountCents: 1000,
        startMonth: const YearMonth(2026, 1),
        paidMonths: {const YearMonth(2026, 11).toKey()},
      );
      const lanche = OneOffExpense(
        id: 'lanche',
        month: month,
        name: 'Lanche',
        amountCents: 500,
      );
      await repo.expenses.upsert(luz);
      await repo.oneOffs.upsert(lanche);

      await setPaidAll(
        repo,
        expenses: [luz],
        oneOffs: [lanche],
        month: month,
        paid: true,
      );
      final saved = (await repo.expenses.watchAll().first).single;
      expect(saved.paidMonths, {'2026-11', '2026-12'});
      expect((await repo.oneOffs.watchAll().first).single.paid, isTrue);

      await setPaidAll(repo, expenses: [saved], month: month, paid: false);
      expect(
        (await repo.expenses.watchAll().first).single.paidMonths,
        {'2026-11'},
      );
    });

    test('renomear dá o mesmo nome a todas', () async {
      final repo = SpendleRepository.memory();
      const a = OneOffExpense(id: 'a', month: month, name: 'x', amountCents: 1);
      const b = OneOffExpense(id: 'b', month: month, name: 'y', amountCents: 2);
      await repo.oneOffs.upsert(a);
      await repo.oneOffs.upsert(b);
      await renameAll(repo, oneOffs: [a, b], name: 'Mercado');
      final names = (await repo.oneOffs.watchAll().first).map((o) => o.name);
      expect(names, ['Mercado', 'Mercado']);
    });

    test('texto do botão de pagar concorda com número e gênero', () {
      expect(
        paidActionLabel(count: 1, feminine: true, unmark: false),
        'Marcar como paga',
      );
      expect(
        paidActionLabel(count: 3, feminine: true, unmark: true),
        'Marcar como não pagas',
      );
      expect(
        paidActionLabel(count: 1, feminine: false, unmark: true),
        'Marcar como não pago',
      );
      expect(
        paidActionLabel(count: 2, feminine: false, unmark: false),
        'Marcar como pagos',
      );
    });
  });
}
