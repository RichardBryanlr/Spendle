import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendle/app.dart';
import 'package:spendle/core/billing.dart';
import 'package:spendle/core/year_month.dart';
import 'package:spendle/data/models/models.dart';
import 'package:spendle/data/repositories/spendle_repository.dart';
import 'package:spendle/features/notifications/detected_purchases_screen.dart';
import 'package:spendle/features/notifications/notification_bridge.dart';
import 'package:spendle/features/notifications/notification_purchases.dart';
import 'package:spendle/features/notifications/notification_watcher.dart';
import 'package:spendle/features/notifications/notifications_screen.dart';
import 'package:spendle/features/notifications/purchase_parser.dart';
import 'package:spendle/state/providers.dart';

const nubank = 'com.nu.production';
final when = DateTime(2026, 12, 14, 10, 30);

ParsedPurchase? parse(String title, String text, {String package = nubank}) =>
    parsePurchaseNotification(
      package: package,
      title: title,
      text: text,
      postedAt: when,
    );

/// Serviço do Android de mentira: devolve as notificações que o teste põe.
class FakeBridge implements NotificationBridge {
  FakeBridge({this.access = true});

  bool access;
  final inbox = <RawNotification>[];
  bool? enabled;
  List<String>? packages;
  int opened = 0;

  void post(
    String title,
    String text, {
    String package = nubank,
    DateTime? at,
  }) => inbox.add(
    RawNotification(
      package: package,
      title: title,
      text: text,
      postedAt: at ?? when,
    ),
  );

  @override
  bool get supported => true;

  @override
  Future<bool> hasAccess() async => access;

  @override
  Future<void> openAccessSettings() async => opened++;

  @override
  Future<void> configure({
    required bool enabled,
    required List<String> packages,
  }) async {
    this.enabled = enabled;
    this.packages = packages;
    if (!enabled) inbox.clear();
  }

  @override
  Future<List<RawNotification>> drain() async {
    final out = [...inbox];
    inbox.clear();
    return out;
  }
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

