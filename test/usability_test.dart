import 'package:flutter/services.dart';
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
import 'package:spendle/state/providers.dart';
import 'package:spendle/ui/widgets/spendle_widgets.dart';

/// Celular de 390 × 844 (ou o tamanho pedido) com uma despesa paga e uma
/// não paga.
Future<SpendleRepository> openPhone(
  WidgetTester tester, {
  Size size = const Size(390, 844),
}) async {
  tester.view.physicalSize = size * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  final repo = SpendleRepository.memory();
  final now = YearMonth.now();
  await repo.expenses.upsert(
    Expense(id: '1', name: 'Internet', amountCents: 11000, startMonth: now),
  );
  await repo.expenses.upsert(
    Expense(
      id: '2',
      name: 'Aluguel',
      amountCents: 150000,
      startMonth: now,
      paidMonths: {now.toKey()},
    ),
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [repositoryProvider.overrideWithValue(repo)],
      child: const SpendleApp(),
    ),
  );
  await tester.pumpAndSettle();
  return repo;
}

/// Tablet Android: mantém o layout de janela, com edição direto na linha.
const tablet = Size(1024, 768);

EditableText moneyField(WidgetTester tester, String text) =>
    tester.widget<EditableText>(
      find.byWidgetPredicate(
        (w) => w is EditableText && w.controller.text == text,
      ),
    );

void main() {
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await initializeDateFormatting('pt_BR');
  });

  testWidgets('despesa paga fica apagada, mas o círculo continua normal', (
    tester,
  ) async {
    await openPhone(tester);
    double opacityAbove(Finder f) => tester
        .widgetList<Opacity>(
          find.ancestor(of: f, matching: find.byType(Opacity)),
        )
        .fold(1.0, (o, w) => o * w.opacity);

    expect(opacityAbove(find.text('Aluguel')), doneOpacity);
    expect(opacityAbove(find.text('Internet')), 1.0);
    // O círculo de pago da despesa paga não é apagado: dá para desmarcar.
    final checks = find.byTooltip('Pago');
    for (final e in checks.evaluate()) {
      expect(opacityAbove(find.byWidget(e.widget)), 1.0);
    }
  });

  testWidgets('tocar fora do valor termina a edição e tira o cursor', (
    tester,
  ) async {
    await openPhone(tester, size: tablet);
    await tester.tap(find.text(formatCents(11000)));
    await tester.pump();
    expect(moneyField(tester, formatCents(11000)).focusNode.hasFocus, isTrue);
    // O cursor vai para o fim do valor, onde os dígitos entram.
    expect(
      moneyField(tester, formatCents(11000)).controller.selection,
      TextSelection.collapsed(offset: formatCents(11000).length),
    );

    await tester.tap(find.text('Fatura'));
    await tester.pumpAndSettle();
    expect(moneyField(tester, formatCents(11000)).focusNode.hasFocus, isFalse);
  });

  testWidgets('fechar o teclado termina a edição do valor', (tester) async {
    await openPhone(tester, size: tablet);
    await tester.tap(find.text(formatCents(11000)));
    tester.view.viewInsets = const FakeViewPadding(bottom: 600);
    await tester.pump();
    expect(moneyField(tester, formatCents(11000)).focusNode.hasFocus, isTrue);

    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pumpAndSettle();
    expect(moneyField(tester, formatCents(11000)).focusNode.hasFocus, isFalse);
  });

  testWidgets('botão Excluir da seleção tem texto branco no vermelho', (
    tester,
  ) async {
    await openPhone(tester);
    await tester.longPress(find.text('Internet'));
    await tester.pumpAndSettle();
    final text = tester.widget<Text>(find.text('Excluir (1)'));
    expect(text.style?.color, Colors.white);
  });

  testWidgets('mês atual em destaque; vibra ao voltar para ele', (
    tester,
  ) async {
    final haptics = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') haptics.add('$call');
        return null;
      },
    );
    await openPhone(tester);
    final now = YearMonth.now();
    FontWeight? weightOf(YearMonth m) =>
        tester.widget<Text>(find.text(m.shortLabel()).last).style?.fontWeight;
    expect(weightOf(now), FontWeight.bold);

    await tester.tap(find.byTooltip('Próximo mês'));
    await tester.pumpAndSettle();
    expect(weightOf(now.next), FontWeight.normal);
    expect(haptics, isEmpty);

    await tester.tap(find.byTooltip('Mês anterior'));
    await tester.pumpAndSettle();
    expect(haptics, hasLength(1));
  });

  testWidgets('arrastar sobre o mês do topo troca o mês', (tester) async {
    await openPhone(tester);
    final now = YearMonth.now();
    await tester.fling(find.text(now.shortLabel()), const Offset(-200, 0), 800);
    await tester.pumpAndSettle();
    expect(find.text(now.next.shortLabel()), findsOneWidget);

    await tester.fling(
      find.text(now.next.shortLabel()),
      const Offset(200, 0),
      800,
    );
    await tester.pumpAndSettle();
    await tester.fling(find.text(now.shortLabel()), const Offset(200, 0), 800);
    await tester.pumpAndSettle();
    expect(find.text(now.previous.shortLabel()), findsOneWidget);
  });

  testWidgets('menu de parcelas fica acima do teclado', (tester) async {
    await openPhone(tester);
    // No celular: tocar na linha abre o painel da despesa, e dali o de
    // cartão e parcelas.
    await tester.tap(find.text('Internet'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Cartão e parcelas'));
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 300 * 2);
    await tester.pumpAndSettle();
    // A tela tem 844 de altura e o teclado, 300: o OK fica acima de 544.
    final ok = tester.getRect(find.text('OK'));
    expect(ok.bottom, lessThan(844 - 300));
  });
}
