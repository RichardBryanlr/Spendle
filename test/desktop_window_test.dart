import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spendle/ui/platform/desktop_window.dart';
import 'package:spendle/ui/theme/spendle_theme.dart';
import 'package:spendle/ui/widgets/desktop_title_bar.dart';
import 'package:spendle/ui/widgets/glass.dart';
import 'package:spendle/ui/widgets/spendle_widgets.dart';
import 'package:spendle/ui/widgets/window_header.dart';

Widget _app(Widget child) => MaterialApp(
  theme: SpendleColors.byId('default').toThemeData(),
  home: Scaffold(body: child),
);

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  final calls = <String>[];
  setUp(() {
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(windowChannel, (call) async {
          calls.add(call.method);
          return null;
        });
  });
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(windowChannel, null);
  });

  Widget header() => _app(const WindowHeader(center: Text('Dezembro')));
  Widget titleBar() => _app(const Column(children: [DesktopTitleBar()]));

  testWidgets(
    'no Windows a barra de cima arrasta, minimiza, maximiza e fecha',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      await tester.pumpWidget(titleBar());

      await tester.drag(find.text('Spendle'), const Offset(60, 30));
      await tester.pump();
      expect(calls, ['startDrag']);

      await tester.tap(find.byTooltip('Minimizar'));
      await tester.tap(find.byTooltip('Maximizar'));
      await tester.tap(find.byTooltip('Fechar'));
      await tester.pump();
      expect(calls, ['startDrag', 'minimize', 'toggleMaximize', 'close']);

      // Dois cliques na barra também maximizam.
      calls.clear();
      await tester.tap(find.text('Spendle'));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.text('Spendle'));
      await tester.pumpAndSettle();
      expect(calls, ['toggleMaximize']);

      // O Windows avisa que maximizou: o botão vira Restaurar.
      desktopWindowMaximized.value = true;
      await tester.pump();
      expect(find.byTooltip('Restaurar'), findsOneWidget);
      expect(find.byTooltip('Maximizar'), findsNothing);
      desktopWindowMaximized.value = false;
      debugDefaultTargetPlatformOverride = null;
    },
  );

  testWidgets('no Windows o cabeçalho do mês não traz os botões da janela', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    await tester.pumpWidget(header());
    expect(find.byTooltip('Minimizar'), findsNothing);
    expect(find.byTooltip('Fechar'), findsNothing);
    // Arrastar sobre o mês não move a janela (troca o mês).
    await tester.drag(find.text('Dezembro'), const Offset(60, 30));
    await tester.pump();
    expect(calls, isEmpty);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('fora do Windows não há barra de cima nem arrastar', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await tester.pumpWidget(titleBar());
    expect(find.text('Spendle'), findsNothing);
    await tester.pumpWidget(header());
    await tester.drag(find.text('Dezembro'), const Offset(60, 30));
    await tester.pump();
    expect(find.byTooltip('Minimizar'), findsNothing);
    expect(calls, isEmpty);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('na janela do Windows o vidro acompanha os cantos redondos', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(480, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    Future<double> radius(TargetPlatform platform) async {
      debugDefaultTargetPlatformOverride = platform;
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        _app(const SpendleFrame(child: SizedBox.expand())),
      );
      final glass = tester.widget<Glass>(find.byType(Glass).first);
      debugDefaultTargetPlatformOverride = null;
      return glass.radius;
    }

    expect(await radius(TargetPlatform.windows), 24);
    expect(await radius(TargetPlatform.linux), 0);
  });
}
