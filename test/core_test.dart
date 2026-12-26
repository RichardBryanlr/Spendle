import 'package:flutter_test/flutter_test.dart';
import 'package:spendle/core/billing.dart';
import 'package:spendle/core/money.dart';
import 'package:spendle/core/month_summary.dart';
import 'package:spendle/core/year_month.dart';
import 'package:spendle/data/models/models.dart';

void main() {
  group('money', () {
    test('parse e format', () {
      expect(parseCents('R\$ 1.234,56'), 123456);
      expect(parseCents('-12,30'), -1230);
      expect(parseCents(''), 0);
      expect(formatCents(123456).replaceAll(' ', ' '), 'R\$ 1.234,56');
    });
  });

  group('YearMonth', () {
    test('vira o ano', () {
      expect(const YearMonth(2025, 12).next, const YearMonth(2026, 1));
      expect(const YearMonth(2026, 1).previous, const YearMonth(2025, 12));
      expect(
        const YearMonth(2026, 3).monthsSince(const YearMonth(2025, 11)),
        4,
      );
    });

    test('dia além do fim do mês é limitado', () {
      expect(const YearMonth(2026, 2).dateAt(31), DateTime(2026, 2, 28));
    });
  });

  group('fatura', () {
    test('compra antes do fechamento fica no mesmo mês', () {
      expect(
        billMonthFor(DateTime(2025, 10, 20), 21),
        const YearMonth(2025, 10),
      );
    });

    test('compra no dia do fechamento ou depois vai para o mês seguinte', () {
      // Bug dos backups 28/29: compra após o dia 21 não ia para frente.
      expect(
        billMonthFor(DateTime(2025, 10, 21), 21),
        const YearMonth(2025, 11),
      );
      expect(
        billMonthFor(DateTime(2025, 12, 25), 21),
        const YearMonth(2026, 1),
      );
    });

    test('fechamento dia 31 em fevereiro', () {
      expect(billMonthFor(DateTime(2026, 2, 27), 31), const YearMonth(2026, 2));
      expect(billMonthFor(DateTime(2026, 2, 28), 31), const YearMonth(2026, 3));
    });

    test('gasto avulso no cartão entra na fatura do fechamento', () {
      // Nubank fecha dia 21: compra dia 20 fica em dezembro.
      expect(
        oneOffMonthFor(DateTime(2026, 12, 20), 21),
        const YearMonth(2026, 12),
      );
      // No dia do fechamento ou depois: fatura de janeiro.
      expect(
        oneOffMonthFor(DateTime(2026, 12, 21), 21),
        const YearMonth(2027, 1),
      );
      expect(
        oneOffMonthFor(DateTime(2026, 12, 26), 21),
        const YearMonth(2027, 1),
      );
    });

    test('gasto avulso sem cartão fica no mês da compra', () {
      expect(
        oneOffMonthFor(DateTime(2026, 12, 26), null),
        const YearMonth(2026, 12),
      );
    });

    test('gasto avulso lançado da tela: hoje segue o fechamento', () {
      final today = DateTime(2026, 12, 26);
      expect(
        oneOffMonthFromView(const YearMonth(2026, 12), 21, today),
        const YearMonth(2027, 1),
      );
      expect(
        oneOffMonthFromView(const YearMonth(2026, 12), 28, today),
        const YearMonth(2026, 12),
      );
      expect(
        oneOffMonthFromView(const YearMonth(2026, 12), null, today),
        const YearMonth(2026, 12),
      );
      // Em outro mês a pessoa escolheu o mês: o gasto fica nele.
      expect(
        oneOffMonthFromView(const YearMonth(2026, 11), 21, today),
        const YearMonth(2026, 11),
      );
      expect(
        oneOffMonthFromView(const YearMonth(2027, 1), 1, today),
        const YearMonth(2027, 1),
      );
    });

    test('contagem de parcelas começa em 1', () {
      // Bug do backup 27: contagem começava em 0.
      const first = YearMonth(2025, 11);
      expect(
        installmentNumber(
          firstBill: first,
          totalInstallments: 3,
          viewed: first,
        ),
        1,
      );
      expect(
        installmentNumber(
          firstBill: first,
          totalInstallments: 3,
          viewed: const YearMonth(2026, 1),
        ),
        3,
      );
      expect(
        installmentNumber(
          firstBill: first,
          totalInstallments: 3,
          viewed: const YearMonth(2026, 2),
        ),
        isNull,
      );
      expect(
        installmentNumber(
          firstBill: first,
          totalInstallments: 3,
          viewed: const YearMonth(2025, 10),
        ),
        isNull,
      );
    });
  });

  group('Expense', () {
    test('recorrente aparece do início até o fim', () {
      const e = Expense(
        id: '1',
        name: 'Aluguel',
        amountCents: 100000,
        startMonth: YearMonth(2025, 10),
        endMonth: YearMonth(2025, 12),
      );
      expect(e.appearsIn(const YearMonth(2025, 9)), isFalse);
      expect(e.appearsIn(const YearMonth(2025, 10)), isTrue);
      expect(e.appearsIn(const YearMonth(2025, 12)), isTrue);
      expect(e.appearsIn(const YearMonth(2026, 1)), isFalse);
    });

    test('parcelada mostra n/total e some depois da última', () {
      const e = Expense(
        id: '1',
        name: 'TV',
        amountCents: 30000,
        startMonth: YearMonth(2025, 11),
        installments: 3,
      );
      expect(e.installmentLabel(const YearMonth(2025, 12)), '2/3');
      expect(e.appearsIn(const YearMonth(2026, 2)), isFalse);
    });

    test('pago é por mês', () {
      const e = Expense(
        id: '1',
        name: 'x',
        amountCents: 1,
        startMonth: YearMonth(2025, 1),
      );
      final paid = e.togglePaid(const YearMonth(2025, 2));
      expect(paid.isPaidIn(const YearMonth(2025, 2)), isTrue);
      expect(paid.isPaidIn(const YearMonth(2025, 3)), isFalse);
      expect(Expense.fromMap(paid.toMap()).paidMonths, {'2025-02'});
    });
  });

  group('MonthSummary', () {
    const month = YearMonth(2025, 12);
    const settings = UserSettings(
      id: 'u',
      salaryCents: 300000,
      reserveCents: 20000,
      closingDay: 21,
    );

    MonthSummary compute({
      List<Expense> expenses = const [],
      List<OneOffExpense> oneOffs = const [],
      List<Voucher> vouchers = const [],
      List<VoucherExpense> voucherExpenses = const [],
    }) => MonthSummary.compute(
      month: month,
      settings: settings,
      allExpenses: expenses,
      allOneOffs: oneOffs,
      vouchers: vouchers,
      allVoucherExpenses: voucherExpenses,
    );

    test('fatura, saldo e reserva', () {
      final s = compute(
        expenses: const [
          Expense(
            id: 'a',
            name: 'Aluguel',
            amountCents: 150000,
            startMonth: YearMonth(2025, 1),
          ),
          Expense(
            id: 'b',
            name: 'Futuro',
            amountCents: 999,
            startMonth: YearMonth(2026, 1),
          ),
        ],
        oneOffs: const [
          OneOffExpense(
            id: 'c',
            month: month,
            name: 'Cinema',
            amountCents: 5000,
          ),
          OneOffExpense(
            id: 'd',
            month: YearMonth(2025, 11),
            name: 'Outro mês',
            amountCents: 7000,
          ),
        ],
      );
      expect(s.expensesTotal, 150000);
      expect(s.oneOffTotal, 5000);
      expect(s.billTotal, 155000);
      expect(s.balance, 145000);
      expect(s.reserveRemaining, 15000);
      expect(s.status, BillStatus.ok);
    });

    test('excedente dos vales entra na fatura', () {
      final s = compute(
        vouchers: const [Voucher(id: 'v', name: 'VR', amountCents: 50000)],
        voucherExpenses: [
          VoucherExpense(
            id: 'x',
            month: month,
            date: DateTime(2025, 12, 5),
            category: 'Mercado',
            name: 'Compra',
            amountCents: 60000,
            voucherId: 'v',
          ),
        ],
      );
      expect(s.voucherOverflow, 10000);
      expect(s.billTotal, 10000);
      expect(s.voucherRemaining, -10000);
      expect(s.voucherTotalsByCategory, {'Mercado': 60000});
    });

    test('status amarelo em 95% e vermelho com saldo negativo', () {
      Expense exp(int cents) => Expense(
        id: 'e',
        name: 'e',
        amountCents: cents,
        startMonth: const YearMonth(2025, 1),
      );
      expect(compute(expenses: [exp(285000)]).status, BillStatus.warning);
      expect(compute(expenses: [exp(300001)]).status, BillStatus.danger);
    });
  });
}
