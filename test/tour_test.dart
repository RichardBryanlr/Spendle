import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendle/app.dart';
import 'package:spendle/core/emergency.dart';
import 'package:spendle/core/i18n.dart';
import 'package:spendle/core/i18n_en.dart';
import 'package:spendle/core/i18n_es.dart';
import 'package:spendle/core/money.dart';
import 'package:spendle/core/month_summary.dart';
import 'package:spendle/core/year_month.dart';
import 'package:spendle/data/models/models.dart';
import 'package:spendle/data/repositories/spendle_repository.dart';
import 'package:spendle/features/home/main_screen.dart';
import 'package:spendle/features/tutorial/tab_intro.dart';
import 'package:spendle/features/emergency/emergency_fund_card.dart';
import 'package:spendle/features/emergency/emergency_screen.dart';
import 'package:spendle/features/goals/goals_screen.dart';
import 'package:spendle/features/tutorial/tutorial.dart';
import 'package:spendle/state/providers.dart';
import 'package:spendle/ui/theme/spendle_theme.dart';
import 'package:spendle/ui/widgets/info_button.dart';

/// Tudo visto: nenhuma apresentação nem dica atrapalha o teste.
Map<String, Object> get _allSeen => {
  'tutorial.welcome_seen': true,
  'tutorial.about_you_seen': true,
  'tutorial.tips_seen': [for (final t in SpendleTip.values) t.name],
  'tutorial.intros_seen': [for (final i in TabIntro.values) i.name],
};

Future<SpendleRepository> _openHome(
  WidgetTester tester, {
  int reserve = 60000,
  Map<String, Object>? prefs,
}) async {
  SharedPreferences.setMockInitialValues(prefs ?? _allSeen);
  Tutorial.instance.resetForTest();
  tester.view.physicalSize = const Size(390, 844) * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  final repo = SpendleRepository.memory();
  final now = YearMonth.now();
  await repo.settings.upsert(
    UserSettings(id: 'local', salaryCents: 400000, reserveCents: reserve),
  );
  await repo.expenses.upsert(
    Expense(id: 'e', name: 'Aluguel', amountCents: 230000, startMonth: now),
  );
  await repo.oneOffs.upsert(
    OneOffExpense(id: 'o', month: now, name: 'Lanche', amountCents: 15000),
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [repositoryProvider.overrideWithValue(repo)],
      child: const SpendleApp(),
    ),
  );
  await tester.pumpAndSettle();
  return repo;
}

