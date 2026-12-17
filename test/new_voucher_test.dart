import 'package:flutter/widgets.dart' show ValueKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendle/core/money.dart';
import 'package:spendle/data/models/models.dart';

import 'package:spendle/features/vouchers/voucher_card.dart';
import 'package:spendle/ui/widgets/spendle_widgets.dart' show ItemRow;

import 'mobile_shell_test.dart' show field;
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

  testWidgets('sem vale nenhum, a tela de vales já mostra o Novo vale', (
    tester,
  ) async {
    final repo = await openPhone(tester);
    await tester.tap(find.text('Vales'));
    await tester.pumpAndSettle();

    final tile = find.byKey(const ValueKey('novo-vale'));
    expect(tile, findsOneWidget);
    await tester.tap(tile);
    await tester.pumpAndSettle();

    // Sem nome, não cria.
    await tester.tap(find.text('Criar vale'));
    await tester.pumpAndSettle();
    expect(await repo.vouchers.watchAll().first, isEmpty);

    await tester.enterText(field('Ex.: Vale-refeição'), 'VR Multi');
    await tester.enterText(field(formatCents(0)), '${formatCents(0)}80000');
    await tester.enterText(field('1'), '5');
    await tester.tap(find.text('Criar vale'));
    await tester.pumpAndSettle();

    final v = (await repo.vouchers.watchAll().first).single;
    expect(v.name, 'VR Multi');
    expect(v.amountCents, 80000);
    expect(v.reloadDay, 5);
    expect(find.byKey(ValueKey('vale-cartao-${v.id}')), findsOneWidget);
    // O Novo vale continua na fila, antes dos vales.
    expect(tile, findsOneWidget);
  });

  testWidgets('Gerenciar Vales tem o botão Novo vale com nome', (tester) async {
    final repo = await openPhone(tester);
    await repo.vouchers.upsert(
      const Voucher(id: 'va', name: 'VA', amountCents: 50000, position: 3),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Vales'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Gerenciar vales'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Novo vale'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Ex.: Vale-refeição'), 'VR');
    await tester.enterText(field('1'), '40');
    await tester.tap(find.text('Criar vale'));
    await tester.pumpAndSettle();
    // Dia 40 não existe: o campo fica vermelho e nada é criado.
    expect((await repo.vouchers.watchAll().first).length, 1);

    await tester.enterText(field('40'), '10');
    await tester.tap(find.text('Criar vale'));
    await tester.pumpAndSettle();
    final all = await repo.vouchers.watchAll().first;
    final vr = all.singleWhere((v) => v.name == 'VR');
    expect(vr.reloadDay, 10);
    expect(vr.position, 4);
  });

  testWidgets('a bolinha do lápis abre o vale inteiro para mudar', (
    tester,
  ) async {
    final repo = await openPhone(tester);
    await repo.vouchers.upsert(
      Voucher.fromMap({
        'id': 'va',
        'name': 'VA',
        'amount_cents': 50000,
        'position': 0,
        'reload_day': 1,
        'color': '1C1C1E',
      }),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Vales'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Gerenciar vales'));
    await tester.pumpAndSettle();
    expect(find.text('Serve para tudo · cai dia 1'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('editar-va')));
    await tester.pumpAndSettle();
    expect(find.text('Editar vale'), findsOneWidget);
    await tester.enterText(field('VA'), 'VA Multi');
    // O campo de dinheiro soma o que se digita no fim.
    await tester.enterText(
      field(formatCents(50000)).last,
      '${formatCents(50000)}5',
    );
    await tester.enterText(field('1'), '7');
    await tester.tap(find.byKey(const ValueKey('vale-usos')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('uso-Mercado')));
    await tester.tap(find.text('Salvar').last);
    await tester.pumpAndSettle();
    expect(find.text('Serve para Mercado'), findsOneWidget);
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();

    final va = (await repo.vouchers.watchAll().first).single;
    expect(va.name, 'VA Multi');
    expect(va.amountCents, 500005);
    expect(va.reloadDay, 7);
    expect(va.uses, ['Mercado']);
    expect(va.color, 0xFF1C1C1E);
    expect(find.text('Serve para Mercado · cai dia 7'), findsOneWidget);
  });

  testWidgets('a bolinha do lápis fica na quina do vale em Gerenciar', (
    tester,
  ) async {
    final repo = await openPhone(tester);
    await repo.vouchers.upsert(
      const Voucher(id: 'va', name: 'VA', amountCents: 50000),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Vales'));
    await tester.pumpAndSettle();
    // Na tela de vales o cartão também tem a bolinha, na quina dele.
    final cardBubble = find.byKey(const ValueKey('editar-cartao-va'));
    final cardRect = tester.getRect(
      find.descendant(
        of: find.byKey(const ValueKey('vale-cartao-va')),
        matching: find.byType(VoucherCardFace),
      ),
    );
    final cardBubbleRect = tester.getRect(cardBubble);
    expect(cardBubbleRect.center.dx, closeTo(cardRect.right - 5, 1));
    expect(cardBubbleRect.center.dy, closeTo(cardRect.top + 5, 1));
    await tester.tap(cardBubble);
    await tester.pumpAndSettle();
    expect(find.text('Editar vale'), findsOneWidget);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Gerenciar vales'));
    await tester.pumpAndSettle();
    expect(find.text('Editar'), findsNothing);

    final bubble = find.byKey(const ValueKey('editar-va'));
    final row = find.byType(ItemRow);
    final rowRect = tester.getRect(row);
    final rect = tester.getRect(bubble);
    // O centro fica perto da quina, e o círculo passa um pouco para fora.
    expect(rect.center.dx, closeTo(rowRect.right - 5, 1));
    expect(rect.center.dy, closeTo(rowRect.top + 5, 1));
    expect(rect.width, greaterThanOrEqualTo(44));

    await tester.tap(bubble);
    await tester.pumpAndSettle();
    expect(find.text('Editar vale'), findsOneWidget);
    await tester.enterText(field('VA'), 'VA Multi');
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();
    expect((await repo.vouchers.watchAll().first).single.name, 'VA Multi');
  });

  testWidgets('o Novo vale e os cartões ficam na mesma linha, sem sobrar '
      'por cima do que vem embaixo', (tester) async {
    final repo = await openPhone(tester);
    await repo.vouchers.upsert(
      const Voucher(id: 'va', name: 'VA', amountCents: 50000),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Vales'));
    await tester.pumpAndSettle();

    final tile = tester.getRect(find.byKey(const ValueKey('novo-vale')));
    final face = tester.getRect(
      find.descendant(
        of: find.byKey(const ValueKey('vale-cartao-va')),
        matching: find.byType(VoucherCardFace),
      ),
    );
    expect(tile.top, closeTo(face.top, 0.5));
    expect(tile.bottom, closeTo(face.bottom, 0.5));

    // A fila guarda embaixo o espaço da sombra (8 para baixo, 18 de borrão).
    final row = tester.getRect(find.byType(VoucherCardRow));
    expect(row.bottom - face.bottom, greaterThanOrEqualTo(26));
    // E a bolinha do lápis cabe dentro da fila, em cima.
    final bubble = tester.getRect(
      find.byKey(const ValueKey('editar-cartao-va')),
    );
    expect(bubble.center.dy - 16, greaterThanOrEqualTo(row.top));
  });
}