  group('leitura das notificações', () {
    test('Nubank "Compra no crédito aprovada" com loja cortada', () {
      final p = parse(
        'Compra no crédito aprovada',
        'Compra de R\$ 58,00 APROVADA em VENTURE DAP COMERCIO D para o cartão com final 0034.',
      )!;
      expect(p.bank, 'Nubank');
      expect(p.name, 'Venture Dap Comercio D');
      expect(p.totalCents, 5800);
      expect(p.kind, PurchaseKind.unknown);
      expect(p.cardEnding, '0034');
      expect(p.debit, isFalse);
    });

    test('Nubank no crédito sem parcelas: o usuário marca o tipo', () {
      final p = parse(
        'Compra aprovada',
        'Compra de R\$ 52,90 APROVADA em PADARIA BOM PAO para o cartão com final 1234.',
      )!;
      expect(p.bank, 'Nubank');
      expect(p.name, 'Padaria Bom Pao');
      expect(p.totalCents, 5290);
      expect(p.kind, PurchaseKind.unknown);
      expect(p.cardEnding, '1234');
      expect(p.debit, isFalse);
      expect(p.date, when);
    });

    test('parcelada: "em 3x" com o valor total', () {
      final p = parse(
        'Compra aprovada',
        'Compra de R\$ 1.200,00 em 3x APROVADA em MAGAZINE LOJA para o cartão com final 1234.',
      )!;
      expect(p.totalCents, 120000);
      expect(p.kind, PurchaseKind.installments);
      expect(p.installments, 3);
      expect(p.name, 'Magazine Loja');
    });

    test('parcelada: "10x de R\$ 50,00" sem o total vira 10 × 50', () {
      final p = parse(
        'Compra parcelada aprovada',
        'Você comprou em 10x de R\$ 50,00 na Loja do Zé.',
      )!;
      expect(p.totalCents, 50000);
      expect(p.installments, 10);
      expect(p.name, 'Loja do Zé');
    });

    test('nome da loja sem o "em 10x" e com as palavras em maiúscula', () {
      final p = parse(
        'Compra aprovada',
        'Compra de R\$ 1.299,00 aprovada em MAGAZINE LUIZA em 10x no cartão final 1234.',
      )!;
      expect(p.name, 'Magazine Luiza');
      expect(p.installments, 10);
      expect(p.totalCents, 129900);
      expect(
        parse(
          'Compra aprovada',
          'Compra de R\$ 89,90 APROVADA em IFOOD *RESTAURANTE.',
        )!.name,
        'Ifood *Restaurante',
      );
    });

    test('débito e à vista entram como avulso', () {
      final d = parse(
        'Compra no débito aprovada',
        'Compra de R\$ 30,00 no débito em MERCADINHO aprovada.',
      )!;
      expect(d.kind, PurchaseKind.oneOff);
      expect(d.debit, isTrue);
      expect(d.name, 'Mercadinho');

      final v = parse(
        'Compra aprovada',
        'Compra à vista de R\$ 19,90 em FARMACIA SAO JOAO no cartão final 9876.',
        package: 'br.com.intermedium',
      )!;
      expect(v.kind, PurchaseKind.oneOff);
      expect(v.bank, 'Inter');
      expect(v.name, 'Farmacia Sao Joao');
      expect(v.cardEnding, '9876');
    });

    test('formato com vírgulas: a loja é o último pedaço', () {
      final p = parse(
        'Itaú',
        'Compra aprovada no seu cartão final 4321 de R\$ 87,45 em 14/12 às 10:30, POSTO SHELL.',
        package: 'com.itau',
      )!;
      expect(p.totalCents, 8745);
      expect(p.name, 'Posto Shell');
      expect(p.cardEnding, '4321');
      expect(p.bank, 'Itaú');
    });

    test('sem loja na notificação: "Compra no Nubank"', () {
      final p = parse('Compra aprovada no Nubank', 'Valor: R\$ 12,00')!;
      expect(p.name, 'Compra no Nubank');
      expect(p.totalCents, 1200);
    });

    test('Pix, transferência, estorno e compra negada não são compra', () {
      expect(parse('Pix enviado', 'Você fez um Pix de R\$ 50,00'), isNull);
      expect(
        parse('Compra recusada', 'Compra de R\$ 50,00 em LOJA recusada'),
        isNull,
      );
      expect(
        parse('Estorno', 'O estorno da compra de R\$ 50,00 em LOJA foi feito'),
        isNull,
      );
      expect(
        parse('Compra não aprovada', 'Compra de R\$ 50,00 em LOJA'),
        isNull,
      );
      expect(parse('Sua fatura fechou', 'Valor de R\$ 900,00'), isNull);
      expect(parse('Oi!', 'Aproveite o cashback nas compras'), isNull);
    });

    test('lembretes, ofertas e avisos de limite não viram compra', () {
      for (final (title, text) in [
        // Lembretes reais do Nubank (sem valor).
        (
          'Lembrete de Apartamento',
          'Você tem um lembrete para hoje e está na hora de realizar o pagamento.',
        ),
        (
          'Lembrete de Internet',
          'Você tem um lembrete para hoje e está na hora de realizar o pagamento.',
        ),
        // Avisos com "compra" e um valor, mas que não são compra feita.
        (
          'Limite disponível',
          'Você tem R\$ 5.000,00 de limite disponível para suas compras.',
        ),
        (
          'Seu limite aumentou!',
          'Agora você tem R\$ 3.000,00 para fazer suas compras.',
        ),
        (
          'Parcele sua compra',
          'Parcele a compra de R\$ 299,90 em até 12x direto no app.',
        ),
        ('Que tal?', 'Ganhe R\$ 20,00 de desconto na sua próxima compra.'),
        (
          'Empréstimo',
          'Você tem até R\$ 10.000,00 pré-aprovados. Use para suas compras.',
        ),
        (
          'Fatura',
          'Sua fatura de R\$ 1.234,56 vence amanhã. Pague e libere limite para compras.',
        ),
        ('Lembrete', 'Lembrete: sua compra de R\$ 80,00 na Loja X vence hoje.'),
        (
          'Cupom',
          'Use o cupom e tenha R\$ 15,00 off na primeira compra no iFood.',
        ),
        // Fala de compra com valor, mas não diz que foi feita.
        ('Nubank', 'Uma compra de R\$ 50,00 pode sair mais barata no Pix.'),
      ]) {
        expect(parse(title, text), isNull, reason: text);
      }
      // Compra de verdade com o limite no fim continua valendo.
      final p = parse(
        'Compra aprovada',
        'Compra de R\$ 89,90 APROVADA em IFOOD para o cartão com final 1234. Limite disponível: R\$ 2.000,00.',
      )!;
      expect(p.totalCents, 8990);
      expect(p.name, 'Ifood');
      expect(
        parse('Nubank', 'Você comprou R\$ 45,00 em POSTO SHELL.')!.totalCents,
        4500,
      );
    });

    test('só lê apps de banco', () {
      expect(
        parse(
          'Compra aprovada',
          'Compra de R\$ 52,90 em LOJA',
          package: 'com.whatsapp',
        ),
        isNull,
      );
      expect(bankAppFor(nubank)?.bank, 'Nubank');
      // Todo banco da lista tem a cor no editor de cartão.
      for (final app in bankApps) {
        expect(
          matchCardId(bank: app.bank, cards: [('x', app.bank)]),
          'x',
          reason: app.bank,
        );
      }
    });

    test('cartão: o do mesmo banco, e o final desempata', () {
      final cards = [
        ('a', 'Itaú Click'),
        ('b', 'Nubank'),
        ('c', 'Nubank 1234'),
        ('d', 'Internet'),
      ];
      expect(matchCardId(bank: 'Nubank', ending: '1234', cards: cards), 'c');
      expect(matchCardId(bank: 'Nubank', ending: '0000', cards: cards), 'b');
      expect(matchCardId(bank: 'Itaú', cards: cards), 'a');
      // "Internet" não é cartão do Inter.
      expect(matchCardId(bank: 'Inter', cards: cards), isNull);
    });
  });

