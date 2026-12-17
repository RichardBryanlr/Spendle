import 'package:flutter/widgets.dart' show ValueKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendle/core/money.dart';
import 'package:spendle/data/models/models.dart';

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
}
