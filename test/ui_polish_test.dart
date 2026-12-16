import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:spendle/app.dart';
import 'package:spendle/core/money.dart';
import 'package:spendle/features/settings/settings_screen.dart';
import 'package:spendle/ui/theme/spendle_theme.dart';
import 'package:spendle/ui/widgets/glass.dart';
import 'package:spendle/ui/widgets/spendle_widgets.dart';

import 'usability_test.dart' show openPhone;

void main() {
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await initializeDateFormatting('pt_BR');
  });

  testWidgets(
    'o painel flutua acima do teclado e a tela de baixo fica parada',
    (tester) async {
      await openPhone(tester);
      await tester.tap(find.text('Internet'));
      await tester.pumpAndSettle();
      expect(SheetHost.openSheets.value, 1);

      // Teclado de 300 px lógicos aparece.
      tester.view.viewInsets = const FakeViewPadding(bottom: 600);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();

      // A tela por baixo não vê o teclado (não se refaz a cada quadro).
      final below = tester.element(find.text('Aluguel', skipOffstage: false));
      expect(MediaQuery.viewInsetsOf(below).bottom, 0);

      // O cartão fica com uma margem acima do teclado, sem encostar.
      final keyboardTop = 844 - 300.0;
      final card = tester.getRect(
        find
            .ancestor(of: find.text('Nome'), matching: find.byType(Glass))
            .first,
      );
      expect(card.bottom, lessThanOrEqualTo(keyboardTop - 12));
      expect(card.left, greaterThanOrEqualTo(12));
      expect(card.right, lessThanOrEqualTo(390 - 12));

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(SheetHost.openSheets.value, 0);
    },
  );

  testWidgets(
    'o painel fica parado ao passar de um campo de texto para uma escolha',
    (tester) async {
      await openPhone(tester);
      await tester.tap(find.text('Internet'));
      await tester.pumpAndSettle();
      addTearDown(tester.view.resetViewInsets);
      Rect card() => tester.getRect(
        find
            .ancestor(of: find.text('Nome'), matching: find.byType(Glass))
            .first,
      );
      final closed = card();

      // Toca no nome: o teclado abre e o painel sobe junto.
      await tester.tap(find.byType(TextField).first);
      tester.view.viewInsets = const FakeViewPadding(bottom: 600);
      await tester.pumpAndSettle();
      final open = card();
      expect(open.bottom, lessThan(closed.bottom - 200));

      // Passa para uma escolha (lista, outro painel): o campo perde o foco
      // e o teclado fecha. O painel fica onde está.
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.pumpAndSettle();
      expect(card(), open);

      // Volta a um campo de texto: o teclado abre de novo, nada se mexe.
      await tester.tap(find.byType(TextField).first);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pump();
      tester.view.viewInsets = const FakeViewPadding(bottom: 600);
      await tester.pumpAndSettle();
      expect(card(), open);

      // Fechar o teclado de propósito (Voltar), com o campo em foco: aí o
      // painel desce.
      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.pump();
      expect(card(), open);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(card(), closed);
    },
  );

  testWidgets('fechar o painel do salário não usa o campo já descartado', (
    tester,
  ) async {
    await openPhone(tester);
    await tester.tap(find.byTooltip('Editar salário'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField).last,
      '${formatCents(0)}800000',
    );
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text(formatCents(800000)), findsWidgets);
  });

  testWidgets('o painel da despesa tem os rótulos em destaque', (tester) async {
    await openPhone(tester);
    await tester.tap(find.text('Internet'));
    await tester.pumpAndSettle();
    for (final label in ['Nome', 'Valor']) {
      final f = find.descendant(
        of: find.byType(FieldLabel),
        matching: find.text(label),
      );
      expect(f, findsOneWidget);
      final text = tester.widget<Text>(f);
      final c = SpendleColors.of(tester.element(f));
      expect(text.style?.color, c.labelColor);
    }
    expect(find.text('Em aberto'), findsOneWidget);
  });

  testWidgets('as pílulas de Saldo têm borda', (tester) async {
    Future<ShapeBorder?> shapeOf(int cents) async {
      await tester.pumpWidget(
        BareApp(
          home: Scaffold(
            body: Center(child: ValuePill(cents: cents, accent: true)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return tester
          .widget<Material>(
            find
                .descendant(
                  of: find.byType(ValuePill),
                  matching: find.byType(Material),
                )
                .first,
          )
          .shape;
    }

    final positive = await shapeOf(5000) as StadiumBorder;
    expect(positive.side.style, BorderStyle.solid);
    expect(positive.side.width, greaterThan(0));
    // A negativa ganha um contorno no vermelho do status, para o fundo rosa
    // não parecer apagado nos temas claros.
    final negative = await shapeOf(-5000) as StadiumBorder;
    expect(negative.side.width, greaterThan(0));
    expect(
      negative.side.color.withValues(alpha: 1),
      SpendleColors.danger.withValues(alpha: 1),
    );
  });

  test('versão com o número do build', () {
    expect(formatAppVersion('1.0.0', '19'), 'Versão 1.0.0 · build 19');
    expect(formatAppVersion('1.0.0', ''), 'Versão 1.0.0');
  });

  testWidgets('Ajustes mostra a versão instalada', (tester) async {
    PackageInfo.setMockInitialValues(
      appName: 'Spendle',
      packageName: 'app.spendle',
      version: '1.0.0',
      buildNumber: '19',
      buildSignature: '',
    );
    await openPhone(tester);
    await tester.tap(find.text('Ajustes'));
    await tester.pumpAndSettle();
    // Idioma e Moeda entraram na lista; a versão fica mais abaixo.
    await tester.scrollUntilVisible(
      find.text('Versão 1.0.0 · build 19'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Versão 1.0.0 · build 19'), findsOneWidget);
  });
}