  group('o que a compra vira no Spendle', () {
    DetectedPurchase sample(PurchaseKind kind, {int? n}) => DetectedPurchase(
      id: 'p',
      key: 'k',
      bank: 'Nubank',
      name: 'Loja',
      totalCents: 30000,
      date: DateTime(2026, 12, 20),
      kind: kind,
      installments: n,
      cardId: 'nu',
      companyId: 'pj',
    );

    test('avulso: gasto do mês da compra, no cartão', () {
      final r = recordFor(
        sample(PurchaseKind.oneOff),
        id: 'r',
        closingDay: 15,
      ) as OneOffExpense;
      expect(r.month, const YearMonth(2026, 12));
      expect(r.amountCents, 30000);
      expect(r.cardId, 'nu');
      expect(r.companyId, 'pj');
    });

    test('avulso no cartão depois do fechamento: fatura seguinte', () {
      final r = recordFor(
        sample(PurchaseKind.oneOff),
        id: 'r',
        closingDay: 15,
        cardClosingDay: 15,
      ) as OneOffExpense;
      // Comprou dia 20, o cartão fecha dia 15: entra em janeiro.
      expect(r.month, const YearMonth(2027, 1));
    });

    test('avulso no débito fica no mês da compra', () {
      final r = recordFor(
        DetectedPurchase(
          id: 'p',
          key: 'k',
          bank: 'Nubank',
          name: 'Loja',
          totalCents: 30000,
          date: DateTime(2026, 12, 20),
          kind: PurchaseKind.oneOff,
          cardId: 'nu',
          debit: true,
        ),
        id: 'r',
        closingDay: 15,
        cardClosingDay: 15,
      ) as OneOffExpense;
      expect(r.month, const YearMonth(2026, 12));
    });

    test('parcelado: parcelas a partir da fatura em que a compra cai', () {
      final r = recordFor(
        sample(PurchaseKind.installments, n: 3),
        id: 'r',
        closingDay: 15,
      ) as Expense;
      expect(r.installments, 3);
      expect(r.amountCents, 10000);
      // Comprou dia 20, fecha dia 15: primeira parcela em janeiro.
      expect(r.startMonth, billMonthFor(DateTime(2026, 12, 20), 15));
      expect(r.startMonth, const YearMonth(2027, 1));
      expect(r.purchaseDate, DateTime(2026, 12, 20));
    });

    test('guarda e lê a compra do aparelho igual', () {
      final p = sample(PurchaseKind.installments, n: 4).copyWith(
        status: DetectedStatus.added,
        recordId: 'r',
        addedAt: DateTime(2026, 12, 21),
      );
      final back = DetectedPurchase.fromJson(p.toJson());
      expect(back.toJson(), p.toJson());
    });
  });

