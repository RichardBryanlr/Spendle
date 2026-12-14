/// "Resumo inteligente": cruza os dados do mês com os meses anteriores e
/// devolve frases curtas e úteis (quanto economizou, o que subiu, parcelas
/// que acabam...). É uma função pura, testável, sem acesso ao banco.
library;

import '../data/models/models.dart';
import 'money.dart';
import 'month_summary.dart';
import 'year_month.dart';

enum InsightTone { good, bad, neutral }

class Insight {
  const Insight(
    this.title,
    this.detail, {
    this.tone = InsightTone.neutral,
    this.priority = 0,
  });

  final String title;
  final String detail;
  final InsightTone tone;

  /// Quanto maior, mais para cima (e o primeiro vai para a tela inicial).
  final int priority;
}

/// Tudo de que as dicas precisam. [summaryFor] calcula o resumo pessoal de
/// qualquer mês (o mesmo cálculo da tela inicial).
class InsightInput {
  const InsightInput({
    required this.month,
    required this.today,
    required this.summaryFor,
    required this.personalExpenses,
    required this.cards,
    required this.products,
    this.householdShares = const [],
  });

  final YearMonth month;
  final DateTime today;
  final MonthSummary Function(YearMonth month) summaryFor;
  final List<Expense> personalExpenses;
  final List<SpendleCard> cards;
  final List<Product> products;

  /// (nome da casa, sua parte no mês, modo de divisão).
  final List<(String, int, SplitMode)> householdShares;
}

String _pct(num value) => '${value.round()}%';

