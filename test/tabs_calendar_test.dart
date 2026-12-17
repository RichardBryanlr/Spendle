import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendle/core/money.dart';
import 'package:spendle/core/year_month.dart';
import 'package:spendle/core/month_summary.dart';
import 'package:spendle/data/models/models.dart';
import 'package:spendle/data/repositories/supabase_table_repository.dart';
import 'package:spendle/features/calendar/calendar_sheet.dart';
import 'package:spendle/features/expenses/installment_value.dart';
import 'package:spendle/features/home/main_screen.dart';
import 'package:spendle/state/providers.dart';
import 'package:spendle/ui/theme/spendle_theme.dart';

import 'mobile_shell_test.dart' show field;
import 'usability_test.dart' show openPhone;

void main() {
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await initializeDateFormatting('pt_BR');
  });
  setUp(
    () => SharedPreferences.setMockInitialValues({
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

  group('abas', () {
    testWidgets('o app abre em Gastos Avulsos', (tester) async {
      MainScreen.startTab = 1;
      addTearDown(() => MainScreen.startTab = 0);
      await openPhone(tester);
      expect(find.text('Nenhum gasto avulso neste mês'), findsOneWidget);
      expect(find.text('Internet'), findsNothing);
    });

    testWidgets('arrastar a lista troca de aba e não de mês', (tester) async {
      await openPhone(tester);
      final now = YearMonth.now();
      await tester.fling(find.text('Internet'), const Offset(-200, 0), 800);
      await tester.pumpAndSettle();
      expect(find.text('Nenhum gasto avulso neste mês'), findsOneWidget);
      expect(find.text(now.shortLabel()), findsOneWidget);

      // Na última aba, arrastar mais para a esquerda não faz nada.
      await tester.fling(
        find.text('Nenhum gasto avulso neste mês'),
        const Offset(-200, 0),
        800,
      );
      await tester.pumpAndSettle();
      expect(find.text('Nenhum gasto avulso neste mês'), findsOneWidget);

      await tester.fling(
        find.text('Nenhum gasto avulso neste mês'),
        const Offset(200, 0),
        800,
      );
      await tester.pumpAndSettle();
      expect(find.text('Internet'), findsOneWidget);
      expect(find.text(now.shortLabel()), findsOneWidget);
    });

    testWidgets('a aba Gastos Avulsos tem fundo escuro', (tester) async {
      await openPhone(tester);
      await tester.tap(find.text('Gastos Avulsos'));
      await tester.pumpAndSettle();
      final colors = SpendleColors.of(
        tester.element(find.text('Nenhum gasto avulso neste mês')),
      );
      expect(colors.brightness, Brightness.dark);
    });

    test('o fundo escuro dos avulsos lê bem em todos os temas', () {
      for (final t in SpendleColors.all) {
        final c = t.oneOffColors;
        String why(String what) => '${t.id}: $what';
        expect(c.brightness, Brightness.dark, reason: why('escuro'));
        expect(
          SpendleColors.contrastOf(c.text, c.area),
          greaterThanOrEqualTo(4.5),
          reason: why('texto na área'),
        );
        expect(
          SpendleColors.contrastOf(c.text, c.window),
          greaterThanOrEqualTo(4.5),
          reason: why('texto na janela'),
        );
        expect(
          SpendleColors.contrastOf(c.text2, c.area),
          greaterThanOrEqualTo(3),
          reason: why('texto secundário na área'),
        );
        expect(
          SpendleColors.contrastOf(c.onAccent, c.accent),
          greaterThanOrEqualTo(4.5),
          reason: why('texto no destaque'),
        );
        expect(
          SpendleColors.contrastOf(c.icons1, c.mainButtons),
          greaterThanOrEqualTo(4.5),
          reason: why('ícone no botão principal'),
        );
        // Temas claros sem gêmeo escuro: a paleta escura é calculada aqui.
        final derived = t.brightness == Brightness.light && c.id == t.id;
        for (final bg in [c.area, c.window]) {
          expect(
            SpendleColors.contrastOf(c.icons2, bg),
            greaterThanOrEqualTo(derived ? 4.5 : 3),
            reason: why('círculo de pago'),
          );
        }
      }
    });

    test('o quadro dos dois lados leva o tom do tema, não cinza', () {
      // Roxo pegava a área cinza do Roxo escuro nos avulsos e a cinza clara
      // dele mesmo nas mensais; o quadro destoava da tela toda roxa.
      double hueGap(Color a, Color b) {
        final d = (HSLColor.fromColor(a).hue - HSLColor.fromColor(b).hue).abs();
        return d > 180 ? 360 - d : d;
      }

      for (final id in ['default', 'sakura', 'lima_claro']) {
        final t = SpendleColors.byId(id);
        for (final area in [t.oneOffColors.area, t.monthlyColors.area]) {
          final hsl = HSLColor.fromColor(area);
          expect(hsl.saturation, greaterThan(0.2), reason: '$id: não cinza');
          expect(hueGap(area, t.mainButtons), lessThan(20), reason: id);
        }
      }
      // O Roxo continua com os botões do Roxo escuro nos avulsos.
      final roxo = SpendleColors.byId('default').oneOffColors;
      expect(roxo.mainButtons, const Color(0xFF6200EE));
      // Fundos já tingidos ficam como estavam.
      expect(
        SpendleColors.byId('musgo_lima').oneOffColors.area,
        SpendleColors.byId('musgo_noturno').area,
      );
    });

    test('despesas mensais: um tom mais clara que avulsos e lê bem', () {
      for (final t in SpendleColors.all) {
        final c = t.monthlyColors;
        String why(String what) => '${t.id}: $what';
        // Os temas claros ficam como já eram, só a área cinza ganha o tom
        // do tema (Roxo, Sakura), e o texto continua lendo bem nela.
        if (t.brightness == Brightness.light) {
          if (HSLColor.fromColor(t.area).saturation >= 0.12) {
            expect(c, same(t), reason: why('igual ao tema'));
          } else {
            expect(c.area, isNot(t.area), reason: why('área no tom'));
            expect(
              SpendleColors.contrastOf(c.text, c.area),
              greaterThanOrEqualTo(4.5),
              reason: why('texto na área'),
            );
          }
          continue;
        }
        final mensal = c.area.computeLuminance();
        final avulso = t.oneOffColors.area.computeLuminance();
        expect(mensal, greaterThan(avulso), reason: why('mais clara'));
        expect(mensal, lessThan(0.3), reason: why('sem virar tema claro'));
        expect(c.brightness, Brightness.dark, reason: why('ainda escuro'));
        expect(
          SpendleColors.contrastOf(c.text, c.area),
          greaterThanOrEqualTo(4.5),
          reason: why('texto na área'),
        );
        expect(
          SpendleColors.contrastOf(c.text2, c.area),
          greaterThanOrEqualTo(4.5),
          reason: why('texto secundário na área'),
        );
        expect(
          SpendleColors.contrastOf(c.icons2, c.area),
          greaterThanOrEqualTo(3),
          reason: why('círculo de pago'),
        );
      }
    });

    testWidgets('num tema escuro, Despesas mensais é mais clara que avulsos', (
      tester,
    ) async {
      final repo = await openPhone(tester);
      await repo.settings.upsert(
        const UserSettings(id: 'local', themeName: 'musgo_noturno'),
      );
      await tester.pumpAndSettle();
      final mensal = SpendleColors.of(tester.element(find.text('Internet')))
          .area
          .computeLuminance();
      await tester.tap(find.text('Gastos Avulsos'));
      await tester.pumpAndSettle();
      final avulso = SpendleColors.of(
        tester.element(find.text('Nenhum gasto avulso neste mês')),
      ).area.computeLuminance();
      expect(mensal, greaterThan(avulso));
    });
  });

  group('calendário', () {
    test('junta avulsos, vales e compras com dia, só do espaço aberto', () {
      final month = YearMonth(2026, 12);
      final list = calendarEntries(
        month: month,
        oneOffs: [
          OneOffExpense(
            id: 'a',
            month: month,
            name: 'Pão de Mel',
            amountCents: 3690,
            spentOn: DateTime(2026, 12, 15),
          ),
          OneOffExpense(id: 'b', month: month, name: 'Sem dia', amountCents: 1),
          OneOffExpense(
            id: 'c',
            month: month,
            name: 'Da empresa',
            amountCents: 5,
            companyId: 'padaria',
            spentOn: DateTime(2026, 12, 15),
          ),
        ],
        voucherExpenses: [
          VoucherExpense(
            id: 'v',
            month: month,
            date: DateTime(2026, 12, 3),
            category: 'Mercado',
            name: 'Feira',
            amountCents: 4550,
          ),
        ],
        expenses: [
          Expense(
            id: 'e',
            name: 'Geladeira',
            amountCents: 30000,
            startMonth: month.next,
            installments: 10,
            purchaseDate: DateTime(2026, 12, 20),
          ),
        ],
      );
      expect(list.map((e) => e.name), ['Feira', 'Pão de Mel', 'Geladeira']);
      expect(list.last.amountCents, 300000);
      expect(list.last.installments, 10);
    });

    testWidgets(
      'tocar no mês abre o calendário, e "Ver este mês" leva ao mês',
      (tester) async {
        await openPhone(tester);
        final now = YearMonth.now();
        await tester.tap(find.text(now.shortLabel()));
        await tester.pumpAndSettle();
        expect(find.text('Calendário'), findsOneWidget);

        await tester.tap(find.byTooltip('Próximo mês').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Ver este mês'));
        await tester.pumpAndSettle();
        expect(find.text('Calendário'), findsNothing);
        expect(find.text(now.next.shortLabel()), findsOneWidget);
      },
    );
  });

  group('último cartão', () {
    test('vira o padrão do gasto novo no mesmo espaço', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(lastCardsProvider.notifier);
      notifier.remember(null, 'nubank');
      notifier.remember('padaria', 'pj');
      notifier.remember(null, null); // "Sem cartão" não apaga
      expect(container.read(lastCardsProvider), {
        'pessoal': 'nubank',
        'padaria': 'pj',
      });
      await Future<void>.delayed(Duration.zero);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('expenses.lastCard.pessoal'), 'nubank');
    });

    testWidgets('o painel do gasto novo já vem com o último cartão', (
      tester,
    ) async {
      final repo = await openPhone(tester);
      await repo.cards.upsert(const SpendleCard(id: 'n', name: 'Nubank'));
      await repo.cards.upsert(const SpendleCard(id: 'i', name: 'Itaú'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Gastos Avulsos'));
      await tester.pumpAndSettle();

      Future<void> add(String name, {String? pick}) async {
        await tester.tap(find.byTooltip('Adicionar gasto avulso'));
        await tester.pumpAndSettle();
        await tester.enterText(field('Ex.: Cinema'), name);
        await tester.enterText(field(formatCents(0)), '${formatCents(0)}1000');
        if (pick != null) {
          await tester.tap(find.text('Sem cartão definido'));
          await tester.pumpAndSettle();
          await tester.tap(find.text(pick).last);
          await tester.pumpAndSettle();
        }
      }

      await add('Cinema', pick: 'Itaú');
      await tester.tap(find.text('Adicionar'));
      await tester.pumpAndSettle();

      await add('Pipoca');
      // Já veio com o Itaú, sem escolher.
      expect(find.text('Itaú'), findsWidgets);
      await tester.tap(find.text('Adicionar'));
      await tester.pumpAndSettle();
      final all = await repo.oneOffs.watchAll().first;
      expect(all.firstWhere((o) => o.name == 'Pipoca').cardId, 'i');
    });

    testWidgets('o último cartão salvo já vale no primeiro gasto do dia', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'expenses.lastCard.pessoal': 'n',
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
      });
      final repo = await openPhone(tester);
      await repo.cards.upsert(const SpendleCard(id: 'n', name: 'Nubank'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Gastos Avulsos'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Adicionar gasto avulso'));
      await tester.pumpAndSettle();
      expect(find.text('Sem cartão definido'), findsNothing);
      expect(find.text('Nubank'), findsWidgets);
    });
  });

  group('parcelado pelo total', () {
    test('divide o total e a última parcela fica com o que sobra', () {
      expect(installmentFromTotal(100000, 10), 10000);
      expect(lastInstallmentFromTotal(100000, 10), 10000);
      expect(installmentFromTotal(10000, 3), 3333);
      expect(lastInstallmentFromTotal(10000, 3), 3334);
      expect(installmentFromTotal(5000, 1), 5000);
    });

    test('as parcelas do mês somam exatamente o total', () {
      final start = YearMonth(2027, 1);
      final e = Expense(
        id: 'g',
        name: 'Geladeira',
        amountCents: installmentFromTotal(100000, 3),
        startMonth: start,
        installments: 3,
        totalCents: 100000,
      );
      final months = [for (var i = 0; i < 3; i++) start.addMonths(i)];
      expect(months.map(e.amountIn), [33333, 33333, 33334]);
      var sum = 0;
      for (final m in months) {
        sum += MonthSummary.compute(
          month: m,
          settings: const UserSettings(id: 'u'),
          allExpenses: [e],
          allOneOffs: const [],
          vouchers: const [],
          allVoucherExpenses: const [],
        ).expensesTotal;
      }
      expect(sum, 100000);
    });

    test('mudar a parcela ou as parcelas desfaz o total', () {
      final e = Expense(
        id: 'g',
        name: 'Geladeira',
        amountCents: 33333,
        startMonth: YearMonth(2027, 1),
        installments: 3,
        totalCents: 100000,
      );
      expect(e.copyWith(name: 'Fogão').totalCents, 100000);
      expect(e.copyWith(amountCents: 33333).totalCents, 100000);
      expect(e.copyWith(amountCents: 30000).totalCents, isNull);
      expect(e.copyWith(installments: 4).totalCents, isNull);
      expect(e.toMap()['total_cents'], 100000);
      expect(Expense.fromMap(e.toMap()).totalCents, 100000);
      expect(
        e.copyWith(clearTotal: true).toMap(),
        isNot(contains('total_cents')),
      );
    });

    test('sem a migração, grava sem a coluna nova', () {
      const row = {'id': 'g', 'total_cents': 100000};
      expect(
        SupabaseTableRepository.missingOptionalColumns(
          row,
          "Could not find the 'total_cents' column of 'expenses' in the "
          'schema cache',
        ),
        {'total_cents'},
      );
      expect(
        SupabaseTableRepository.missingOptionalColumns(
          row,
          'permission denied',
        ),
        isEmpty,
      );
    });

    testWidgets('digitar o total da dívida lança a parcela certa', (
      tester,
    ) async {
      final repo = await openPhone(tester);
      await tester.tap(find.byTooltip('Adicionar despesa'));
      await tester.pumpAndSettle();
      await tester.enterText(field('Ex.: Internet'), 'Geladeira');
      await tester.enterText(field(formatCents(0)), '${formatCents(0)}100000');
      await tester.enterText(field('1'), '3');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Total da dívida'));
      await tester.pumpAndSettle();
      expect(find.text('Valor total da dívida'), findsOneWidget);
      expect(
        find.textContaining(
          '2x de ${formatCents(33333)} e a última de ${formatCents(33334)}',
        ),
        findsOneWidget,
      );
      // A dica de compras parceladas ocupa espaço no painel.
      await tester.ensureVisible(find.text('Adicionar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Adicionar'));
      await tester.pumpAndSettle();
      final all = await repo.expenses.watchAll().first;
      final added = all.firstWhere((e) => e.name == 'Geladeira');
      expect(added.amountCents, 33333);
      expect(added.totalCents, 100000);
      expect(added.installments, 3);
    });
  });
}
