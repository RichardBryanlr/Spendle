import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spendle/core/money.dart';

import 'usability_test.dart' show openPhone;

/// Campo de texto pelo texto ou pela dica; o último é o do painel aberto.
Finder field(String hintOrText) => find.byWidgetPredicate(
  (w) =>
      w is TextField &&
      (w.decoration?.hintText == hintOrText ||
          w.controller?.text == hintOrText),
);

void main() {
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await initializeDateFormatting('pt_BR');
  });

  testWidgets('barra de baixo troca de tela e voltar leva ao início', (
    tester,
  ) async {
    await openPhone(tester);
    // Sem os botões redondos do topo da janela.
    expect(find.byTooltip('Configurações'), findsNothing);
    expect(find.byTooltip('Compras e vales'), findsNothing);

    await tester.tap(find.text('Compras'));
    await tester.pumpAndSettle();
    expect(find.text('Lista de compras'), findsOneWidget);

    // Gesto de voltar do sistema: volta para o início, não fecha o app.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Internet'), findsOneWidget);
    expect(find.text('Lista de compras'), findsNothing);
  });

  testWidgets('o + abre um painel e adiciona a despesa preenchida', (
    tester,
  ) async {
    final repo = await openPhone(tester);
    await tester.tap(find.byTooltip('Adicionar despesa'));
    await tester.pumpAndSettle();
    expect(find.text('Nova despesa mensal'), findsOneWidget);

    await tester.enterText(field('Ex.: Internet'), 'Academia');
    await tester.enterText(field(formatCents(0)), '${formatCents(0)}9990');
    await tester.enterText(field('1'), '3');
    await tester.pumpAndSettle();
    expect(find.textContaining('1ª parcela'), findsOneWidget);
    await tester.tap(find.text('Adicionar'));
    await tester.pumpAndSettle();

    final all = await repo.expenses.watchAll().first;
    final added = all.firstWhere((e) => e.name == 'Academia');
    expect(added.amountCents, 9990);
    expect(added.installments, 3);
    // Nenhuma linha em branco "Despesa R$ 0,00".
    expect(all.where((e) => e.amountCents == 0), isEmpty);
  });

  testWidgets('tocar na linha abre o painel para editar e excluir', (
    tester,
  ) async {
    final repo = await openPhone(tester);
    // Engrenagem e lixeira saem da linha no celular.
    expect(find.byTooltip('Cartão e parcelas'), findsNothing);
    expect(find.byTooltip('Excluir'), findsNothing);

    await tester.tap(find.text('Internet'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Internet'), 'Internet fibra');
    // Como quem seleciona o valor todo e digita outro por cima.
    final valueField = field(formatCents(11000));
    await tester.showKeyboard(valueField);
    final controller = tester.widget<TextField>(valueField).controller!;
    controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: controller.text.length,
    );
    await tester.pump();
    tester.testTextInput.enterText(formatCents(12000));
    await tester.pump();
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();
    final e = (await repo.expenses.watchAll().first).firstWhere(
      (e) => e.id == '1',
    );
    expect(e.name, 'Internet fibra');
    expect(e.amountCents, 12000);

    await tester.tap(find.text('Internet fibra'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Excluir despesa'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Deseja realmente excluir'), findsOneWidget);
    await tester.tap(find.text('Excluir').last);
    await tester.pumpAndSettle();
    expect(find.text('Internet fibra'), findsNothing);
    expect(
      (await repo.expenses.watchAll().first).where((e) => e.id == '1'),
      isEmpty,
    );
  });

  testWidgets('vales: a tela mostra a lista e o + abre o formulário', (
    tester,
  ) async {
    final repo = await openPhone(tester);
    await tester.tap(find.text('Vales'));
    await tester.pumpAndSettle();
    expect(field('Nome'), findsNothing);

    await tester.tap(find.byTooltip('Adicionar gasto'));
    await tester.pumpAndSettle();
    expect(find.text('Novo gasto com vale'), findsOneWidget);
    await tester.enterText(field('Nome'), 'Feira');
    await tester.enterText(field(formatCents(0)), '${formatCents(0)}4550');
    await tester.enterText(field('Tipo *'), 'Mercado');
    await tester.tap(find.text('Adicionar'));
    await tester.pumpAndSettle();

    expect(find.text('Novo gasto com vale'), findsNothing);
    final all = await repo.voucherExpenses.watchAll().first;
    expect(all.single.name, 'Feira');
    expect(all.single.amountCents, 4550);
  });

  testWidgets('compras: o + abre um painel com nome, preço e quantidade', (
    tester,
  ) async {
    final repo = await openPhone(tester);
    await tester.tap(find.text('Compras'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Adicionar item'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Ex.: Arroz'), 'Café');
    await tester.enterText(field('1'), '2');
    await tester.tap(find.text('Adicionar'));
    await tester.pumpAndSettle();

    final all = await repo.shoppingItems.watchAll().first;
    expect(all.single.name, 'Café');
    expect(all.single.quantity, 2);
  });
}