List<Insight> buildInsights(InsightInput input) {
  final out = <Insight>[];
  final month = input.month;
  final now = input.summaryFor(month);
  final prev = input.summaryFor(month.previous);
  final isCurrent = month == YearMonth.fromDate(input.today);
  final prevName = month.previous.longLabel().split(' ').first;

  // 1. Saldo previsto -----------------------------------------------------------
  if (now.income > 0) {
    if (now.balance >= 0) {
      final rate = now.balance * 100 / now.income;
      out.add(
        Insight(
          'Vai sobrar ${formatCents(now.balance)}',
          'Isso é ${_pct(rate)} da sua renda do mês.'
              '${rate >= 20
                  ? ' Ótimo ritmo de economia!'
                  : rate < 10
                  ? ' Margem apertada: cuidado com gastos extras.'
                  : ''}',
          tone: rate >= 10 ? InsightTone.good : InsightTone.neutral,
          priority: 60,
        ),
      );
    } else {
      out.add(
        Insight(
          'Faltam ${formatCents(-now.balance)} para fechar o mês',
          'Os gastos passaram da renda. Veja abaixo o que mais pesou.',
          tone: InsightTone.bad,
          priority: 100,
        ),
      );
    }
  }

  // 2. Comparação com o mês anterior ----------------------------------------
  if (prev.spentTotal > 0 && now.spentTotal > 0) {
    final diff = now.spentTotal - prev.spentTotal;
    final pct = diff.abs() * 100 / prev.spentTotal;
    if (diff < 0) {
      out.add(
        Insight(
          'Você economizou ${formatCents(-diff)}',
          'Gastou ${_pct(pct)} menos que em $prevName '
              '(${formatCents(now.spentTotal)} contra ${formatCents(prev.spentTotal)}).',
          tone: InsightTone.good,
          priority: 90,
        ),
      );
    } else if (diff > 0) {
      out.add(
        Insight(
          'Gastou ${formatCents(diff)} a mais',
          'São ${_pct(pct)} acima de $prevName '
              '(${formatCents(now.spentTotal)} contra ${formatCents(prev.spentTotal)}).',
          tone: pct >= 10 ? InsightTone.bad : InsightTone.neutral,
          priority: pct >= 10 ? 85 : 40,
        ),
      );
    }
  }

  // 3. Avulsos x média dos últimos 3 meses -------------------------------------
  final past = [
    for (var i = 1; i <= 3; i++)
      input.summaryFor(month.addMonths(-i)).oneOffTotal,
  ].where((v) => v > 0).toList();
  if (past.isNotEmpty && now.oneOffTotal > 0) {
    final avg = past.reduce((a, b) => a + b) ~/ past.length;
    if (avg > 0) {
      final pct = (now.oneOffTotal - avg) * 100 / avg;
      if (pct >= 15) {
        out.add(
          Insight(
            'Avulsos ${_pct(pct)} acima do normal',
            'Este mês: ${formatCents(now.oneOffTotal)}. Média recente: ${formatCents(avg)}.',
            tone: InsightTone.bad,
            priority: 70,
          ),
        );
      } else if (pct <= -15) {
        out.add(
          Insight(
            'Avulsos ${_pct(-pct)} abaixo do normal',
            'Este mês: ${formatCents(now.oneOffTotal)}. Média recente: ${formatCents(avg)}.',
            tone: InsightTone.good,
            priority: 50,
          ),
        );
      }
    }
  }

  // 4. Reserva por dia ------------------------------------------------------
  if (isCurrent && now.reserveRemaining != 0) {
    final daysLeft = month.daysInMonth - input.today.day + 1;
    if (now.reserveRemaining > 0) {
      out.add(
        Insight(
          '${formatCents(now.reserveRemaining ~/ daysLeft)} por dia de reserva',
          'Restam ${formatCents(now.reserveRemaining)} da reserva livre para '
              '$daysLeft ${daysLeft == 1 ? 'dia' : 'dias'}.',
          priority: 45,
        ),
      );
    } else {
      out.add(
        Insight(
          'Reserva estourada em ${formatCents(-now.reserveRemaining)}',
          'Os gastos avulsos passaram da reserva livre do mês.',
          tone: InsightTone.bad,
          priority: 80,
        ),
      );
    }
  }

  // 5. Parcelas que acabam -----------------------------------------------------
  final ending = input.personalExpenses
      .where((e) => e.isInstallment && e.lastMonth == month)
      .toList();
  if (ending.isNotEmpty) {
    final relief = ending.fold<int>(0, (s, e) => s + e.amountCents);
    out.add(
      Insight(
        '${ending.length == 1 ? '1 parcela termina' : '${ending.length} parcelas terminam'} este mês',
        'A partir de ${month.next.longLabel()} sua fatura fica ${formatCents(relief)} mais leve '
            '(${ending.map((e) => e.name).take(3).join(', ')}).',
        tone: InsightTone.good,
        priority: 55,
      ),
    );
  }

  // 6. Parcelas futuras --------------------------------------------------------
  var future = 0;
  YearMonth? lastEnd;
  for (final e in input.personalExpenses.where((e) => e.isInstallment)) {
    final last = e.lastMonth!;
    // Parcelas que caem depois do mês visto.
    final count = last.monthsSince(month).clamp(0, e.installments!);
    if (count > 0) {
      future += e.amountCents * count;
      if (lastEnd == null || last.isAfter(lastEnd)) lastEnd = last;
    }
  }
  if (future > 0) {
    out.add(
      Insight(
        '${formatCents(future)} em parcelas pela frente',
        'Compromisso já assumido nos próximos meses, até ${lastEnd!.longLabel()}.',
        priority: 30,
      ),
    );
  }

  // 7. Maior gasto ---------------------------------------------------------
  final items = [
    for (final e in now.expenses) (e.name, e.amountCents),
    for (final o in now.oneOffs) (o.name, o.amountCents),
  ]..sort((a, b) => b.$2.compareTo(a.$2));
  if (items.isNotEmpty && items.first.$2 > 0 && now.billTotal > 0) {
    final (name, value) = items.first;
    out.add(
      Insight(
        'Maior gasto: ${name.isEmpty ? 'sem nome' : name}',
        '${formatCents(value)}, ${_pct(value * 100 / now.billTotal)} da fatura do mês.',
        priority: 35,
      ),
    );
  }

  // 8. Cartão que mais pesa -----------------------------------------------
  if (input.cards.length > 1 && now.billTotal > 0) {
    final byCard = <String, int>{};
    for (final e in now.expenses.where((e) => e.cardId != null)) {
      byCard.update(
        e.cardId!,
        (v) => v + e.amountCents,
        ifAbsent: () => e.amountCents,
      );
    }
    for (final o in now.oneOffs.where((o) => o.cardId != null)) {
      byCard.update(
        o.cardId!,
        (v) => v + o.amountCents,
        ifAbsent: () => o.amountCents,
      );
    }
    if (byCard.isNotEmpty) {
      final top = byCard.entries.reduce((a, b) => a.value >= b.value ? a : b);
      final card = input.cards.where((c) => c.id == top.key).firstOrNull;
      if (card != null) {
        out.add(
          Insight(
            '${card.name.isEmpty ? 'Um cartão' : card.name} concentra ${_pct(top.value * 100 / now.billTotal)} da fatura',
            '${formatCents(top.value)} neste mês.',
            priority: 25,
          ),
        );
      }
    }
  }

  // 9. Preços ----------------------------------------------------------------
  final recent = input.products.where(
    (p) =>
        p.prevPriceCents != null &&
        p.priceChangeCents != 0 &&
        (p.lastBoughtOn == null ||
            input.today.difference(p.lastBoughtOn!).inDays <= 60),
  );
  final up = recent.where((p) => p.priceChangeCents > 0).toList()
    ..sort((a, b) => b.priceChangeCents.compareTo(a.priceChangeCents));
  final down = recent.where((p) => p.priceChangeCents < 0).toList()
    ..sort((a, b) => a.priceChangeCents.compareTo(b.priceChangeCents));
  if (up.isNotEmpty) {
    out.add(
      Insight(
        '${up.length == 1 ? '1 produto subiu' : '${up.length} produtos subiram'} de preço',
        up
            .take(3)
            .map((p) => '${p.name} (+${formatCents(p.priceChangeCents)})')
            .join(', '),
        tone: InsightTone.bad,
        priority: 65,
      ),
    );
  }
  if (down.isNotEmpty) {
    out.add(
      Insight(
        '${down.length == 1 ? '1 produto ficou' : '${down.length} produtos ficaram'} mais barato',
        down
            .take(3)
            .map((p) => '${p.name} (${formatCents(p.priceChangeCents)})')
            .join(', '),
        tone: InsightTone.good,
        priority: 42,
      ),
    );
  }

  // 10. Vales ---------------------------------------------------------------
  if (now.voucherBudget > 0) {
    if (now.voucherOverflow > 0) {
      out.add(
        Insight(
          'Vales estouraram em ${formatCents(now.voucherOverflow)}',
          'O excedente foi somado à fatura.',
          tone: InsightTone.bad,
          priority: 75,
        ),
      );
    } else if (isCurrent) {
      out.add(
        Insight(
          'Sobram ${formatCents(now.voucherRemaining)} nos vales',
          'Já usou ${formatCents(now.voucherExpensesTotal)} de ${formatCents(now.voucherBudget)}.',
          priority: 28,
        ),
      );
    }
  }

  // 11. Pendentes -----------------------------------------------------------
  if (isCurrent) {
    final unpaid = now.expenses
        .where((e) => !e.isPaidIn(month) && e.amountCents > 0)
        .toList();
    if (unpaid.isNotEmpty) {
      final total = unpaid.fold<int>(0, (s, e) => s + e.amountCents);
      out.add(
        Insight(
          '${unpaid.length == 1 ? '1 despesa' : '${unpaid.length} despesas'} ainda sem pagar',
          'Somam ${formatCents(total)}. Marque o círculo da linha quando pagar.',
          priority: 20,
        ),
      );
    }
  }

  // 12. Casas ----------------------------------------------------------------
  for (final (name, share, mode) in input.householdShares) {
    if (share == 0) continue;
    out.add(
      Insight(
        'Sua parte em $name: ${formatCents(share)}',
        'Divisão: ${mode.label.toLowerCase()}. Já está descontada do seu saldo.',
        priority: 33,
      ),
    );
  }

  out.sort((a, b) => b.priority.compareTo(a.priority));
  return out;
}