void main() {
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await initializeDateFormatting('pt_BR');
  });
  tearDown(Tutorial.instance.resetForTest);

  group('reserva de emergência (contas)', () {
    MonthSummary summary({int expenses = 0}) => MonthSummary.compute(
      month: YearMonth(2026, 12),
      settings: const UserSettings(id: 'u'),
      allExpenses: [
        if (expenses > 0)
          Expense(
            id: 'a',
            name: 'Aluguel',
            amountCents: expenses,
            startMonth: YearMonth(2026, 1),
          ),
      ],
      allOneOffs: [
        OneOffExpense(
          id: 'b',
          month: YearMonth(2026, 12),
          name: 'Lanche',
          amountCents: 99900,
        ),
      ],
      vouchers: const [],
      allVoucherExpenses: const [],
    );

    test('sugere 6 meses das contas fixas, sem os avulsos', () {
      final s = summary(expenses: 230000);
      expect(monthlyCostsOf(s), 230000);
      expect(suggestedEmergencyTarget(s), 1380000);
    });

    test('usar mais do que tem zera, sem ficar negativa', () {
      expect(emergencyAfter(10000, 5000), 15000);
      expect(emergencyAfter(10000, -4000), 6000);
      expect(emergencyAfter(10000, -40000), 0);
    });

    test('meses cobertos e porcentagem', () {
      expect(monthsCovered(690000, 230000), 3.0);
      expect(monthsCovered(345000, 230000), 1.5);
      expect(monthsCovered(1000, 0), isNull);
      expect(emergencyPercent(690000, 1380000), 50);
      expect(emergencyPercent(2000000, 1380000), 100);
      expect(emergencyPercent(0, 0), 0);
    });
  });

  test('dicas e páginas do tour têm tradução', () {
    final texts = [
      for (final t in SpendleTip.values) ...[t.title, t.text],
      for (final p in welcomePages) ...[p.title, p.text],
      for (final i in TabIntro.values) ...[
        i.title,
        i.text,
        for (final touch in [true, false])
          for (final scene in introScenes(i, touch: touch)) scene.caption,
      ],
    ];
    expect(texts.where((t) => !enStrings.containsKey(t)), isEmpty);
    expect(texts.where((t) => !esStrings.containsKey(t)), isEmpty);
  });

  testWidgets('o tour ensina o Livre para gastar e a reserva de emergência', (
    tester,
  ) async {
    await _openHome(tester);
    // O tour não abre mais sozinho: fica em Ajustes, "Ver o tutorial".
    expect(find.text('Boas-vindas ao Spendle'), findsNothing);
    showWelcomeTour(tester.element(find.byType(MainScreen)));
    await tester.pumpAndSettle();
    expect(find.text('Boas-vindas ao Spendle'), findsOneWidget);
    final titles = <String>[];
    for (var i = 0; i < welcomePages.length; i++) {
      titles.add(welcomePages[i].title);
      expect(find.text(welcomePages[i].title), findsWidgets);
      await tester.tap(
        find.text(i == welcomePages.length - 1 ? 'Começar' : 'Próximo'),
      );
      await tester.pumpAndSettle();
    }
    expect(
      titles,
      containsAll(['Livre para gastar', 'Saldo', 'Reserva de emergência']),
    );
    expect(find.text('Boas-vindas ao Spendle'), findsNothing);
    expect(Tutorial.instance.welcomeSeen, isTrue);
  });

  testWidgets('o (i) do Livre para gastar mostra a conta do mês', (
    tester,
  ) async {
    await _openHome(tester);
    expect(find.text('Livre para gastar'), findsOneWidget);
    expect(find.text('Reserva Livre'), findsNothing);
    await tester.tap(find.byType(InfoButton).first);
    await tester.pumpAndSettle();
    expect(find.text('Separado para o mês'), findsOneWidget);
    expect(find.textContaining('600,00'), findsOneWidget);
    expect(find.textContaining('150,00'), findsOneWidget);
    expect(find.textContaining('450,00'), findsWidgets);
    await tester.tap(find.text('Entendi'));
    await tester.pumpAndSettle();
    expect(find.text('Separado para o mês'), findsNothing);
  });

  testWidgets('sem valor separado, o (i) explica como definir', (tester) async {
    await _openHome(tester, reserve: 0);
    await tester.tap(find.byType(InfoButton).first);
    await tester.pumpAndSettle();
    expect(find.textContaining('Toque no lápis para definir'), findsOneWidget);
    expect(find.text('Separado para o mês'), findsNothing);
  });

  testWidgets('o (i) do Saldo mostra renda menos as contas', (tester) async {
    await _openHome(tester);
    await tester.tap(find.byType(InfoButton).last);
    await tester.pumpAndSettle();
    expect(find.text('Renda do mês'), findsOneWidget);
    expect(find.textContaining('4.000,00'), findsOneWidget);
    expect(find.textContaining('2.300,00'), findsOneWidget);
    // 4.000 - 2.300 - 150 = 1.550
    expect(find.textContaining('1.550,00'), findsWidgets);
  });

  testWidgets('a primeira dica da tela inicial é a do Livre para gastar', (
    tester,
  ) async {
    // Quem já viu a apresentação do Início, numa abertura nova do app.
    await _openHome(
      tester,
      prefs: {
        'tutorial.about_you_seen': true,
        'tutorial.intros_seen': [TabIntro.home.name],
      },
    );
    expect(find.textContaining('menos os gastos avulsos'), findsOneWidget);
    // Uma dica por abertura: fechar esta não traz a próxima agora.
    await tester.tap(find.text('Entendi'));
    await tester.pumpAndSettle();
    expect(find.textContaining('menos os gastos avulsos'), findsNothing);
    expect(find.text('Despesas mensais e gastos avulsos'), findsNothing);
  });

  group('apresentação das abas', () {
    testWidgets('primeira vez: só o Início se apresenta, com animação', (
      tester,
    ) async {
      await _openHome(tester, prefs: {});
      expect(find.byType(TabIntroPanel), findsOneWidget);
      expect(find.byType(TabIntroAnimation), findsOneWidget);
      expect(
        find.text('O que entra, o que sai e quanto sobra no mês.'),
        findsOneWidget,
      );
      // Nada do tour de várias telas nem das dicas ao mesmo tempo.
      expect(find.text('Boas-vindas ao Spendle'), findsNothing);
      expect(find.textContaining('menos os gastos avulsos'), findsNothing);

      await tester.tap(find.text('Entendi'));
      await tester.pumpAndSettle();
      expect(find.byType(TabIntroPanel), findsNothing);
      expect(Tutorial.instance.shouldShowIntro(TabIntro.home), isFalse);
      // A animação já mostrou o deslizar e o segurar: essas dicas não
      // repetem, e nenhuma dica aparece nesta mesma abertura.
      expect(Tutorial.instance.shouldShow(SpendleTip.swipeTabs), isFalse);
      expect(Tutorial.instance.shouldShow(SpendleTip.longPress), isFalse);
      expect(Tutorial.instance.shouldShow(SpendleTip.freeToSpend), isTrue);
      expect(find.textContaining('menos os gastos avulsos'), findsNothing);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList('tutorial.intros_seen'), ['home']);
    });

    testWidgets('cada aba se apresenta na primeira visita, uma vez', (
      tester,
    ) async {
      await _openHome(
        tester,
        prefs: {
          'tutorial.about_you_seen': true,
          'tutorial.intros_seen': [TabIntro.home.name],
        },
      );
      expect(find.byType(TabIntroPanel), findsNothing);

      await tester.tap(find.text('Compras'));
      await tester.pumpAndSettle();
      expect(
        find.text('Uma lista para cada mercado, com os preços de lá.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Entendi'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Vales'));
      await tester.pumpAndSettle();
      expect(find.textContaining('saem do saldo do vale'), findsOneWidget);
      await tester.tap(find.text('Entendi'));
      await tester.pumpAndSettle();

      // Voltar a uma aba já vista não mostra de novo.
      await tester.tap(find.text('Compras'));
      await tester.pumpAndSettle();
      expect(find.byType(TabIntroPanel), findsNothing);

      await tester.tap(find.text('Planejar'));
      await tester.pumpAndSettle();
      // Uma apresentação por vez, só a da aba aberta.
      expect(find.byType(TabIntroPanel), findsOneWidget);
      expect(
        find.text('Metas, financiamentos, férias e 13º num lugar só.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Entendi'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Ajustes'));
      await tester.pumpAndSettle();
      expect(find.byType(TabIntroPanel), findsOneWidget);
      expect(find.textContaining('o tour completo ficam aqui'), findsOneWidget);
      await tester.tap(find.text('Entendi'));
      await tester.pumpAndSettle();
      expect(Tutorial.instance.shouldShowIntro(TabIntro.settings), isFalse);
    });

    testWidgets('Mostrar as dicas de novo traz as apresentações de volta', (
      tester,
    ) async {
      await _openHome(tester);
      await tester.tap(find.text('Ajustes'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Mostrar as dicas de novo'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      // Sobe mais um pouco, para a linha sair de trás da barra de baixo.
      await tester.drag(find.byType(Scrollable).last, const Offset(0, -300));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mostrar as dicas de novo'));
      await tester.pumpAndSettle();
      for (final intro in TabIntro.values) {
        expect(Tutorial.instance.shouldShowIntro(intro), isTrue);
      }
      await tester.tap(find.text('Início'));
      await tester.pumpAndSettle();
      expect(find.byType(TabIntroPanel), findsOneWidget);
    });

    for (final touch in [true, false]) {
      testWidgets('todas as simulações tocam até o fim sem erro '
          '(${touch ? 'celular' : 'computador'})', (tester) async {
        for (final intro in TabIntro.values) {
          await tester.pumpWidget(
            MaterialApp(
              theme: SpendleColors.byId('default').toThemeData(),
              home: Scaffold(
                body: Center(
                  child: SizedBox(
                    width: 360,
                    child: TabIntroPanel(intro: intro, touch: touch),
                  ),
                ),
              ),
            ),
          );
          // Passa por todas as cenas, quadro a quadro.
          for (var i = 0; i < 400; i++) {
            await tester.pump(const Duration(milliseconds: 100));
          }
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: intro.name);
          expect(find.text(tr(intro.title)), findsWidgets);
        }
      });
    }

    test('no computador, a troca de aba é um clique e não há segurar', () {
      final touch = introScenes(TabIntro.home, touch: true);
      final mouse = introScenes(TabIntro.home, touch: false);
      expect(touch.map((s) => s.caption), [
        'Toque no + para lançar',
        'Deslize para trocar de aba',
        'Deslize o mês para trocar',
        'Segure para marcar várias',
        'Toque no (i) para ver a conta',
      ]);
      expect(mouse.map((s) => s.caption), [
        'Toque no + para lançar',
        'Toque na aba para trocar',
        'Use as setas para trocar o mês',
        'Toque no (i) para ver a conta',
      ]);
    });
  });

  testWidgets('reserva de emergência: definir, guardar e usar', (tester) async {
    final repo = await _openHome(tester);
    await tester.tap(find.text('Planejar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reserva de emergência'));
    await tester.pumpAndSettle();
    // Tela própria, fora de Metas.
    expect(find.byType(EmergencyFundScreen), findsOneWidget);
    expect(find.text('Sua reserva'), findsOneWidget);
    // 6 meses de R$ 2.300,00
    expect(find.textContaining('13.800,00'), findsOneWidget);

    await tester.tap(find.text('Definir meta'));
    await tester.pumpAndSettle();
    // A sugestão já vem preenchida.
    expect(find.textContaining('13.800,00'), findsWidgets);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    final fund = (await repo.emergencyFunds.watchAll().first).single;
    expect(fund.targetCents, 1380000);
    Future<List<EmergencyMove>> moves() => repo.emergencyMoves.watchAll().first;
    expect(await moves(), isEmpty);

    Future<void> move(String button, String value) async {
      await tester.tap(find.text(button));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextField).last,
        '${formatCents(0)}$value',
      );
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
    }

    await move('Guardar', '690000');
    expect((await moves()).single.amountCents, 690000);
    expect((await moves()).single.month, YearMonth.now());
    expect(find.text('50%'), findsOneWidget);
    expect(find.text('Cobre 3 meses das suas contas'), findsOneWidget);
    expect(find.textContaining('saiu do Saldo para cá'), findsOneWidget);

    // Usar mais do que tem só tira o que tem.
    await move('Usar', '1000000');
    final all = await moves();
    expect(all.map((m) => m.amountCents), containsAll([690000, -690000]));
    expect(all.fold<int>(0, (s, m) => s + m.amountCents), 0);
  });

  testWidgets('Metas não mostra mais a reserva de emergência', (tester) async {
    await _openHome(tester);
    await tester.tap(find.text('Planejar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Metas'));
    await tester.pumpAndSettle();
    expect(find.byType(GoalsScreen), findsOneWidget);
    expect(find.byType(EmergencyFundCard), findsNothing);
    expect(find.text('Definir meta'), findsNothing);
  });

  testWidgets('o valor guardado aparece na tela da reserva', (tester) async {
    final repo = await _openHome(tester);
    final now = YearMonth.now();
    // Guardado antes da mudança, em dois meses: nada se perde.
    await repo.emergencyFunds.upsert(
      EmergencyFund(id: 'u', targetCents: 1380000),
    );
    await repo.emergencyMoves.upsert(
      EmergencyMove(id: 'a', month: now.addMonths(-1), amountCents: 400000),
    );
    await repo.emergencyMoves.upsert(
      EmergencyMove(id: 'b', month: now, amountCents: 290000),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Planejar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reserva de emergência'));
    await tester.pumpAndSettle();
    expect(find.textContaining('6.900,00'), findsOneWidget);
    expect(find.text('50%'), findsOneWidget);
  });

  testWidgets('o que vai para a reserva sai do Saldo do mês', (tester) async {
    final repo = await _openHome(tester);
    final now = YearMonth.now();
    await repo.emergencyMoves.upsert(
      EmergencyMove(id: 'm1', month: now, amountCents: 30000),
    );
    // Outro mês não mexe neste. (Um mês anterior passaria a sobra dele
    // para este: ver month_carry_test.dart.)
    await repo.emergencyMoves.upsert(
      EmergencyMove(id: 'm2', month: now.addMonths(1), amountCents: 99900),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(InfoButton).last);
    await tester.pumpAndSettle();
    expect(find.text('Guardado na reserva de emergência'), findsOneWidget);
    // 4.000 - 2.300 - 150 - 300 = 1.250
    expect(find.textContaining('1.250,00'), findsWidgets);
  });

  test('usar da reserva devolve ao Saldo do mês', () {
    final month = YearMonth(2026, 12);
    MonthSummary at(int saved) => MonthSummary.compute(
      month: month,
      settings: const UserSettings(id: 'u', salaryCents: 400000),
      allExpenses: const [],
      allOneOffs: const [],
      vouchers: const [],
      allVoucherExpenses: const [],
      emergencySaved: saved,
    );
    expect(at(0).balance, 400000);
    expect(at(50000).balance, 350000);
    expect(at(-20000).balance, 420000);
    expect(at(50000).emergencySaved, 50000);
  });
}
