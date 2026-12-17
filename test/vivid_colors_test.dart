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

  testWidgets('dá para escolher um laranja vivo, e o texto fica escuro', (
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

    // Num laranja vivo o nome do vale fica escuro, que lê melhor.
    final name = tester.widget<Text>(
      find.descendant(
        of: find.byKey(const ValueKey('vale-cartao-va')),
        matching: find.text('Multi'),
      ),
    );
    expect(name.style!.color, const Color(0xFF1B1B1B));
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

  test('o texto do cartão é o mais nítido do canto claro ao escuro', () {
    for (final base in const [
      Color(0xFFFF8000), // laranja vivo
      Color(0xFFFFD400), // amarelo
      Color(0xFFFF0000), // vermelho
      Color(0xFF0080FF), // azul
      Color(0xFF1C1C1E), // preto
      Color(0xFFC6F432), // verde-limão
      Color(0xFFEF7F1A), // laranja das cores prontas
    ]) {
      final t = cardTones(base);
      final worst = [
        colorContrast(t.text, base),
        colorContrast(t.text, t.darker),
      ].reduce((a, b) => a < b ? a : b);
      // Azuis e vermelhos vivos ficam no meio: nenhum dos dois textos passa
      // muito de 3,5. Os outros passam de 4,5.
      expect(worst, greaterThanOrEqualTo(3.5), reason: '$base');
    }
  });

  test('no laranja vivo o texto escuro fica nítido também no canto escuro', () {
    final t = cardTones(const Color(0xFFFF8000));
    expect(t.text, const Color(0xFF1B1B1B));
    expect(colorContrast(t.text, t.darker), greaterThanOrEqualTo(4.5));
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
