import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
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

/// Abre o app num celular de 360 × 780 (ou no tamanho pedido) com uma
/// despesa chamada [name].
Future<SpendleRepository> openApp(
  WidgetTester tester, {
  String name = 'Internet',
  Size size = const Size(360, 780),
}) async {
  tester.view.physicalSize = size * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  final repo = SpendleRepository.memory();
  await repo.expenses.upsert(
    Expense(
      id: '1',
      name: name,
      amountCents: 389990,
      startMonth: YearMonth.now(),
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

/// Roda [body] como no computador (Linux): a janela estreita usa o layout
/// de celular, mas sem a barra de baixo, com edição direto na linha.
Future<void> asDesktop(Future<void> Function() body) async {
  debugDefaultTargetPlatformOverride = TargetPlatform.linux;
  try {
    await body();
  } finally {
    debugDefaultTargetPlatformOverride = null;
  }
}

void main() {
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await initializeDateFormatting('pt_BR');
  });

  testWidgets('renomear abre o item em foco com o fundo desfocado', (
    tester,
  ) async {
    await asDesktop(() async {
      await openApp(tester);
      expect(find.byType(BackdropFilter), findsNothing);

      await tester.tap(find.text('Internet'));
      await tester.pumpAndSettle();
      expect(find.text('Renomear despesa'), findsOneWidget);
      // Um desfoque só, para o fundo inteiro.
      expect(find.byType(BackdropFilter), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextField, 'Internet'),
        '  Internet fibra  ',
      );
      await tester.tap(find.text('Salvar'));
      await tester.pumpAndSettle();

      expect(find.text('Renomear despesa'), findsNothing);
      expect(find.byType(BackdropFilter), findsNothing);
      expect(find.text('Internet fibra'), findsOneWidget);
    });
  });

  testWidgets('cancelar ou deixar o nome vazio não muda nada', (tester) async {
    await asDesktop(() async {
      await openApp(tester);

      await tester.tap(find.text('Internet'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Internet'), '   ');
      await tester.tap(find.text('Salvar'));
      await tester.pumpAndSettle();
      // Nome vazio: Salvar não faz nada, o item continua em foco.
      expect(find.text('Renomear despesa'), findsOneWidget);

      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(find.text('Renomear despesa'), findsNothing);
      expect(find.text('Internet'), findsOneWidget);
    });
  });

  testWidgets('nome comprido aparece inteiro no celular', (tester) async {
    await asDesktop(() async {
      // Nos testes cada letra tem a largura da fonte (fonte de teste), então
      // um nome curto já ocupa duas linhas.
      const name = 'Plano de saúde';
      await openApp(tester, name: name);
      final paragraph = tester.renderObject<RenderParagraph>(find.text(name));
      expect(paragraph.didExceedMaxLines, isFalse);
      // O valor fica na segunda linha da despesa, editável ali mesmo.
      expect(
        find.byWidgetPredicate(
          (w) => w is EditableText && w.controller.text.contains('3.899,90'),
        ),
        findsOneWidget,
      );
    });
  });

  testWidgets('botões têm pelo menos 44 px no celular', (tester) async {
    await openApp(tester);
    for (final tip in [
      'Mês anterior',
      'Próximo mês',
      'Pago',
      'Adicionar despesa',
    ]) {
      final size = tester.getSize(find.byTooltip(tip).first);
      expect(size.width, greaterThanOrEqualTo(44), reason: tip);
      expect(size.height, greaterThanOrEqualTo(44), reason: tip);
    }
    for (final tab in ['Início', 'Compras', 'Vales', 'Planejar', 'Ajustes']) {
      final size = tester.getSize(
        find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.label == tab,
        ),
      );
      expect(size.height, greaterThanOrEqualTo(44), reason: tab);
    }
  });

  testWidgets('no desktop a linha continua do tamanho do protótipo', (
    tester,
  ) async {
    await openApp(tester, size: const Size(1200, 900));
    expect(tester.getSize(find.byTooltip('Excluir').first), const Size(30, 30));
    expect(
      tester.getSize(find.byTooltip('Configurações').first),
      const Size(36, 36),
    );
  });
}