  group('lista de compras achadas', () {
    late SpendleRepository repo;
    late FakeBridge bridge;
    late ProviderContainer container;

    setUp(() async {
      repo = SpendleRepository.memory();
      await repo.cards.upsert(
        const SpendleCard(id: 'nu', name: 'Nubank', closingDay: 5),
      );
      bridge = FakeBridge();
      container = ProviderContainer(
        overrides: [
          repositoryProvider.overrideWithValue(repo),
          notificationBridgeProvider.overrideWithValue(bridge),
        ],
      );
      addTearDown(container.dispose);
      final sub = container.listen(spendleDataProvider, (_, _) {});
      addTearDown(sub.close);
      while (!container.read(spendleDataProvider).hasValue) {
        await Future<void>.delayed(Duration.zero);
      }
    });

    NotificationPurchases store() =>
        container.read(notificationPurchasesProvider.notifier);
    NotificationPurchasesState state() =>
        container.read(notificationPurchasesProvider);

    test('ao buscar, confirma a leitura e os bancos ao serviço', () async {
      // Ligada numa versão anterior: o serviço pode ter ficado desligado ou
      // com uma lista de bancos antiga.
      SharedPreferences.setMockInitialValues({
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
        'notifications.enabled': true,
      });
      bridge.post(
        'Compra no crédito aprovada',
        'Compra de R\$ 58,00 APROVADA em VENTURE DAP COMERCIO D para o cartão com final 0034.',
      );
      expect(await store().sync(), 1);
      expect(bridge.enabled, isTrue);
      expect(bridge.packages, bankPackages);
      expect(state().items.single.name, 'Venture Dap Comercio D');
    });

    test('começa desligada e não lê nada', () async {
      bridge.post('Compra aprovada', 'Compra de R\$ 10,00 em LOJA');
      expect(await store().sync(), 0);
      expect(state().enabled, isFalse);
      expect(state().items, isEmpty);
      expect(bridge.inbox, hasLength(1));
    });

    test('adiciona sozinho o que tem tipo e guarda o resto para marcar', () async {
      await store().setEnabled(true);
      expect(bridge.enabled, isTrue);
      bridge
        ..post(
          'Compra aprovada',
          'Compra de R\$ 52,90 APROVADA em PADARIA para o cartão com final 1234.',
        )
        ..post(
          'Compra aprovada',
          'Compra de R\$ 300,00 em 3x APROVADA em LOJA X para o cartão com final 1234.',
        )
        ..post('Pix recebido', 'Você recebeu um Pix de R\$ 1.000,00');

      expect(await store().sync(), 1);
      expect(state().items, hasLength(2));
      final padaria = state().items.firstWhere((p) => p.name == 'Padaria');
      expect(padaria.isPending, isTrue);
      expect(padaria.cardId, 'nu');

      final loja = state().items.firstWhere((p) => p.name == 'Loja X');
      expect(loja.isPending, isFalse);
      final expenses = await repo.expenses.watchAll().first;
      expect(expenses.single.id, loja.recordId);
      expect(expenses.single.installments, 3);
      expect(expenses.single.amountCents, 10000);
      expect(expenses.single.cardId, 'nu');

      // A mesma notificação de novo não vira outra compra.
      bridge.post(
        'Compra aprovada',
        'Compra de R\$ 52,90 APROVADA em PADARIA para o cartão com final 1234.',
      );
      await store().sync();
      expect(state().items, hasLength(2));
    });

    test('com "adicionar sozinho" desligado tudo espera', () async {
      await store().setEnabled(true);
      await store().setAutoAdd(false);
      bridge.post('Compra aprovada', 'Compra de R\$ 300,00 em 3x em LOJA X');
      expect(await store().sync(), 0);
      expect(state().pending.single.kind, PurchaseKind.installments);
      expect(await repo.expenses.watchAll().first, isEmpty);
    });

    test('marcar em massa, adicionar e excluir', () async {
      await store().setEnabled(true);
      bridge
        ..post('Compra aprovada', 'Compra de R\$ 10,00 em CAFE A')
        ..post(
          'Compra aprovada',
          'Compra de R\$ 20,00 em CAFE B',
          at: when.add(const Duration(minutes: 5)),
        )
        ..post(
          'Compra aprovada',
          'Compra de R\$ 90,00 em LOJA C',
          at: when.add(const Duration(minutes: 9)),
        );
      expect(await store().sync(), 3);
      final ids = {for (final p in state().items) p.name: p.id};

      await store().markOneOff({ids['Cafe A']!, ids['Cafe B']!});
      await store().markInstallments({ids['Loja C']!}, 3);
      expect(state().toMark, 0);
      expect(await store().addToSpendle(ids.values.toSet()), 3);
      expect(await repo.oneOffs.watchAll().first, hasLength(2));
      expect((await repo.expenses.watchAll().first).single.installments, 3);

      // Excluir o que já entrou tira do Spendle também.
      await store().remove({ids['Cafe A']!, ids['Loja C']!});
      expect((await repo.oneOffs.watchAll().first).single.name, 'Cafe B');
      expect(await repo.expenses.watchAll().first, isEmpty);
      expect(state().items.single.name, 'Cafe B');
    });

    test('desligar apaga o que o serviço guardou', () async {
      await store().setEnabled(true);
      bridge.post('Compra aprovada', 'Compra de R\$ 10,00 em CAFE');
      await store().setEnabled(false);
      expect(bridge.enabled, isFalse);
      expect(bridge.inbox, isEmpty);
    });

    test('a lista continua no aparelho depois de fechar o app', () async {
      await store().setEnabled(true);
      bridge.post('Compra aprovada', 'Compra de R\$ 10,00 em CAFE');
      await store().sync();
      final again = ProviderContainer(
        overrides: [
          repositoryProvider.overrideWithValue(repo),
          notificationBridgeProvider.overrideWithValue(bridge),
        ],
      );
      addTearDown(again.dispose);
      await again.read(notificationPurchasesProvider.notifier).load();
      final s = again.read(notificationPurchasesProvider);
      expect(s.enabled, isTrue);
      expect(s.items.single.name, 'Cafe');
    });
  });

