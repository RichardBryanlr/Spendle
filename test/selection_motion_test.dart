import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spendle/features/expenses/bulk_delete.dart';
import 'package:spendle/ui/widgets/glass.dart';
import 'package:spendle/ui/widgets/spendle_widgets.dart';

Widget _host(Widget child) => MaterialApp(
  home: Scaffold(body: SizedBox(width: 360, child: child)),
);

double _checkWidth(WidgetTester tester) => tester
    .getSize(
      find.ancestor(
        of: find.byType(RoundCheck),
        matching: find.byType(ClipRect),
      ),
    )
    .width;

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('a bolinha de marcar entra crescendo no modo de exclusão', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        SelectableRow(
          name: 'Luz',
          amountCents: 1000,
          selected: false,
          onToggle: () {},
        ),
      ),
    );
    expect(_checkWidth(tester), 0);
    await tester.pump(const Duration(milliseconds: 150));
    final mid = _checkWidth(tester);
    expect(mid, greaterThan(0));
    await tester.pumpAndSettle();
    expect(_checkWidth(tester), greaterThanOrEqualTo(mid));
  });

  testWidgets('o rodapé novo entra animado', (tester) async {
    Widget footer(bool selecting) => _host(
      SwapIn(
        swapKey: selecting,
        child: Text(selecting ? 'Excluir' : 'Fatura'),
      ),
    );
    await tester.pumpWidget(footer(false));
    await tester.pumpWidget(footer(true));
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.text('Fatura'), findsOneWidget);
    expect(find.text('Excluir'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('Fatura'), findsNothing);
  });

  testWidgets('o fundo e o vidro não têm mais textura granulada', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        const SizedBox(
          height: 400,
          child: Stack(
            children: [
              AmbientBackground(),
              Glass(child: SizedBox.expand()),
            ],
          ),
        ),
      ),
    );
    final images = tester
        .widgetList<DecoratedBox>(find.byType(DecoratedBox))
        .map((b) => b.decoration)
        .whereType<BoxDecoration>()
        .where((d) => d.image != null);
    expect(images, isEmpty);
  });
}
