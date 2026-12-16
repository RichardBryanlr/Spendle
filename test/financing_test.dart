import 'package:flutter_test/flutter_test.dart';
import 'package:spendle/core/financing.dart';
import 'package:spendle/core/month_summary.dart';
import 'package:spendle/core/year_month.dart';
import 'package:spendle/data/models/models.dart';

void main() {
  const start = YearMonth(2026, 1);

  FinancingPlan plan(
    AmortizationSystem system, {
    List<ExtraPayment> extras = const [],
    double rate = 0.01,
    int term = 12,
  }) => FinancingPlan.build(
    principalCents: 10000000, // R$ 100.000,00
    monthlyRate: rate,
    termMonths: term,
    system: system,
    firstMonth: start,
    extras: extras,
  );

  group('taxa', () {
    test('12% ao ano vira a taxa mensal equivalente', () {
      expect(monthlyRate(12, RatePeriod.year), closeTo(0.0094888, 1e-6));
    });
    test('taxa ao mês fica igual', () {
      expect(monthlyRate(1, RatePeriod.month), 0.01);
    });
    test('taxa zero', () {
      expect(monthlyRate(0, RatePeriod.year), 0);
    });
  });

  group('Price', () {
    test('parcela fixa e saldo zerado no fim', () {
      final p = plan(AmortizationSystem.price);
      expect(p.installmentCount, 12);
      expect(p.rows.first.paymentCents, 888488);
      for (final r in p.rows) {
        expect(r.paymentCents, closeTo(888488, 5));
      }
      expect(p.rows.first.interestCents, 100000);
      expect(p.rows.last.balanceCents, 0);
      expect(p.totalInterestCents, closeTo(661855, 15));
      expect(p.lastMonth, const YearMonth(2026, 12));
    });

    test('amortizar reduzindo o prazo mantém a parcela e acaba antes', () {
      final extras = [
        const ExtraPayment(
          month: YearMonth(2026, 3),
          amountCents: 3000000,
          mode: ExtraPaymentMode.term,
        ),
      ];
      final p = plan(AmortizationSystem.price, extras: extras);
      expect(p.installmentCount, lessThan(12));
      expect(p.rows[3].paymentCents, closeTo(888488, 2));
      expect(p.rows[2].extraCents, 3000000);
      expect(p.rows.last.balanceCents, 0);
      final saved = interestSavedCents(
        principalCents: 10000000,
        monthlyRate: 0.01,
        termMonths: 12,
        system: AmortizationSystem.price,
        firstMonth: start,
        extras: extras,
      );
      expect(saved, greaterThan(0));
      expect(
        saved,
        plan(AmortizationSystem.price).totalInterestCents -
            p.totalInterestCents,
      );
    });

    test('amortizar reduzindo a parcela mantém o prazo', () {
      final p = plan(
        AmortizationSystem.price,
        extras: [
          const ExtraPayment(
            month: YearMonth(2026, 3),
            amountCents: 3000000,
            mode: ExtraPaymentMode.installment,
          ),
        ],
      );
      expect(p.installmentCount, 12);
      expect(p.rows[3].paymentCents, lessThan(888488 - 100000));
      // As parcelas depois da amortização continuam iguais entre si.
      expect(p.rows[4].paymentCents, closeTo(p.rows[3].paymentCents, 2));
      expect(p.rows.last.balanceCents, 0);
    });

    test('amortizar mais que o saldo quita o financiamento', () {
      final p = plan(
        AmortizationSystem.price,
        extras: [
          const ExtraPayment(
            month: YearMonth(2026, 2),
            amountCents: 999999999,
            mode: ExtraPaymentMode.term,
          ),
        ],
      );
      expect(p.installmentCount, 2);
      expect(p.balanceAfter(const YearMonth(2026, 2)), 0);
      expect(p.rowFor(const YearMonth(2026, 3)), isNull);
    });

    test('sem juros divide o valor pelo prazo', () {
      final p = plan(AmortizationSystem.price, rate: 0);
      expect(p.rows.first.paymentCents, 833333);
      expect(p.totalInterestCents, 0);
      expect(p.rows.last.balanceCents, 0);
    });
  });

  group('SAC', () {
    test('amortização constante e parcela decrescente', () {
      final p = plan(AmortizationSystem.sac);
      expect(p.rows.first.amortizationCents, 833333);
      expect(p.rows.first.paymentCents, 933333);
      for (var k = 1; k < p.rows.length; k++) {
        expect(p.rows[k].paymentCents, lessThan(p.rows[k - 1].paymentCents));
      }
      expect(p.totalInterestCents, closeTo(650000, 10));
      expect(p.rows.last.balanceCents, 0);
    });

    test('reduzir o prazo mantém a amortização e acaba antes', () {
      final p = plan(
        AmortizationSystem.sac,
        extras: [
          const ExtraPayment(
            month: YearMonth(2026, 1),
            amountCents: 2500000,
            mode: ExtraPaymentMode.term,
          ),
        ],
      );
      expect(p.rows[1].amortizationCents, 833333);
      expect(p.installmentCount, 9);
    });

    test('reduzir a parcela recalcula a amortização no prazo que falta', () {
      final p = plan(
        AmortizationSystem.sac,
        extras: [
          const ExtraPayment(
            month: YearMonth(2026, 1),
            amountCents: 2500000,
            mode: ExtraPaymentMode.installment,
          ),
        ],
      );
      expect(p.installmentCount, 12);
      // Saldo depois do 1º mês: 100.000 - 8.333,33 - 25.000 = 66.666,67
      // dividido em 11 meses.
      expect(p.rows[1].amortizationCents, 606061);
    });
  });

  group('consultas', () {
    test('saldo devedor e parcelas restantes', () {
      final p = plan(AmortizationSystem.price);
      expect(p.balanceAfter(const YearMonth(2025, 12)), 10000000);
      expect(p.balanceAfter(const YearMonth(2027, 1)), 0);
      expect(p.remainingAfter(const YearMonth(2026, 1)), 11);
      expect(p.remainingAfter(const YearMonth(2025, 6)), 12);
      expect(p.rowFor(const YearMonth(2026, 5))!.number, 5);
    });

    test('amortização extra vai e volta do banco igual', () {
      const e = ExtraPayment(
        month: YearMonth(2027, 4),
        amountCents: 123456,
        mode: ExtraPaymentMode.installment,
      );
      final back = ExtraPayment.fromMap(e.toMap());
      expect(back.month, e.month);
      expect(back.amountCents, e.amountCents);
      expect(back.mode, e.mode);
    });
  });

  group('Financing e resumo do mês', () {
    final f = Financing(
      id: 'f1',
      name: 'Apartamento',
      principalCents: 10000000,
      ratePercent: 1,
      ratePeriod: RatePeriod.month,
      system: AmortizationSystem.price,
      termMonths: 12,
      firstMonth: start,
    );

    test('vai e volta do banco igual', () {
      final back = Financing.fromMap({
        ...f
            .addExtra(
              const ExtraPayment(
                month: YearMonth(2026, 3),
                amountCents: 100000,
                mode: ExtraPaymentMode.term,
              ),
            )
            .togglePaid(start)
            .toMap(),
        'rate_percent': '1.000000', // o Postgres devolve numeric como texto
      });
      expect(back.name, 'Apartamento');
      expect(back.ratePercent, 1);
      expect(back.ratePeriod, RatePeriod.month);
      expect(back.system, AmortizationSystem.price);
      expect(back.extraPayments.single.amountCents, 100000);
      expect(back.isPaidIn(start), isTrue);
    });

    test('a parcela entra na fatura do mês', () {
      const settings = UserSettings(id: 'u', salaryCents: 2000000);
      final s = MonthSummary.compute(
        month: start,
        settings: settings,
        allExpenses: const [],
        allOneOffs: const [],
        vouchers: const [],
        allVoucherExpenses: const [],
        allFinancings: [f],
      );
      expect(s.financings.single.number, 1);
      expect(s.financingTotal, 888488);
      expect(s.billTotal, 888488);
      expect(s.balance, 2000000 - 888488);

      final after = MonthSummary.compute(
        month: const YearMonth(2027, 1),
        settings: settings,
        allExpenses: const [],
        allOneOffs: const [],
        vouchers: const [],
        allVoucherExpenses: const [],
        allFinancings: [f],
      );
      expect(after.financings, isEmpty);
      expect(after.billTotal, 0);
    });

    test('parcela e o que passou do vale entram uma vez só na fatura, junto '
        'das despesas mensais', () {
      const settings = UserSettings(id: 'u', salaryCents: 2000000);
      final s = MonthSummary.compute(
        month: start,
        settings: settings,
        allExpenses: [
          Expense(
            id: 'luz',
            name: 'Luz',
            amountCents: 15000,
            startMonth: start,
          ),
        ],
        allOneOffs: const [],
        vouchers: const [Voucher(id: 'vr', name: 'VR', amountCents: 50000)],
        allVoucherExpenses: [
          VoucherExpense(
            id: 'g1',
            month: start,
            date: DateTime(2026, 1, 10),
            category: 'Mercado',
            name: 'Feira',
            amountCents: 62000,
            voucherId: 'vr',
          ),
        ],
        allFinancings: [f],
      );
      expect(s.expensesTotal, 15000);
      expect(s.financingTotal, 888488);
      expect(s.voucherOverflow, 12000);
      expect(s.voucherOverflows.single.voucher?.id, 'vr');
      // Mostrar as parcelas e o excedente na lista de despesas mensais
      // não muda a conta: cada valor entra uma vez.
      expect(s.billTotal, 15000 + 888488 + 12000);
      expect(s.balance, 2000000 - (15000 + 888488 + 12000));
    });
  });
}
