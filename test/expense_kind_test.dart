import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:spendle/core/expense_kind.dart';
import 'package:spendle/core/money.dart';

import 'mobile_shell_test.dart' show field;
import 'usability_test.dart' show openPhone;

void main() {
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await initializeDateFormatting('pt_BR');
  });

  group('onde lançar pelo nome', () {
    const monthly = ExpenseKind.monthly;
    const oneOff = ExpenseKind.oneOff;

    test('faculdade nas mensais: confirma e lembra do FIES', () {
      final h = kindHintFor('Faculdade', monthly)!;
      expect(h.text, contains('Mensalidade fica aqui'));
      expect(h.goTo, ExpenseKind.financing);
      // Casa ou empresa não tem financiamentos: só confirma.
      final house = kindHintFor(
        'Mensalidade da faculdade',
        monthly,
        financingAvailable: false,
      )!;
      expect(house.goTo, isNull);
    });

    test('faculdade e contas fixas nos avulsos: sugere despesa mensal', () {
      for (final name in [
        'Faculdade',
        'Pós-graduação',
        'Aluguel',
        'Academia',
      ]) {
        expect(kindHintFor(name, oneOff)?.goTo, monthly, reason: name);
      }
      // Pago uma vez só: fica nos avulsos.
      expect(kindHintFor('Matrícula da faculdade', oneOff), isNull);
      expect(kindHintFor('Livro do curso', oneOff), isNull);
    });

    test('empréstimo e financiamento: sugere Financiamentos', () {
      for (final name in [
        'Empréstimo',
        'Financiamento do carro',
        'Carro financiado',
        'FIES',
        'Crédito estudantil',
      ]) {
        expect(
          kindHintFor(name, monthly)?.goTo,
          ExpenseKind.financing,
          reason: name,
        );
        expect(
          kindHintFor(name, oneOff)?.goTo,
          ExpenseKind.financing,
          reason: name,
        );
      }
      expect(
        kindHintFor('Empréstimo', monthly, financingAvailable: false),
        isNull,
      );
    });

    test('sem dica para o resto', () {
      expect(kindHintFor('', monthly), isNull);
      expect(kindHintFor('Internet', monthly), isNull);
      expect(kindHintFor('Mercado', oneOff), isNull);
      expect(kindHintFor('Mercado', monthly), isNull);
      expect(kindHintFor('Lanche', oneOff), isNull);
      // "seguro" não casa no meio de outra palavra.
      expect(kindHintFor('Segurança', oneOff), isNull);
    });
  });

  testWidgets('faculdade lançada nos avulsos vai para as despesas mensais', (
    tester,
  ) async {
    final repo = await openPhone(tester);
    await tester.tap(find.text('Gastos Avulsos'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Adicionar gasto avulso'));
    await tester.pumpAndSettle();
    expect(find.text('Novo gasto avulso'), findsOneWidget);

    await tester.enterText(field('Ex.: Cinema'), 'Faculdade');
    await tester.pumpAndSettle();
    expect(find.textContaining('Se repete todo mês?'), findsOneWidget);
    await tester.tap(find.text('Mudar para despesa mensal'));
    await tester.pumpAndSettle();
    expect(find.text('Nova despesa mensal'), findsOneWidget);
    expect(find.text('Parcelas'), findsOneWidget);
    // Agora no lugar certo: a dica confirma e lembra do FIES.
    expect(find.textContaining('Mensalidade fica aqui'), findsOneWidget);

    await tester.enterText(field(formatCents(0)), '${formatCents(0)}120000');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Adicionar'));
    await tester.pumpAndSettle();

    final added = (await repo.expenses.watchAll().first).firstWhere(
      (e) => e.name == 'Faculdade',
    );
    expect(added.amountCents, 120000);
    expect(await repo.oneOffs.watchAll().first, isEmpty);
    // A lista mostra a aba onde o gasto ficou.
    expect(find.text('Faculdade'), findsOneWidget);
  });

  testWidgets('empréstimo nas mensais abre o financiamento com o nome', (
    tester,
  ) async {
    await openPhone(tester);
    await tester.tap(find.byTooltip('Adicionar despesa'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Ex.: Internet'), 'Empréstimo do banco');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cadastrar como financiamento'));
    await tester.pumpAndSettle();
    expect(find.text('Novo financiamento'), findsOneWidget);
    expect(field('Empréstimo do banco'), findsOneWidget);
  });

  testWidgets('o (i) do painel explica onde lançar cada tipo', (tester) async {
    await openPhone(tester);
    await tester.tap(find.byTooltip('Adicionar despesa'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('O que é isso?'));
    await tester.pumpAndSettle();
    expect(find.text('Onde lançar?'), findsOneWidget);
    expect(find.textContaining('Na dúvida'), findsOneWidget);
  });
}