  group('telas', () {
    Future<(SpendleRepository, FakeBridge)> open(
      WidgetTester tester,
      Widget screen, {
      bool access = true,
    }) async {
      await tester.binding.setSurfaceSize(const Size(400, 860));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final repo = SpendleRepository.memory();
      await repo.cards.upsert(const SpendleCard(id: 'nu', name: 'Nubank'));
      final bridge = FakeBridge(access: access);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            repositoryProvider.overrideWithValue(repo),
            notificationBridgeProvider.overrideWithValue(bridge),
          ],
          child: MaterialApp(home: screen),
        ),
      );
      await tester.pumpAndSettle();
      return (repo, bridge);
    }

    Future<void> seed(WidgetTester tester, FakeBridge bridge) async {
      final container = ProviderScope.containerOf(
        tester.element(find.byType(DetectedPurchasesScreen)),
      );
      await container
          .read(notificationPurchasesProvider.notifier)
          .setEnabled(true);
      bridge
        ..post('Compra aprovada', 'Compra de R\$ 52,90 em PADARIA')
        ..post(
          'Compra aprovada',
          'Compra de R\$ 20,00 em CAFE',
          at: when.add(const Duration(minutes: 3)),
        );
      await container.read(notificationPurchasesProvider.notifier).sync();
      await tester.pumpAndSettle();
    }

    testWidgets('revisão: cada compra tem À vista, Parcelado e descartar', (
      tester,
    ) async {
      final (repo, bridge) = await open(
        tester,
        const DetectedPurchasesScreen(),
      );
      expect(find.text('Nenhuma compra achada ainda'), findsOneWidget);
      await seed(tester, bridge);

      expect(find.text('Padaria'), findsOneWidget);
      expect(find.text('Para adicionar (2)'), findsOneWidget);
      expect(find.text('À vista'), findsNWidgets(2));
      expect(find.text('Parcelado'), findsNWidgets(2));
      // Sem seleção, sem check no topo e sem botão geral embaixo.
      expect(find.byTooltip('Selecionar'), findsNothing);
      expect(find.textContaining('Adicionar'), findsNothing);

      // À vista: um toque e a compra já entra.
      // A mais recente vem primeiro: o Cafe.
      await tester.tap(find.text('À vista').first);
      await tester.pumpAndSettle();
      expect((await repo.oneOffs.watchAll().first).single.name, 'Cafe');
      expect(find.text('Já no Spendle (últimos 30 dias)'), findsOneWidget);
      expect(find.text('Para adicionar (1)'), findsOneWidget);
      expect(find.textContaining('entrou no Spendle'), findsOneWidget);

      // Descartar sai na hora e dá para desfazer.
      await tester.tap(find.byTooltip('Descartar'));
      await tester.pumpAndSettle();
      expect(find.text('Para adicionar (1)'), findsNothing);
      expect(find.textContaining('descartada'), findsOneWidget);
      await tester.tap(find.text('Desfazer'));
      await tester.pumpAndSettle();
      expect(find.text('Padaria'), findsOneWidget);
      expect(find.text('Para adicionar (1)'), findsOneWidget);

      // Tirar uma que já entrou pede confirmação e apaga do Spendle.
      await tester.tap(find.byTooltip('Tirar do Spendle'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tirar').last);
      await tester.pumpAndSettle();
      expect(await repo.oneOffs.watchAll().first, isEmpty);
      expect(find.text('Já no Spendle (últimos 30 dias)'), findsNothing);
    });

    testWidgets('revisão: Parcelado pergunta as parcelas e adiciona', (
      tester,
    ) async {
      final (repo, bridge) = await open(
        tester,
        const DetectedPurchasesScreen(),
      );
      await seed(tester, bridge);
      await tester.tap(find.text('Parcelado').first);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText).last, '4');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      final expenses = await repo.expenses.watchAll().first;
      expect(expenses, hasLength(1));
      expect(find.textContaining('4x de'), findsOneWidget);
      expect(find.text('Para adicionar (1)'), findsOneWidget);
    });

    testWidgets('ativar: pede confirmação e abre o Android sem acesso', (
      tester,
    ) async {
      final (_, bridge) = await open(
        tester,
        const NotificationsScreen(),
        access: false,
      );
      expect(
        find.textContaining('Lê só as notificações destes apps'),
        findsOneWidget,
      );
      await tester.scrollUntilVisible(
        find.text('Ler notificações de compra'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ler notificações de compra'));
      await tester.pumpAndSettle();
      expect(find.text('Ler as notificações de compra?'), findsOneWidget);
      await tester.tap(find.text('Ligar'));
      await tester.pumpAndSettle();
      expect(bridge.enabled, isTrue);
      expect(bridge.opened, 1);
      await tester.ensureVisible(
        find.text('Falta liberar o acesso no Android'),
      );
      expect(find.text('Falta liberar o acesso no Android'), findsOneWidget);
    });

    testWidgets('no app: a faixa aparece por cima e abre a revisão', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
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
        'notifications.enabled': true,
      });
      tester.view.physicalSize = const Size(390, 844) * 2;
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final repo = SpendleRepository.memory();
      await repo.cards.upsert(const SpendleCard(id: 'nu', name: 'Nubank'));
      final bridge = FakeBridge()
        ..post('Compra aprovada', 'Compra de R\$ 89,90 APROVADA em IFOOD.')
        ..post('Compra aprovada', 'Compra de R\$ 31,00 APROVADA em UBER.');
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            repositoryProvider.overrideWithValue(repo),
            notificationBridgeProvider.overrideWithValue(bridge),
          ],
          child: const SpendleApp(),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('2 compras do celular para adicionar'), findsOneWidget);
      await tester.tap(find.text('Ver'));
      await tester.pumpAndSettle();
      expect(find.byType(DetectedPurchasesScreen), findsOneWidget);
      expect(find.text('Ifood'), findsOneWidget);
    });

    testWidgets('busca de novo logo depois de abrir o app', (tester) async {
      SharedPreferences.setMockInitialValues({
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
        'notifications.enabled': true,
      });
      tester.view.physicalSize = const Size(390, 844) * 2;
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final repo = SpendleRepository.memory();
      await repo.cards.upsert(const SpendleCard(id: 'nu', name: 'Nubank'));
      final bridge = FakeBridge()
        ..post('Compra aprovada', 'Compra de R\$ 89,90 APROVADA em IFOOD.');
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            repositoryProvider.overrideWithValue(repo),
            notificationBridgeProvider.overrideWithValue(bridge),
          ],
          child: const SpendleApp(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('1 compra do celular para adicionar'), findsOneWidget);
      // O serviço religado lê a barra depois da primeira busca.
      bridge.post(
        'Compra no crédito aprovada',
        'Compra de R\$ 58,00 APROVADA em VENTURE DAP COMERCIO D para o cartão com final 0034.',
      );
      await tester.pump(NotificationPurchasesWatcher.againAfter);
      await tester.pumpAndSettle();
      expect(find.text('2 compras do celular para adicionar'), findsOneWidget);
    });

    testWidgets('faixa aparece só com compras para adicionar', (tester) async {
      var opened = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NotificationPurchasesBanner(
              count: 3,
              onOpen: () => opened++,
              onHide: () {},
            ),
          ),
        ),
      );
      expect(find.text('3 compras do celular para adicionar'), findsOneWidget);
      await tester.tap(find.text('Ver'));
      expect(opened, 1);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NotificationPurchasesBanner(
              count: 0,
              onOpen: () {},
              onHide: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('para adicionar'), findsNothing);
    });
  });
}
