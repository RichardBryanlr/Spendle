import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendle/data/models/models.dart';
import 'package:spendle/core/money.dart';
import 'package:spendle/features/cards/card_editor.dart'
    show CustomColorDot, CustomColorPicker, cardTones, colorContrast;
import 'package:spendle/features/vouchers/voucher_card.dart';
import 'package:spendle/features/vouchers/voucher_uses.dart';

import 'usability_test.dart' show openPhone;

void main() {
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await initializeDateFormatting('pt_BR');
  });
  setUp(
    () => SharedPreferences.setMockInitialValues({
      'tutorial.welcome_seen': true,
      'tutorial.about_you_seen': true,
      'tutorial.intros_seen': [
        'home',
        'shopping',
        'vouchers',
        'settings',
        'plan',
        'goals',
        'households',
        'financing',
        'cards',
        'billImport',
      ],
    }),
  );

  Future<void> tapSlider(WidgetTester tester, String label, double at) async {
    final slider = find.descendant(
      of: find.byType(CustomColorPicker),
      matching: find.bySemanticsLabel(label),
    );
    await tester.ensureVisible(slider);
    await tester.pumpAndSettle();
    final r = tester.getRect(slider);
    await tester.tapAt(Offset(r.left + r.width * at, r.center.dy));
    await tester.pumpAndSettle();
  }

  testWidgets('dá para escolher um laranja vivo, com letra branca', (
    tester,
  ) async {
    final repo = await openPhone(tester);
    await repo.vouchers.upsert(
      const Voucher(
        id: 'va',
        name: 'Multi',
        amountCents: 80000,
        color: 0xFF1C1C1E,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Vales'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('vale-cartao-va')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('vale-cores')));
    await tester.pumpAndSettle();
    final dot = find.descendant(
      of: find.byKey(const ValueKey('vale-cor')),
      matching: find.byType(CustomColorDot),
    );
    await tester.ensureVisible(dot);
    await tester.tap(dot);
    await tester.pumpAndSettle();

    // Laranja (30 graus), no meio do claro e escuro, e bem viva.
    await tapSlider(tester, 'Cor', 30 / 360);
    await tapSlider(tester, 'Claro ou escuro', 0.5);
    await tapSlider(tester, 'Apagada ou viva', 0.999);

    await tester.tap(find.text('Salvar').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();

    final saved = (await repo.vouchers.watchAll().first).single;
    final hsl = HSLColor.fromColor(Color(saved.color!));
    expect(hsl.hue, closeTo(30, 3));
    expect(hsl.saturation, greaterThan(0.95));
    expect(hsl.lightness, closeTo(0.5, 0.03));

    // Num laranja vivo o nome do vale fica branco.
    final name = tester.widget<Text>(
      find.descendant(
        of: find.byKey(const ValueKey('vale-cartao-va')),
        matching: find.text('Multi'),
      ),
    );
    expect(name.style!.color, const Color(0xFFFFFFFF));
  });

  testWidgets('a barra de viva ou apagada também apaga a cor', (tester) async {
    Color? picked;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 300,
            child: CustomColorPicker(
              color: const Color(0xFFFF8000),
              onChanged: (c) => picked = c,
            ),
          ),
        ),
      ),
    );
    await tapSlider(tester, 'Apagada ou viva', 0.001);
    final hsl = HSLColor.fromColor(picked!);
    expect(hsl.saturation, lessThan(0.05));
    expect(hsl.lightness, closeTo(0.5, 0.02));
  });

  test('letra escura só em cartões claros de verdade, branca nos outros', () {
    const white = Color(0xFFFFFFFF);
    const dark = Color(0xFF1B1B1B);
    for (final (base, text) in const [
      (Color(0xFFFF8000), white), // laranja vivo
      (Color(0xFFEF7F1A), white), // laranja das cores prontas
      (Color(0xFFFF0000), white), // vermelho
      (Color(0xFF0080FF), white), // azul
      (Color(0xFF1C1C1E), white), // preto
      (Color(0xFFFFD400), dark), // amarelo
      (Color(0xFFC6F432), dark), // verde-limão
      (Color(0xFFE8A0BF), dark), // rosa claro
    ]) {
      expect(cardTones(base).text, text, reason: '$base');
    }
    // Com letra escura o canto escuro do cartão continua claro o bastante.
    final y = cardTones(const Color(0xFFFFD400));
    expect(colorContrast(y.text, y.darker), greaterThanOrEqualTo(7));
  });

  testWidgets('o valor não passa por cima de para que o vale serve', (
    tester,
  ) async {
    const v = Voucher(
      id: 'v',
      name: 'Vale alimentação',
      amountCents: 12345678,
      uses: ['Mercado', 'Gasolina', 'Restaurante', 'Farmácia'],
      color: 0xFFFF8000,
    );
    for (final accent in [null, 0xFF1F3A5F]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: VoucherCardFace(
              voucher: v,
              index: 0,
              spentCents: 0,
              accentColor: accent,
              useAccent: accent != null,
            ),
          ),
        ),
      );
      final uses = tester.getRect(find.text(voucherUsesLabel(v)));
      final amount = tester.getRect(find.text(formatCents(12345678)));
      expect(uses.right, lessThanOrEqualTo(amount.left), reason: '$accent');
    }
  });
}
