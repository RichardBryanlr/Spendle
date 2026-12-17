import 'package:flutter/widgets.dart' show ValueKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendle/core/card_brands.dart';
import 'package:spendle/core/money.dart';
import 'package:spendle/core/year_month.dart';
import 'package:spendle/data/models/models.dart';
import 'package:spendle/features/cards/card_carousel.dart' show Card3D;
import 'package:spendle/features/vouchers/voucher_card.dart';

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

  group('cores do vale', () {
    test('vale antigo usa a cor padrão e só manda cor depois da migração', () {
      const v = Voucher(id: 'v', name: 'VA', amountCents: 100);
      expect(v.color, isNull);
      expect(v.accentColor, isNull);
      expect(v.toMap().containsKey('color'), isFalse);
      expect(v.toMap().containsKey('accent_color'), isFalse);
      expect(voucherCardColor(v, 2), classicCardColors[2]);

      final doBanco = Voucher.fromMap({
        ...v.toMap(),
        'color': '1C1C1E',
        'accent_color': '3fa110',
      });
      expect(doBanco.hasColorColumn, isTrue);
      expect(doBanco.color, 0xFF1C1C1E);
      expect(doBanco.accentColor, 0xFF3FA110);
      expect(voucherCardColor(doBanco, 2), 0xFF1C1C1E);

      // Tirar a segunda cor manda null para o banco.
      final umaCor = doBanco.withColors(0xFF1F3A5F, null);
      expect(umaCor.toMap()['color'], '1F3A5F');
      expect(umaCor.toMap()['accent_color'], isNull);
      expect(umaCor.toMap().containsKey('accent_color'), isTrue);
      // Outras mudanças mantêm as cores.
      expect(doBanco.copyWith(name: 'VR').accentColor, 0xFF3FA110);
    });
  });

  testWidgets('os vales aparecem como cartões 3D com o que sobra', (
    tester,
  ) async {
    final repo = await openPhone(tester);
    await repo.vouchers.upsert(
      const Voucher(
        id: 'va',
        name: 'Multi',
        amountCents: 80000,
        uses: ['Mercado', 'Gasolina'],
      ),
    );
    final now = DateTime.now();
    await repo.voucherExpenses.upsert(
      VoucherExpense(
        id: 'g1',
        month: YearMonth.fromDate(now),
        date: now,
        name: 'Feira',
        category: 'Mercado',
        amountCents: 32450,
        voucherId: 'va',
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Vales'));
    await tester.pumpAndSettle();

    final card = find.byKey(const ValueKey('vale-cartao-va'));
    expect(card, findsOneWidget);
    expect(
      find.descendant(of: card, matching: find.byType(Card3D)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: card, matching: find.text('Multi')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: card, matching: find.text(formatCents(47550))),
      findsOneWidget,
    );

    // Tocar no cartão abre a edição do vale, e de lá as cores: preto com
    // uma faixa verde.
    await tester.tap(card);
    await tester.pumpAndSettle();
    expect(find.text('Editar vale'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('vale-cores')));
    await tester.pumpAndSettle();
    expect(find.text('Cores do Multi'), findsOneWidget);
    await tester.tap(
      find
          .descendant(
            of: find.byKey(const ValueKey('vale-cor')),
            matching: find.bySemanticsLabel('Cor'),
          )
          .at(classicCardColors.indexOf(0xFF1C1C1E)),
    );
    await tester.tap(
      find
          .descendant(
            of: find.byKey(const ValueKey('vale-segunda-cor')),
            matching: find.bySemanticsLabel('Cor'),
          )
          .at(classicCardColors.indexOf(0xFF4A6B32)),
    );
    await tester.tap(find.text('Salvar').last);
    await tester.pumpAndSettle();
    // Salvar a edição depois não volta a cor antiga.
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();

    var va = (await repo.vouchers.watchAll().first).single;
    expect(va.color, 0xFF1C1C1E);
    expect(va.accentColor, 0xFF4A6B32);
    // Outras coisas do vale continuam iguais.
    expect(va.uses, ['Mercado', 'Gasolina']);
    expect(va.amountCents, 80000);

    // Dá para voltar a uma cor só.
    await tester.tap(find.byKey(const ValueKey('vale-cartao-va')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('vale-cores')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('vale-sem-segunda-cor')));
    await tester.tap(find.text('Salvar').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    va = (await repo.vouchers.watchAll().first).single;
    expect(va.color, 0xFF1C1C1E);
    expect(va.accentColor, isNull);
  });
}
