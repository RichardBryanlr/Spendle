import 'package:flutter/widgets.dart' show ValueKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendle/core/money.dart';
import 'package:spendle/core/year_month.dart';
import 'package:spendle/data/models/models.dart';
import 'package:spendle/data/repositories/spendle_repository.dart';
import 'package:spendle/features/vouchers/voucher_uses.dart';

import 'mobile_shell_test.dart' show field;
import 'usability_test.dart' show openPhone;

const alimentacao = Voucher(
  id: 'va',
  name: 'VA',
  amountCents: 60000,
  uses: ['Mercado', 'Gasolina'],
);
const refeicao = Voucher(
  id: 'vr',
  name: 'VR',
  amountCents: 40000,
  uses: ['Restaurante'],
);
const antigo = Voucher(id: 'vx', name: 'Vale antigo', amountCents: 10000);

Future<SpendleRepository> openWithVouchers(WidgetTester tester) async {
  final repo = await openPhone(tester);
  for (final v in [alimentacao, refeicao, antigo]) {
    await repo.vouchers.upsert(v);
  }
  await tester.pumpAndSettle();
  return repo;
}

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

  group('para que o vale serve', () {
    test('sem nada marcado o vale serve para tudo, como antes', () {
      expect(antigo.servesFor('Mercado'), isTrue);
      expect(antigo.servesFor('Uber'), isTrue);
      expect(alimentacao.servesFor('mercado'), isTrue);
      expect(alimentacao.servesFor(' Gasolina '), isTrue);
      expect(alimentacao.servesFor('Restaurante'), isFalse);
      // Tipo ainda não escolhido: não esconde nenhum vale.
      expect(alimentacao.servesFor(''), isTrue);
    });

    test('a coluna só vai para o banco depois da migração ou se mudou', () {
      expect(antigo.toMap().containsKey('uses'), isFalse);
      expect(antigo.copyWith(name: 'VA').toMap().containsKey('uses'), isFalse);
      expect(alimentacao.toMap()['uses'], ['Mercado', 'Gasolina']);
      final doBanco = Voucher.fromMap({...antigo.toMap(), 'uses': []});
      expect(doBanco.uses, isEmpty);
      expect(doBanco.toMap()['uses'], isEmpty);
      final lido = Voucher.fromMap(alimentacao.toMap());
      expect(lido.uses, ['Mercado', 'Gasolina']);
      // Os outros campos continuam iguais ao mudar os usos.
      final mudou = lido.copyWith(uses: ['Farmácia']);
      expect(mudou.name, 'VA');
      expect(mudou.amountCents, 60000);
      expect(mudou.toMap()['uses'], ['Farmácia']);
    });

    test('a lista do gasto mostra só os vales que servem para o tipo', () {
      final all = [alimentacao, refeicao, antigo];
      expect(vouchersForCategory(all, 'Gasolina').map((v) => v.id), [
        'va',
        'vx',
      ]);
      expect(vouchersForCategory(all, 'Restaurante').map((v) => v.id), [
        'vr',
        'vx',
      ]);
      // O vale já escolhido continua na lista.
      expect(
        vouchersForCategory(all, 'Restaurante', keep: 'va').map((v) => v.id),
        ['va', 'vr', 'vx'],
      );
      expect(vouchersForCategory(all, '').length, 3);
    });

    test(
      'o vale é escolhido sozinho quando só um está marcado para o tipo',
      () {
        final all = [alimentacao, refeicao, antigo];
        expect(autoVoucherFor(all, 'Gasolina'), 'va');
        expect(autoVoucherFor(all, 'mercado'), 'va');
        expect(autoVoucherFor(all, 'Restaurante'), 'vr');
        // Ninguém marcado para o tipo, ou só vales que servem para tudo.
        expect(autoVoucherFor(all, 'Uber'), isNull);
        expect(autoVoucherFor([antigo], 'Mercado'), isNull);
        // Dois vales marcados para o mesmo tipo: a pessoa escolhe.
        expect(
          autoVoucherFor([
            alimentacao,
            const Voucher(
              id: 'c',
              name: 'C',
              amountCents: 0,
              uses: ['Gasolina'],
            ),
          ], 'Gasolina'),
          isNull,
        );
      },
    );

    test('botão mostra os tipos do vale', () {
      expect(voucherUsesLabel(antigo), 'Serve para tudo');
      expect(voucherUsesLabel(alimentacao), 'Serve para Mercado e Gasolina');
      expect(
        voucherUsesLabel(
          antigo.copyWith(uses: ['Mercado', 'Gasolina', 'Farmácia', 'Médico']),
        ),
        'Serve para Mercado, Gasolina e mais 2',
      );
    });
  });

  group('na tela', () {
    testWidgets('marca para que tipos de gasto o vale serve', (tester) async {
      final repo = await openWithVouchers(tester);
      await tester.tap(find.text('Vales'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Gerenciar vales'));
      await tester.pumpAndSettle();
      expect(
        find.text('Serve para Mercado e Gasolina · cai dia 1'),
        findsOneWidget,
      );
      expect(find.text('Serve para tudo · cai dia 1'), findsOneWidget);

      await tester.ensureVisible(find.byKey(const ValueKey('editar-vx')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('editar-vx')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('vale-usos')));
      await tester.pumpAndSettle();
      expect(find.text('Para que o Vale antigo serve?'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('uso-Mercado')));
      await tester.tap(find.byKey(const ValueKey('uso-Farmácia')));
      await tester.enterText(field('Outro tipo'), 'Uber');
      await tester.tap(find.text('Salvar').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Salvar'));
      await tester.pumpAndSettle();

      final vx = (await repo.vouchers.watchAll().first).singleWhere(
        (v) => v.id == 'vx',
      );
      expect(vx.uses, ['Mercado', 'Farmácia', 'Uber']);
      expect(
        find.text('Serve para Mercado, Farmácia e mais 1 · cai dia 1'),
        findsOneWidget,
      );
    });

    testWidgets('o tipo escolhe o vale e a lista mostra só os que servem', (
      tester,
    ) async {
      final repo = await openWithVouchers(tester);
      await tester.tap(find.text('Vales'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Adicionar gasto'));
      await tester.pumpAndSettle();
      await tester.enterText(field('Nome'), 'Posto');
      await tester.enterText(field(formatCents(0)), '${formatCents(0)}20000');
      await tester.enterText(field('Tipo *'), 'Gasolina');
      await tester.pumpAndSettle();
      // O VA está marcado para gasolina, então já fica escolhido.
      expect(find.text('VA'), findsOneWidget);
      await tester.tap(find.text('VA'));
      await tester.pumpAndSettle();
      expect(find.text('Vale antigo'), findsOneWidget);
      expect(find.text('VR'), findsNothing);
      await tester.tap(find.text('VA').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Adicionar'));
      await tester.pumpAndSettle();
      final posto = (await repo.voucherExpenses.watchAll().first).single;
      expect(posto.voucherId, 'va');
      expect(posto.category, 'Gasolina');
      expect(posto.month, YearMonth.fromDate(posto.date));
    });

    testWidgets('os gastos com vales têm os botões da câmera', (tester) async {
      await openWithVouchers(tester);
      await tester.tap(find.text('Vales'));
      await tester.pumpAndSettle();
      // A nota fiscal fica no topo da tela; o código de barras, no gasto novo,
      // ao lado do nome que ele preenche.
      expect(find.byTooltip('Ler nota fiscal (QR Code)'), findsOneWidget);
      await tester.tap(find.byTooltip('Adicionar gasto'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Ler código de barras'), findsOneWidget);
    });
  });
}
