import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendle/app.dart';
import 'package:spendle/core/financing.dart';
import 'package:spendle/core/month_summary.dart';
import 'package:spendle/core/suggestions.dart';
import 'package:spendle/core/usage_stats.dart';
import 'package:spendle/core/year_month.dart';
import 'package:spendle/data/models/models.dart';
import 'package:spendle/data/repositories/spendle_repository.dart';
import 'package:spendle/features/auth/auth.dart';
import 'package:spendle/features/settings/usage_stats_ask.dart';
import 'package:spendle/features/settings/usage_stats_screen.dart';
import 'package:spendle/state/providers.dart';
import 'package:spendle/state/usage_stats_providers.dart';
import 'package:spendle/ui/widgets/form_help.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show GoTrueClient;

/// Estatísticas de uso: resumo do mês em faixas, calculado no aparelho, e a
/// escolha de ajudar, desligada por padrão. Nada é enviado.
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

  group('faixas', () {
    test('renda', () {
      expect(incomeBand(0), 'sem_renda');
      expect(incomeBand(200000), 'ate_2mil');
      expect(incomeBand(200001), '2mil_4mil');
      expect(incomeBand(500000), '4mil_7mil');
      expect(incomeBand(1500000), '12mil_20mil');
      expect(incomeBand(9000000), 'mais_20mil');
    });

    test('peso na renda, de 5% em 5%', () {
      expect(percentBand(0, 500000), 0);
      expect(percentBand(24000, 500000), 0); // 4,8%
      expect(percentBand(150000, 500000), 30);
      expect(percentBand(174999, 500000), 30);
      expect(percentBand(900000, 500000), 100);
      expect(percentBand(100, 0), isNull);
      expect(percentBand(-35000, 500000, step: 10, min: -100), -10);
    });

    test('peso como texto, com nada separado de pouco', () {
      expect(weightBand(0, 500000), 'nada');
      expect(weightBand(100, 500000), '0-5');
      expect(weightBand(150000, 500000), '30-35');
      expect(weightBand(900000, 500000), '100+');
      expect(weightBand(80, 100, step: 10, max: 150), '80-90');
      expect(weightBand(100, 0), isNull);
    });

    test('quantidade', () {
      expect(countBand(0), 0);
      expect(countBand(5), 1);
      expect(countBand(6), 6);
      expect(countBand(20), 11);
      expect(countBand(300), 21);
    });

    test('reserva perto do sugerido', () {
      ReserveFit fit(int s, int g) =>
          reserveFit(suggestedCents: s, savedCents: g);
      expect(fit(0, 5000), ReserveFit.noSuggestion);
      expect(fit(10000, 0), ReserveFit.none);
      expect(fit(10000, 4000), ReserveFit.below);
      expect(fit(10000, 10000), ReserveFit.near);
      expect(fit(10000, 20000), ReserveFit.above);
    });
  });

  group('resumo do mês', () {
    const month = YearMonth(2026, 11);
    const settings = UserSettings(id: 'u', salaryCents: 500000);
    final expenses = [
      Expense(
        id: 'aluguel',
        name: 'Aluguel Rua das Flores',
        amountCents: 150000,
        startMonth: const YearMonth(2026, 1),
      ),
      Expense(
        id: 'netflix',
        name: 'Netflix',
        amountCents: 4490,
        startMonth: const YearMonth(2026, 1),
      ),
      Expense(
        id: 'tv',
        name: 'TV',
        amountCents: 50000,
        startMonth: const YearMonth(2026, 10),
        installments: 10,
      ),
    ];
    final oneOffs = [
      OneOffExpense(id: 'a', month: month, name: 'iFood', amountCents: 30000),
      OneOffExpense(
        id: 'b',
        month: month,
        name: 'Presente da Ana',
        amountCents: 20000,
      ),
    ];
    MonthSummary summaryFor(YearMonth m) => MonthSummary.compute(
      month: m,
      settings: settings,
      allExpenses: expenses,
      allOneOffs: oneOffs,
      vouchers: const [],
      allVoucherExpenses: const [],
    );

    MonthStats? build({List<String> dismissed = const []}) => buildMonthStats(
      month: month,
      summaryFor: summaryFor,
      netSalaryCents: settings.salaryCents,
      currency: 'BRL',
      suggestionLevel: 'light',
      mutedSuggestions: const ['subscriptions'],
      dismissedSuggestions: dismissed,
    );

    test('só faixas, sem nomes nem valores exatos', () {
      final stats = build()!;
      final json = stats.toJson();
      expect(json['versao'], 2);
      expect(json['mes'], '2026-11');
      expect((json['salario']! as Map)['renda'], '4mil_7mil');
      final month = json['mes_gastos']! as Map;
      final weight = month['peso_na_renda']! as Map;
      expect(weight['despesas_fixas'], '30-35'); // 1.544,90 de 5.000
      expect(weight['parcelas'], '10-15'); // 500 de 5.000
      expect(weight['avulsos'], '10-15'); // 500 de 5.000
      expect(weight['delivery'], '5-10'); // iFood: 300 de 5.000
      expect(weight['assinaturas'], '0-5'); // Netflix: menos de 5%
      expect(weight['financiamentos'], 'nada');
      expect(month['gastou_da_renda'], '50-55'); // 2.544,90 de 5.000
      expect(month['situacao'], 'tranquilo');
      expect(json['vales'], {
        'quantidade': 0,
        'valor_na_renda': null,
        'uso': null,
        'passou_do_valor': false,
      });
      expect(json['financiamentos'], isEmpty);

      final text = jsonEncode(json);
      for (final secret in [
        'Aluguel',
        'Flores',
        'Netflix',
        'iFood',
        'Ana',
        '150000',
        '4490',
        '500000',
      ]) {
        expect(text, isNot(contains(secret)), reason: secret);
      }
    });

    test('das sugestões dispensadas, só o tipo e a conta deste mês', () {
      final stats = build(
        dismissed: [
          'delivery:2026-11',
          'rising:presente da ana:2026-11',
          'delivery:2026-10',
          'subscriptions:2:6680',
        ],
      )!;
      expect(stats.suggestions.keys, [
        for (final k in SuggestionKind.values) k.code,
      ]);
      expect(stats.suggestions['delivery']!.dismissed, 1);
      expect(stats.suggestions['rising']!.dismissed, 1);
      expect(stats.suggestions['small']!.dismissed, 0);
      expect(stats.suggestions['subscriptions']!.muted, isTrue);
      expect(stats.suggestions['delivery']!.muted, isFalse);
      for (final s in stats.suggestions.values) {
        expect(['nao', 'fraca', 'media', 'forte'], contains(s.shown));
      }
      expect(jsonEncode(stats.toJson()), isNot(contains('presente')));
    });

    test('mês sem renda nem gastos não tem resumo', () {
      expect(
        buildMonthStats(
          month: month,
          summaryFor: (m) => MonthSummary.compute(
            month: m,
            settings: const UserSettings(id: 'u'),
            allExpenses: const [],
            allOneOffs: const [],
            vouchers: const [],
            allVoucherExpenses: const [],
          ),
          netSalaryCents: 0,
          currency: 'BRL',
          suggestionLevel: 'light',
        ),
        isNull,
      );
    });

    test('a tela mostra cada grupo com a regra que ele ajusta', () {
      final groups = describeMonthStats(build()!);
      expect(groups.map((g) => g.title), [
        for (final (title, _) in statsTopics()) title,
      ]);
      for (final g in groups) {
        expect(g.purpose, startsWith('Ajuda a ajustar'));
        expect(g.rows, isNotEmpty);
      }
      final rows = {
        for (final g in groups)
          for (final (label, value) in g.rows) label: value,
      };
      expect(rows['Renda do mês'], 'De 4 mil a 7 mil');
      expect(rows['Despesas fixas'], 'De 30% a 35%');
      expect(rows['Vales'], 'Sem vale');
      expect(rows['Financiamentos'], 'Nenhum no mês');
      expect(
        rows['Líquido perto do calculado pelo bruto'],
        'Sem dados para comparar',
      );
      expect(rows['13º lançado'], 'Não');
    });
  });

  group('números para ajustar as contas', () {
    const month = YearMonth(2026, 11);

    MonthSummary summary(
      YearMonth m, {
      int salary = 500000,
      List<Expense> expenses = const [],
      List<OneOffExpense> oneOffs = const [],
      List<Financing> financings = const [],
      List<Voucher> vouchers = const [],
      List<VoucherExpense> voucherExpenses = const [],
      List<EmergencyMove> moves = const [],
    }) => MonthSummary.compute(
      month: m,
      settings: UserSettings(id: 'u', salaryCents: salary),
      allExpenses: expenses,
      allOneOffs: oneOffs,
      vouchers: vouchers,
      allVoucherExpenses: voucherExpenses,
      allFinancings: financings,
      emergencySaved: moves
          .where((x) => x.month == m)
          .fold<int>(0, (t, x) => t + x.amountCents),
    );

    test('diferença entre o informado e o calculado', () {
      String? d(int a, int b) => diffBand(informedCents: a, computedCents: b);
      expect(d(1000, 1000), 'igual');
      expect(d(1015, 1000), 'igual');
      expect(d(950, 1000), 'menor_2_10');
      expect(d(800, 1000), 'menor_10+');
      expect(d(1080, 1000), 'maior_2_10');
      expect(d(1300, 1000), 'maior_10+');
      expect(d(0, 1000), isNull);
      expect(d(1000, 0), isNull);
    });

    test('meses de contas, juros ao ano e prazo', () {
      expect(monthsBand(0, 100), 'nada');
      expect(monthsBand(50, 100), 'menos_1');
      expect(monthsBand(300, 100), '3_6');
      expect(monthsBand(600, 100), '6_12');
      expect(monthsBand(1200, 100), '12_mais');
      expect(monthsBand(100, 0), isNull);
      expect(rateBand(11, RatePeriod.year), '10_12');
      expect(rateBand(1, RatePeriod.month), '12_16'); // 12,7% ao ano
      expect(rateBand(2, RatePeriod.month), '25_40'); // 26,8% ao ano
      expect(rateBand(5, RatePeriod.year), 'ate_8');
      expect(termBand(48), '2_5');
      expect(termBand(360), '20_35');
      expect(termBand(420), '20_35');
      expect(termBand(480), 'mais_35');
    });

    test('líquido informado perto do calculado pelo bruto', () {
      final net = netFromGross(500000, year: 2026);
      expect(net, lessThan(500000));
      MonthStats stats(int informed) => buildMonthStats(
        month: month,
        summaryFor: (m) => summary(m, salary: informed),
        netSalaryCents: informed,
        grossSalaryCents: 500000,
        currency: 'BRL',
        suggestionLevel: 'normal',
      )!;
      expect(stats(net).netVsGross, 'igual');
      expect(stats((net * 0.85).round()).netVsGross, 'menor_10+');
    });

    test('reserva: sobra antes, quanto guardou, meta e quanto cobre', () {
      final rent = Expense(
        id: 'r',
        name: 'Aluguel',
        amountCents: 100000,
        startMonth: const YearMonth(2026, 1),
      );
      final moves = [
        EmergencyMove(
          id: '1',
          month: const YearMonth(2026, 9),
          amountCents: 300000,
        ),
        EmergencyMove(id: '2', month: month, amountCents: 200000),
        // Depois do mês não conta.
        EmergencyMove(
          id: '3',
          month: const YearMonth(2026, 12),
          amountCents: 900000,
        ),
      ];
      final stats = buildMonthStats(
        month: month,
        summaryFor: (m) => summary(m, expenses: [rent], moves: moves),
        netSalaryCents: 500000,
        currency: 'BRL',
        suggestionLevel: 'normal',
        emergencyTargetCents: 600000,
        emergencyMoves: moves,
      )!;
      // Sobrou 4.000 de 5.000 nos meses antes: a sugestão é metade da sobra.
      expect(stats.leftoverBefore, 80);
      expect(stats.reserveBasis, 'sobra');
      expect(stats.savedShare, '40-45');
      expect(stats.reserveFit, ReserveFit.near);
      expect(stats.usedReserve, isFalse);
      expect(stats.reserveGoal, '6_12'); // 6.000 de 1.000 por mês
      expect(stats.reserveCoverage, '3_6'); // 5.000 de 1.000 por mês
      final reserve = stats.toJson()['reserva']! as Map;
      expect(reserve['meta_em_meses'], '6_12');
    });

    test('financiamentos e vales sem nome nem valor', () {
      final car = Financing(
        id: 'f',
        name: 'Carro do João',
        principalCents: 6000000,
        ratePercent: 1.5,
        ratePeriod: RatePeriod.month,
        system: AmortizationSystem.sac,
        termMonths: 48,
        firstMonth: const YearMonth(2026, 1),
        extraPayments: [
          ExtraPayment(
            month: const YearMonth(2026, 6),
            amountCents: 100000,
            mode: ExtraPaymentMode.term,
          ),
        ],
      );
      final voucher = Voucher(id: 'v', name: 'VR Empresa', amountCents: 80000);
      final stats = buildMonthStats(
        month: month,
        summaryFor: (m) => summary(
          m,
          financings: [car],
          vouchers: [voucher],
          voucherExpenses: [
            VoucherExpense(
              id: 'e',
              voucherId: 'v',
              month: month,
              date: DateTime(2026, 11, 5),
              category: 'Mercado',
              name: 'Compra',
              amountCents: 90000,
            ),
          ],
        ),
        netSalaryCents: 500000,
        currency: 'BRL',
        suggestionLevel: 'normal',
        voucherCount: 1,
      )!;
      final f = stats.financings.single;
      expect(f.system, 'sac');
      expect(f.rate, '16_25'); // 19,6% ao ano
      expect(f.term, '2_5');
      expect(f.extra, 'prazo');
      expect(f.weight, isNotNull);
      expect(stats.voucherCount, 1);
      expect(stats.voucherShare, '15-20');
      expect(stats.voucherUse, '110-120');
      expect(stats.voucherOver, isTrue);
      final text = jsonEncode(stats.toJson());
      for (final secret in ['Carro', 'João', 'VR', 'Mercado', '6000000']) {
        expect(text, isNot(contains(secret)), reason: secret);
      }
    });

    test('13º e férias', () {
      final benefits = [
        const SalaryBenefit(
          id: 't',
          kind: SalaryBenefitKind.thirteenth,
          monthlyCents: 600000,
          year: 2026,
          firstInstallmentCents: 300000,
        ),
        SalaryBenefit(
          id: 'v',
          kind: SalaryBenefitKind.vacation,
          monthlyCents: 600000,
          startDate: DateTime(2026, 11, 10),
          days: 20,
          soldDays: 10,
          advance13th: true,
        ),
      ];
      final stats = buildMonthStats(
        month: month,
        summaryFor: (m) => summary(m),
        netSalaryCents: 500000,
        currency: 'BRL',
        suggestionLevel: 'normal',
        salaryBenefits: benefits,
      )!;
      expect(stats.thirteenth, isTrue);
      expect(stats.thirteenthFirst, 'igual'); // 3.000 = metade de 6.000
      expect(stats.vacation, isTrue);
      expect(stats.vacationDays, 20);
      expect(stats.vacationSold, isTrue);
      expect(stats.vacationAdvance, isTrue);

      final none = buildMonthStats(
        month: month,
        summaryFor: (m) => summary(m),
        netSalaryCents: 500000,
        currency: 'BRL',
        suggestionLevel: 'normal',
        salaryBenefits: [
          const SalaryBenefit(
            id: 't',
            kind: SalaryBenefitKind.thirteenth,
            monthlyCents: 600000,
            year: 2026,
          ),
        ],
      )!;
      expect(none.thirteenthFirst, 'nao_informada');
      expect(none.vacation, isFalse);
    });
  });

  group('escolha de ajudar', () {
    test('começa desligada, fica guardada e sai com a conta', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      container.read(usageStatsConsentProvider);
      await Future<void>.delayed(Duration.zero);
      expect(container.read(usageStatsConsentProvider).enabled, isFalse);
      expect(container.read(usageStatsConsentProvider).loaded, isTrue);

      final at = DateTime.utc(2026, 12, 17, 12);
      await container
          .read(usageStatsConsentProvider.notifier)
          .setEnabled(true, now: at);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(UsageStatsConsentNotifier.enabledKey), isTrue);
      expect(
        prefs.getString(UsageStatsConsentNotifier.changedKey),
        at.toIso8601String(),
      );

      await container.read(usageStatsConsentProvider.notifier).clearDevice();
      expect(container.read(usageStatsConsentProvider).enabled, isFalse);
      expect(prefs.getBool(UsageStatsConsentNotifier.enabledKey), isNull);
    });
  });

  group('pergunta da primeira abertura', () {
    AuthService fakeAuth() => AuthService(
      GoTrueClient(url: 'http://localhost:1', autoRefreshToken: false),
    );

    Future<WidgetRef> host(WidgetTester tester, {bool signedIn = true}) async {
      tester.view.physicalSize = const Size(390, 844) * 2;
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      late WidgetRef widgetRef;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            repositoryProvider.overrideWithValue(SpendleRepository.memory()),
            if (signedIn) authServiceProvider.overrideWithValue(fakeAuth()),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) {
                  widgetRef = ref;
                  return TextButton(
                    onPressed: () => showUsageStatsAskIfNeeded(context, ref),
                    child: const Text('abrir'),
                  );
                },
              ),
            ),
          ),
        ),
      );
      return widgetRef;
    }

    testWidgets('Participar liga a chave, e a pergunta não volta', (
      tester,
    ) async {
      final ref = await host(tester);
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      expect(find.byType(UsageStatsAsk), findsOneWidget);
      expect(find.text('Participar'), findsOneWidget);
      expect(find.text('Agora não'), findsOneWidget);
      expect(ref.read(usageStatsConsentProvider).enabled, isFalse);

      // O detalhe fica no botão de info.
      await tester.tap(find.byType(InfoButton));
      await tester.pumpAndSettle();
      expect(find.byType(UsageStatsDetails), findsOneWidget);
      for (final (title, _) in statsTopics()) {
        expect(find.text(title), findsOneWidget, reason: title);
      }
      await tester.ensureVisible(find.text('Entendi'));
      await tester.tap(find.text('Entendi'));
      await tester.pumpAndSettle();
      expect(find.byType(UsageStatsDetails), findsNothing);

      await tester.tap(find.text('Participar'));
      await tester.pumpAndSettle();
      expect(find.byType(UsageStatsAsk), findsNothing);
      expect(ref.read(usageStatsConsentProvider).enabled, isTrue);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(UsageStatsConsentNotifier.enabledKey), isTrue);
      expect(prefs.getBool(UsageStatsConsentNotifier.askedKey), isTrue);

      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      expect(find.byType(UsageStatsAsk), findsNothing);
    });

    testWidgets('Agora não deixa desligado', (tester) async {
      final ref = await host(tester);
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Agora não'));
      await tester.pumpAndSettle();
      expect(ref.read(usageStatsConsentProvider).enabled, isFalse);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(UsageStatsConsentNotifier.enabledKey), isNull);
      expect(prefs.getBool(UsageStatsConsentNotifier.askedKey), isTrue);

      // Sair da conta apaga a resposta: a próxima pessoa vê a pergunta.
      await ref.read(usageStatsConsentProvider.notifier).clearDevice();
      expect(prefs.getBool(UsageStatsConsentNotifier.askedKey), isNull);
    });

    testWidgets('sem conta não pergunta', (tester) async {
      await host(tester, signedIn: false);
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      expect(find.byType(UsageStatsAsk), findsNothing);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(UsageStatsConsentNotifier.askedKey), isNull);
    });
  });

  testWidgets('Ajustes abre a tela, mostra o resumo e liga a chave', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final repo = SpendleRepository.memory();
    await repo.expenses.upsert(
      Expense(
        id: '1',
        name: 'Aluguel',
        amountCents: 150000,
        startMonth: lastClosedMonth(),
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [repositoryProvider.overrideWithValue(repo)],
        child: const SpendleApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ajustes'));
    await tester.pumpAndSettle();
    // Fica junto de "Baixar meus dados", em "Seus dados e a conta".
    final group = find.text('Seus dados e a conta');
    await tester.scrollUntilVisible(
      group,
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(group);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ajudar a melhorar o Spendle'));
    await tester.pumpAndSettle();

    expect(find.byType(UsageStatsScreen), findsOneWidget);
    expect(find.textContaining('Por enquanto nada é enviado'), findsOneWidget);
    expect(find.text('Começa desligado'), findsOneWidget);
    expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
    await tester.scrollUntilVisible(
      find.text('Renda do mês'),
      100,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Renda do mês'), findsOneWidget);
    expect(find.text('Aluguel'), findsNothing);

    await tester.scrollUntilVisible(
      find.byType(Switch),
      -100,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(find.text('Ligado neste aparelho'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(UsageStatsConsentNotifier.enabledKey), isTrue);
  });
}
