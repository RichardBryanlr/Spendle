import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spendle/ui/platform/desktop_window.dart';
import 'package:spendle/ui/theme/spendle_theme.dart';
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

  testWidgets('no Windows o cabeçalho arrasta, minimiza e fecha a janela', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    await tester.pumpWidget(header());

    await tester.drag(find.text('Dezembro'), const Offset(60, 30));
    await tester.pump();
    expect(calls, ['startDrag']);

    await tester.tap(find.byTooltip('Minimizar'));
    await tester.tap(find.byTooltip('Fechar'));
    await tester.pump();
    expect(calls, ['startDrag', 'minimize', 'close']);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('fora do Windows não há minimizar nem arrastar', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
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
