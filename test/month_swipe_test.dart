import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spendle/core/year_month.dart';
import 'package:spendle/state/providers.dart';
import 'package:spendle/ui/widgets/spendle_widgets.dart';

Widget _host(ProviderContainer container) => UncontrolledProviderScope(
  container: container,
  child: MaterialApp(
    home: Scaffold(
      body: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 360,
          height: 500,
          child: MonthSwipe(
            child: Consumer(
              builder: (context, ref, _) => MonthSlide(
                peek: true,
                child: Center(
                  child: Text('mes-${ref.watch(selectedMonthProvider).month}'),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  ),
);

/// Quanto o conteúdo do mês está deslocado para o lado agora.
double _shift(WidgetTester tester) => tester
    .widget<Transform>(
      find
          .descendant(
            of: find.byType(MonthSlide),
            matching: find.byType(Transform),
          )
          .first,
    )
    .transform
    .getTranslation()
    .x;

String _peekLabel(YearMonth m) {
  final s = m.longLabel();
  return s[0].toUpperCase() + s.substring(1);
}

/// Arrasta devagar (sem "arremesso") e segura antes de soltar.
Future<TestGesture> _slowDrag(WidgetTester tester, double dx) async {
  final g = await tester.startGesture(const Offset(180, 250));
  const steps = 12;
  for (var i = 0; i < steps; i++) {
    await g.moveBy(Offset(dx / steps, 0));
    await tester.pump(const Duration(milliseconds: 16));
  }
  // Parado um tempo: soltar agora não conta como arrasto rápido.
  await tester.pump(const Duration(milliseconds: 300));
  return g;
}

void main() {
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await initializeDateFormatting('pt_BR');
  });

  late ProviderContainer container;
  setUp(() => container = ProviderContainer());
  tearDown(() => container.dispose());

  YearMonth month() => container.read(selectedMonthProvider);

  testWidgets('o mês acompanha o dedo e mostra para onde vai', (tester) async {
    await tester.pumpWidget(_host(container));
    final start = month();
    final g = await _slowDrag(tester, -60);
    expect(_shift(tester), closeTo(-60, 1));
    expect(find.text(_peekLabel(start.next)), findsOneWidget);
    // Soltou antes do ponto: volta para o lugar e o mês não muda.
    await g.up();
    await tester.pumpAndSettle();
    expect(month(), start);
    expect(_shift(tester), 0);
    expect(find.text(_peekLabel(start.next)), findsNothing);
  });

  testWidgets('arrastar além do ponto troca para o próximo mês', (
    tester,
  ) async {
    await tester.pumpWidget(_host(container));
    final start = month();
    final g = await _slowDrag(tester, -140);
    await g.up();
    // O mês atual sai pela esquerda antes de trocar.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(_shift(tester), lessThan(-140));
    await tester.pumpAndSettle();
    expect(month(), start.next);
    expect(find.text('mes-${start.next.month}'), findsOneWidget);
    expect(_shift(tester), 0);
  });

  testWidgets('arrastar para a direita volta um mês', (tester) async {
    await tester.pumpWidget(_host(container));
    final start = month();
    final g = await _slowDrag(tester, 140);
    expect(find.text(_peekLabel(start.previous)), findsOneWidget);
    await g.up();
    await tester.pumpAndSettle();
    expect(month(), start.previous);
  });

  testWidgets('um arrasto rápido e curto também troca', (tester) async {
    await tester.pumpWidget(_host(container));
    final start = month();
    await tester.fling(find.byType(MonthSlide), const Offset(-50, 0), 800);
    await tester.pumpAndSettle();
    expect(month(), start.next);
  });

  testWidgets('pelas setas o mês novo entra pelo lado', (tester) async {
    await tester.pumpWidget(_host(container));
    container.read(selectedMonthProvider.notifier).next();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    // Vem da direita...
    expect(_shift(tester), greaterThan(0));
    await tester.pumpAndSettle();
    expect(_shift(tester), 0);
    container.read(selectedMonthProvider.notifier).previous();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    // ...e voltando, da esquerda.
    expect(_shift(tester), lessThan(0));
    await tester.pumpAndSettle();
  });

  testWidgets('no computador o mouse não troca o mês, a tela de toque sim', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      await tester.pumpWidget(_host(container));
      final start = month();
      await tester.dragFrom(
        const Offset(180, 250),
        const Offset(-200, 0),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect(month(), start);
      await tester.dragFrom(
        const Offset(180, 250),
        const Offset(-200, 0),
        kind: PointerDeviceKind.touch,
      );
      await tester.pumpAndSettle();
      expect(month(), start.next);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
