import 'package:flutter_test/flutter_test.dart';
import 'package:spendle/core/benefit_payments.dart';
import 'package:spendle/core/labor_benefits.dart';
import 'package:spendle/core/month_summary.dart';
import 'package:spendle/core/year_month.dart';
import 'package:spendle/data/models/models.dart';

// Valores conferidos à mão com as tabelas de 2026 (INSS: Portaria
// Interministerial MPS/MF nº 13/2026; IR: tabela mensal da Receita e redução
// da Lei 15.270/2025). Salários de exemplo, de ninguém em particular.
void main() {
  const t = PayrollTables.y2026;

  group('INSS 2026', () {
    test('progressivo por faixa', () {
      expect(t.inssOf(162100), 12157); // 7,5% da 1ª faixa: 121,575
      expect(t.inssOf(300000), 24858);
      expect(t.inssOf(400000), 36858);
    });
    test('cada faixa é cortada no centavo, como na folha', () {
      // 121,57 + 115,36 (9% de 1.281,84 = 115,3656) + 12% de 97,16 (11,6592)
      expect(t.inssOf(300000), 12157 + 11536 + 1165);
    });
    test('para no teto', () {
      expect(t.inssOf(847555), 98807);
      expect(t.inssOf(1000000), 98807);
      expect(t.inssCeilingCents, 847555);
    });
    test('zero sem salário', () => expect(t.inssOf(0), 0));
  });

  group('IR 2026', () {
    test('até R\$ 5.000 a redução zera o imposto', () {
      final tax = t.incomeTaxOf(taxableCents: 500000);
      expect(tax.tableCents, 31289);
      expect(tax.reductionCents, 31289);
      expect(tax.dueCents, 0);
    });
    test('entre R\$ 5.000 e R\$ 7.350 a redução diminui', () {
      final tax = t.incomeTaxOf(taxableCents: 600000, inssCents: 64151);
      expect(tax.tableCents, 56485);
      expect(tax.reductionCents, 17975); // 978,62 - 0,133145 x 6.000
      expect(tax.dueCents, 38510);
    });
    test('acima de R\$ 7.350 não há redução', () {
      final tax = t.incomeTaxOf(taxableCents: 1000000, inssCents: 98809);
      expect(tax.reductionCents, 0);
      // base 9.011,91 x 27,5% - 908,73
      expect(tax.dueCents, 156955);
    });
    test('usa o desconto simplificado quando é maior', () {
      final tax = t.incomeTaxOf(taxableCents: 300000, inssCents: 24860);
      expect(tax.baseCents, 300000 - 60720);
    });
    test('dependentes entram nas deduções', () {
      final tax = t.incomeTaxOf(
        taxableCents: 711111,
        inssCents: 79707,
        dependents: 1,
      );
      expect(tax.baseCents, 711111 - 79707 - 18959);
    });
  });

  group('férias', () {
    test('30 dias: férias + 1/3, pagas 2 dias antes', () {
      final v = VacationCalc.compute(
        monthlyCents: 300000,
        start: DateTime(2026, 7, 1),
      );
      expect(v.vacationCents, 300000);
      expect(v.thirdCents, 100000);
      expect(v.inssCents, 36858);
      expect(v.irrfCents, 0);
      expect(v.netCents, 363142);
      expect(v.paymentDate, DateTime(2026, 6, 29));
      expect(v.paymentMonth, const YearMonth(2026, 6));
    });

    test('20 dias e 10 vendidos: abono sem INSS nem IR', () {
      final v = VacationCalc.compute(
        monthlyCents: 800000,
        start: DateTime(2026, 3, 10),
        days: 20,
        soldDays: 10,
        dependents: 1,
      );
      expect(v.vacationCents, 533333);
      expect(v.thirdCents, 177778);
      expect(v.soldCents, 266667);
      expect(v.soldThirdCents, 88889);
      expect(v.inssCents, 79705); // só sobre 7.111,11
      expect(v.tax.tableCents, 77550);
      expect(v.tax.reductionCents, 3181);
      expect(v.netCents, 912593);
    });

    test('adiantamento do 13º vem junto, sem desconto', () {
      final v = VacationCalc.compute(
        monthlyCents: 300000,
        start: DateTime(2026, 7, 1),
        advance13th: true,
      );
      expect(v.advance13thCents, 150000);
      expect(v.netCents, 363142 + 150000);
    });

    test('dias de descanso por mês, para o salário vir menor', () {
      expect(vacationDaysByMonth(DateTime(2026, 11, 21), 30), {
        const YearMonth(2026, 11): 10,
        const YearMonth(2026, 12): 20,
      });
      // Mês de 31 dias conta no máximo 30.
      expect(vacationDaysByMonth(DateTime(2027, 1, 1), 30), {
        const YearMonth(2027, 1): 30,
      });
    });

    group('quanto guardar para a volta', () {
      test('férias de julho pagas em junho: guarda julho inteiro', () {
        final v = VacationCalc.compute(
          monthlyCents: 300000,
          start: DateTime(2026, 7, 1),
        );
        // Sem o salário líquido: o líquido dos 30 dias (sem o 1/3).
        // INSS de 368,58 dividido entre férias (3/4) e 1/3 (1/4).
        expect(v.restDaysNetCents, 300000 - 27644);
        final r = v.reserve();
        expect(r.cents, 272356);
        expect(r.months, [const YearMonth(2026, 7)]);
        expect(r.days, 30);
        // Com o salário líquido de Ajustes: um mês inteiro dele.
        expect(v.reserve(netSalaryCents: 250000).cents, 250000);
      });

      test('fim de ano: guarda só os dias de janeiro', () {
        final v = VacationCalc.compute(
          monthlyCents: 300000,
          start: DateTime(2026, 12, 20),
        );
        final r = v.reserve(netSalaryCents: 270000);
        expect(v.paymentMonth, const YearMonth(2026, 12));
        expect(r.daysByMonth, {const YearMonth(2027, 1): 18});
        expect(r.cents, 162000);
        expect(r.needed, isTrue);
      });

      test('férias dentro do mês do pagamento: nada a guardar', () {
        final v = VacationCalc.compute(
          monthlyCents: 300000,
          start: DateTime(2026, 3, 10),
          days: 15,
        );
        final r = v.reserve(netSalaryCents: 270000);
        expect(r.needed, isFalse);
        expect(r.cents, 0);
      });

      test('pagas em janeiro, descanso em fevereiro e março', () {
        final v = VacationCalc.compute(
          monthlyCents: 300000,
          start: DateTime(2027, 2, 1),
        );
        final r = v.reserve(netSalaryCents: 300000);
        expect(r.months, [const YearMonth(2027, 2), const YearMonth(2027, 3)]);
        expect(r.cents, 280000 + 20000);
      });

      test('nunca mais do que as férias pagaram', () {
        final v = VacationCalc.compute(
          monthlyCents: 100000,
          start: DateTime(2026, 7, 1),
        );
        final r = v.reserve(netSalaryCents: 900000);
        expect(r.cents, v.netCents);
      });
    });

    test('primeiras férias depois de 12 meses', () {
      expect(firstVacationRight(DateTime(2025, 8, 4)), DateTime(2026, 8, 4));
    });
  });

  group('13º', () {
    test('1ª parcela em novembro, 2ª em dezembro com INSS e IR', () {
      final c = ThirteenthCalc.compute(monthlyCents: 600000, year: 2026);
      expect(c.grossCents, 600000);
      expect(c.firstCents, 300000);
      expect(c.firstMonth, const YearMonth(2026, 11));
      expect(c.inssCents, 64150);
      expect(c.irrfCents, 38511);
      expect(c.secondCents, 197339);
      expect(c.secondMonth, const YearMonth(2026, 12));
      expect(c.netCents, 300000 + 197339);
    });

    test('proporcional aos meses', () {
      final c = ThirteenthCalc.compute(
        monthlyCents: 360000,
        year: 2026,
        months: 5,
      );
      expect(c.grossCents, 150000);
    });

    test('1ª parcela recebida de verdade (salário mudou no ano)', () {
      final c = ThirteenthCalc.compute(
        monthlyCents: 300000,
        year: 2026,
        firstPaidCents: 140000,
      );
      expect(c.firstCents, 140000);
      expect(c.inssCents, 24858);
      expect(c.secondCents, 300000 - 140000 - 24858);
    });

    test('R\$ 5.000: INSS 501,50, IR zerado pela redução de 2026', () {
      final c = ThirteenthCalc.compute(monthlyCents: 500000, year: 2026);
      expect(c.firstCents, 250000);
      expect(c.inssCents, 50150);
      expect(c.tax.tableCents, 31289);
      expect(c.irrfCents, 0);
      expect(c.secondCents, 199850);
      expect(c.secondInformed, isFalse);
    });

    test('2ª parcela recebida de verdade vale no lugar da conta', () {
      final c = ThirteenthCalc.compute(
        monthlyCents: 500000,
        year: 2026,
        secondPaidCents: 205400,
      );
      expect(c.secondInformed, isTrue);
      expect(c.secondCents, 205400);
      expect(c.calculatedSecondCents, 199850);
      expect(c.netCents, 250000 + 205400);
      // Zero ou vazio = o app calcula.
      final zero = ThirteenthCalc.compute(
        monthlyCents: 500000,
        year: 2026,
        secondPaidCents: 0,
      );
      expect(zero.secondInformed, isFalse);
      expect(zero.secondCents, 199850);
    });

    test('meses do 13º contam com 15 dias ou mais no mês', () {
      expect(monthsFor13th(DateTime(2026, 3, 20), 2026), 9);
      expect(monthsFor13th(DateTime(2026, 3, 17), 2026), 10);
      expect(monthsFor13th(DateTime(2024, 5, 2), 2026), 12);
      expect(monthsFor13th(DateTime(2027, 1, 2), 2026), 0);
      expect(
        monthsFor13th(
          DateTime(2020, 1, 1),
          2026,
          leaving: DateTime(2026, 6, 10),
        ),
        5,
      );
    });

    test('ano sem tabela usa a mais nova', () {
      expect(PayrollTables.forYear(2027).year, 2026);
      expect(PayrollTables.forYear(2027).isExactFor(2027), isFalse);
      expect(PayrollTables.forYear(2026).isExactFor(2026), isTrue);
    });
  });

  group('meses em que o dinheiro cai', () {
    const vacation = SalaryBenefit(
      id: 'f',
      kind: SalaryBenefitKind.vacation,
      monthlyCents: 300000,
      days: 30,
      advance13th: true,
    );
    final withDate = vacation.copyWith(startDate: DateTime(2026, 7, 1));
    const thirteenth = SalaryBenefit(
      id: 'd',
      kind: SalaryBenefitKind.thirteenth,
      monthlyCents: 300000,
      year: 2026,
    );

    test('adiantamento com as férias sai de novembro', () {
      final p = benefitPayments([withDate, thirteenth]);
      expect(benefitIncomeIn(p, const YearMonth(2026, 6)), 363142 + 150000);
      expect(benefitIncomeIn(p, const YearMonth(2026, 11)), 0);
      // 3.000 - 1.500 - INSS 248,58 (sem IR)
      expect(benefitIncomeIn(p, const YearMonth(2026, 12)), 125142);
    });

    test('sem adiantamento: metade em novembro', () {
      final p = benefitPayments([thirteenth]);
      expect(benefitIncomeIn(p, const YearMonth(2026, 11)), 150000);
      expect(benefitIncomeIn(p, const YearMonth(2026, 12)), 125142);
    });

    test('1ª parcela informada vale em novembro', () {
      final p = benefitPayments([
        thirteenth.copyWith(firstInstallmentCents: 140000),
      ]);
      expect(benefitIncomeIn(p, const YearMonth(2026, 11)), 140000);
      expect(benefitIncomeIn(p, const YearMonth(2026, 12)), 135142);
    });

    test('2ª parcela informada vale em dezembro', () {
      final p = benefitPayments([
        thirteenth.copyWith(secondInstallmentCents: 130000),
      ]);
      expect(benefitIncomeIn(p, const YearMonth(2026, 11)), 150000);
      expect(benefitIncomeIn(p, const YearMonth(2026, 12)), 130000);
    });

    test('férias que viram o mês: salário menor nos dois meses', () {
      final endOfMonth = vacation.copyWith(
        startDate: DateTime(2026, 11, 21),
        advance13th: false,
      );
      final p = benefitPayments([endOfMonth]);
      expect(salaryDaysCutIn(p, const YearMonth(2026, 11)), 10);
      expect(salaryDaysCutIn(p, const YearMonth(2026, 12)), 20);
      expect(salaryDaysCutIn(p, const YearMonth(2027, 1)), 0);
      MonthSummary at(YearMonth m) => MonthSummary.compute(
        month: m,
        settings: const UserSettings(id: 'u', salaryCents: 270000),
        allExpenses: const [],
        allOneOffs: const [],
        vouchers: const [],
        allVoucherExpenses: const [],
        benefitPayments: p,
      );
      // Pagas em 19/11: férias inteiras em novembro, menos 10 dias de salário.
      final nov = at(const YearMonth(2026, 11));
      expect(nov.salaryCut, 90000);
      expect(nov.income, 270000 - 90000 + 363142);
      // Dezembro: só 10 dias de salário.
      final dec = at(const YearMonth(2026, 12));
      expect(dec.salaryCut, 180000);
      expect(dec.income, 90000);
    });

    test('férias sem data não entram', () {
      expect(benefitPayments([vacation]), isEmpty);
    });

    test('entram na renda e no saldo do mês', () {
      final s = MonthSummary.compute(
        month: const YearMonth(2026, 6),
        settings: const UserSettings(id: 'u', salaryCents: 250000),
        allExpenses: const [],
        allOneOffs: const [],
        vouchers: const [],
        allVoucherExpenses: const [],
        benefitPayments: benefitPayments([withDate, thirteenth]),
      );
      expect(s.benefitIncome, 513142);
      expect(s.salaryCut, 0); // férias em julho
      expect(s.income, 250000 + 513142);
      expect(s.balance, 250000 + 513142);
    });

    test('salva e lê de volta', () {
      final back = SalaryBenefit.fromMap({...withDate.toMap(), 'user_id': 'u'});
      expect(back.startDate, DateTime(2026, 7, 1));
      expect(back.advance13th, isTrue);
      expect(back.kind, SalaryBenefitKind.vacation);
      final d = SalaryBenefit.fromMap(thirteenth.toMap());
      expect(d.year, 2026);
      expect(d.months, 12);
      expect(d.firstInstallmentCents, isNull);
      final f = SalaryBenefit.fromMap(
        thirteenth.copyWith(firstInstallmentCents: 140000).toMap(),
      );
      expect(f.firstInstallmentCents, 140000);
      expect(f.secondInstallmentCents, isNull);
      // Sem a coluna (antes da 0029) e sem valor, o campo nem vai.
      expect(thirteenth.toMap().containsKey('second_installment_cents'), false);
      final s = SalaryBenefit.fromMap(
        thirteenth.copyWith(secondInstallmentCents: 205400).toMap(),
      );
      expect(s.secondInstallmentCents, 205400);
      expect(s.hasSecondInstallmentColumn, isTrue);
      // Com a coluna, limpar o valor manda nulo para apagar.
      final cleared = SalaryBenefit.fromMap({
        ...thirteenth.toMap(),
        'second_installment_cents': null,
      });
      expect(cleared.hasSecondInstallmentColumn, isTrue);
      expect(cleared.toMap()['second_installment_cents'], isNull);
      expect(cleared.toMap().containsKey('second_installment_cents'), isTrue);
    });
  });
}
