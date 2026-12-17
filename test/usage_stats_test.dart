import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendle/app.dart';
import 'package:spendle/core/month_summary.dart';
import 'package:spendle/core/usage_stats.dart';
import 'package:spendle/core/year_month.dart';
import 'package:spendle/data/models/models.dart';
import 'package:spendle/data/repositories/spendle_repository.dart';
import 'package:spendle/features/settings/usage_stats_screen.dart';
import 'package:spendle/state/providers.dart';
import 'package:spendle/state/usage_stats_providers.dart';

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
      expect(json['mes'], '2026-11');
      expect(json['renda'], '4mil_7mil');
      final weight = json['peso_na_renda']! as Map;
      expect(weight['despesas_fixas'], '30-35'); // 1.544,90 de 5.000
      expect(weight['parcelas'], '10-15'); // 500 de 5.000
      expect(weight['avulsos'], '10-15'); // 500 de 5.000
      expect(weight['delivery'], '5-10'); // iFood: 300 de 5.000
      expect(weight['assinaturas'], '0-5'); // Netflix: menos de 5%
      expect(weight['financiamentos'], 'nada');
      expect(json['situacao'], 'tranquilo');
      expect(json['vales'], {'uso': null, 'passou_do_valor': false});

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
      expect(stats.dismissedThisMonth, {'delivery': 1, 'rising': 1});
      expect(stats.mutedSuggestions, ['subscriptions']);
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

    test('a tela mostra cada linha em faixas', () {
      final rows = Map.fromEntries(
        describeMonthStats(build()!).map((r) => MapEntry(r.$1, r.$2)),
      );
      expect(rows['Renda do mês'], 'De 4 mil a 7 mil');
      expect(rows['Despesas fixas'], 'De 30% a 35%');
      expect(rows['Uso dos vales'], 'Sem vale');
      expect(rows['Financiamentos'], 'Nada');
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
