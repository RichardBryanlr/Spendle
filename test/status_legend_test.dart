import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spendle/core/month_summary.dart';
import 'package:spendle/features/home/status_legend.dart';
import 'package:spendle/ui/theme/spendle_theme.dart';
import 'package:spendle/ui/widgets/spendle_widgets.dart';

import 'phone_layout_test.dart' show openApp;

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  return ((la > lb ? la : lb) + 0.05) / ((la > lb ? lb : la) + 0.05);
}

void main() {
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await initializeDateFormatting('pt_BR');
  });

  test('o vermelho do saldo negativo lê bem no fundo rosa', () {
    expect(
      _contrast(SpendleColors.dangerText, SpendleColors.dangerBg),
      greaterThanOrEqualTo(4.5),
    );
  });

  testWidgets('o valor negativo usa o vermelho fechado', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: Center(child: ValuePill(cents: -1000))),
      ),
    );
    final text = tester.widget<Text>(
      find.descendant(of: find.byType(ValuePill), matching: find.byType(Text)),
    );
    expect(text.style?.color, SpendleColors.dangerText);
  });

  testWidgets('a explicação mostra as três cores e destaca a de agora', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: StatusLegend(current: BillStatus.warning),
          ),
        ),
      ),
    );
    expect(find.text('Tudo certo'), findsOneWidget);
    expect(find.text('Atenção'), findsOneWidget);
    expect(find.text('Saldo negativo'), findsOneWidget);
    // "agora" só na linha do status atual.
    expect(find.text('agora'), findsOneWidget);
    final row = find.ancestor(
      of: find.text('agora'),
      matching: find.byType(Semantics),
    );
    expect(
      find.descendant(of: row.first, matching: find.text('Atenção')),
      findsOneWidget,
    );
  });

  testWidgets('tocar na pílula da Fatura abre a explicação', (tester) async {
    // Sem salário e com uma despesa: o saldo fica negativo (vermelho).
    await openApp(tester);
    final fatura = find.ancestor(
      of: find.text('Fatura'),
      matching: find.byType(Labeled),
    );
    await tester.tap(
      find.descendant(of: fatura.first, matching: find.byType(ValuePill)),
    );
    await tester.pumpAndSettle();
    expect(find.text('O que a cor da bolinha quer dizer'), findsOneWidget);
    final current = find.ancestor(
      of: find.text('agora'),
      matching: find.byType(Semantics),
    );
    expect(
      find.descendant(of: current.first, matching: find.text('Saldo negativo')),
      findsOneWidget,
    );
    await tester.tap(find.text('Entendi'));
    await tester.pumpAndSettle();
    expect(find.text('O que a cor da bolinha quer dizer'), findsNothing);
  });
}
