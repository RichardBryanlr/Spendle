import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spendle/features/scanner/scanner_screen.dart';
import 'package:spendle/ui/theme/spendle_theme.dart';
import 'package:spendle/ui/widgets/glass.dart';
import 'package:spendle/ui/widgets/spendle_widgets.dart';

Future<void> _open(
  WidgetTester tester,
  SpendleColors theme,
  ScanKind kind, {
  VoidCallback? onClose,
  VoidCallback? onTorch,
  VoidCallback? onTypeCode,
}) async {
  tester.view.physicalSize = const Size(390, 844) * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: theme.toThemeData(),
      home: Scaffold(
        body: ScannerOverlay(
          kind: kind,
          onClose: onClose ?? () {},
          onTorch: onTorch ?? () {},
          onTypeCode: onTypeCode ?? () {},
        ),
      ),
    ),
  );
  await tester.pump();
}

Color _materialColorAround(WidgetTester tester, Finder child) => tester
    .widget<Material>(
      find.ancestor(of: child, matching: find.byType(Material)).first,
    )
    .color!;

void main() {
  for (final theme in SpendleColors.all) {
    testWidgets('a câmera segue o tema ${theme.label}', (tester) async {
      await _open(tester, theme, ScanKind.barcode);

      // Fundo do tema em volta da janela de leitura, não preto.
      expect(
        find.descendant(
          of: find.byType(ClipPath),
          matching: find.byType(AmbientBackground),
        ),
        findsOneWidget,
      );

      // Dica no texto do tema, num vidro do tema.
      final hint = tester.widget<Text>(
        find.text('Aponte para o código de barras do produto'),
      );
      expect(
        hint.style!.color,
        SpendleColors.readableOn(theme.text, theme.window),
      );
      expect(
        find.ancestor(
          of: find.text('Aponte para o código de barras do produto'),
          matching: find.byType(Glass),
        ),
        findsOneWidget,
      );

      // Botões de fechar e da lanterna: os botões redondos do tema.
      for (final tip in ['Fechar', 'Lanterna']) {
        final color = _materialColorAround(
          tester,
          find.descendant(
            of: find.byTooltip(tip),
            matching: find.byType(InkWell),
          ),
        );
        expect(color, theme.mainButtons, reason: tip);
      }

      // Digitar o código: a pílula secundária do tema.
      expect(
        find.widgetWithText(PillButton, 'Digitar o código'),
        findsOneWidget,
      );
      expect(
        _materialColorAround(tester, find.text('Digitar o código')),
        theme.fieldFill,
      );

      // A moldura usa a cor forte do tema.
      final frame = tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((p) => p.painter)
          .whereType<CustomPainter>()
          .where((p) => p.runtimeType.toString() == '_FramePainter');
      expect(frame, hasLength(1));
      expect((frame.single as dynamic).color, theme.strong);
    });
  }

  testWidgets('a nota fiscal mostra o recibo e colar o link', (tester) async {
    var closed = 0, torch = 0, typed = 0;
    await _open(
      tester,
      SpendleColors.byId('noturno_lima'),
      ScanKind.receipt,
      onClose: () => closed++,
      onTorch: () => torch++,
      onTypeCode: () => typed++,
    );
    expect(
      find.text('Aponte para o QR Code no rodapé da nota fiscal'),
      findsOneWidget,
    );
    await tester.tap(find.text('Colar o link da nota'));
    await tester.tap(find.byTooltip('Fechar'));
    await tester.tap(find.byTooltip('Lanterna'));
    expect((closed, torch, typed), (1, 1, 1));
  });

  test('a janela de leitura cabe na tela', () {
    const phone = Size(390, 844);
    final barcode = ScannerOverlay.windowFor(ScanKind.barcode, phone);
    expect(barcode.width, lessThanOrEqualTo(phone.width));
    expect(barcode.height, 150);
    final qr = ScannerOverlay.windowFor(ScanKind.receipt, phone);
    expect(qr.width, qr.height);
    expect(qr.height, lessThanOrEqualTo(phone.height * 0.4));
  });
}
