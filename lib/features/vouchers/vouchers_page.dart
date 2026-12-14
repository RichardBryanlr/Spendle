import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/money.dart';
import '../../core/month_summary.dart';
import '../../core/year_month.dart';
import '../../data/models/models.dart';
import '../../state/providers.dart';
import '../../ui/widgets/common.dart';
import '../../ui/widgets/name_value_dialog.dart';
import 'voucher_expense_editor.dart';

/// Tela de vales: gastos do mês agrupados por tipo + cadastro de vales.
class VouchersPage extends ConsumerWidget {
  const VouchersPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summary = ref.watch(monthSummaryProvider);
    final vouchers = ref.watch(vouchersProvider);
    return AsyncBody(
      value: summary,
      builder: (s) => ListView(
        padding: const EdgeInsets.all(8),
        children: [
          _VoucherExpensesSection(summary: s, vouchers: vouchers.value ?? const []),
          _ManageVouchersSection(vouchers: vouchers.value ?? const []),
        ],
      ),
    );
  }
}

class _VoucherExpensesSection extends ConsumerWidget {
  const _VoucherExpensesSection({required this.summary, required this.vouchers});

  final MonthSummary summary;
  final List<Voucher> vouchers;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.read(repositoryProvider);
    final readOnly = ref.watch(isReadOnlyMonthProvider);
    final totals = summary.voucherTotalsByCategory;
    final voucherNames = {for (final v in vouchers) v.id: v.name};

    Future<void> edit(VoucherExpense initial) async {
      final result = await showVoucherExpenseEditor(
        context,
        initial: initial,
        vouchers: vouchers,
        knownCategories: totals.keys.toList(),
      );
      if (result != null && context.mounted) {
        await runGuarded(context, () => repo.voucherExpenses.upsert(result));
      }
    }

    // Data padrão: hoje, se for o mês exibido; senão dia 1 do mês.
    final now = DateTime.now();
    final defaultDate =
        summary.month == YearMonth.fromDate(now) ? now : summary.month.dateAt(1);

    final categories = totals.keys.toList()..sort();
    return SectionCard(
      title: 'Gastos relacionados a vales',
      action: readOnly
          ? null
          : IconButton.filled(
              tooltip: 'Adicionar gasto',
              icon: const Icon(Icons.add),
              onPressed: () => edit(
                VoucherExpense(
                  id: newId(),
                  month: summary.month,
                  date: defaultDate,
                  category: '',
                  name: 'Gasto',
                  amountCents: 0,
                ),
              ),
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (categories.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Text('Nenhum gasto com vale neste mês.', textAlign: TextAlign.center),
            ),
          for (final category in categories)
            ExpansionTile(
              initiallyExpanded: true,
              tilePadding: EdgeInsets.zero,
              title: Text(category, style: const TextStyle(fontWeight: FontWeight.bold)),
              trailing: Text(formatCents(totals[category]!)),
              children: [
                for (final e in summary.voucherExpenses.where((e) => e.category == category).toList()
                  ..sort((a, b) => a.date.compareTo(b.date)))
                  ListTile(
                    dense: true,
                    onTap: readOnly ? null : () => edit(e),
                    title: Text(e.name),
                    subtitle: Text(
                      '${DateFormat("d 'de' MMMM", 'pt_BR').format(e.date)} · '
                      '${voucherNames[e.voucherId] ?? 'Sem vale'}',
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(formatCents(e.amountCents)),
                        if (!readOnly)
                          IconButton(
                            tooltip: 'Excluir',
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () async {
                              if (await confirmDelete(context, e.name) && context.mounted) {
                                await runGuarded(context, () => repo.voucherExpenses.delete(e.id));
                              }
                            },
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          const SizedBox(height: 12),
          Wrap(
            alignment: WrapAlignment.spaceAround,
            spacing: 16,
            runSpacing: 8,
            children: [
              ValuePill(label: 'Total', cents: summary.voucherExpensesTotal),
              ValuePill(label: 'Saldo dos vales', cents: summary.voucherRemaining, highlight: false),
            ],
          ),
          if (summary.voucherOverflow > 0)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                '${formatCents(summary.voucherOverflow)} passou do valor dos vales e foi somado à fatura.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
        ],
      ),
    );
  }
}

class _ManageVouchersSection extends ConsumerWidget {
  const _ManageVouchersSection({required this.vouchers});

  final List<Voucher> vouchers;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.read(repositoryProvider);

    Future<void> edit(Voucher voucher, {required bool isNew}) async {
      final result = await showNameValueDialog(
        context,
        title: isNew ? 'Novo vale' : 'Editar vale',
        name: voucher.name,
        cents: voucher.amountCents,
      );
      if (result == null || !context.mounted) return;
      final (name, cents) = result;
      await runGuarded(context, () => repo.vouchers.upsert(voucher.copyWith(name: name, amountCents: cents)));
    }

    final total = vouchers.fold<int>(0, (sum, v) => sum + v.amountCents);
    final nextPosition = vouchers.isEmpty ? 0 : vouchers.last.position + 1;

    return SectionCard(
      title: 'Gerenciar vales',
      action: IconButton.filled(
        tooltip: 'Adicionar vale',
        icon: const Icon(Icons.add),
        onPressed: () => edit(
          Voucher(id: newId(), name: 'Vale', amountCents: 0, position: nextPosition),
          isNew: true,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, v) in vouchers.indexed)
            ListTile(
              dense: true,
              leading: CircleAvatar(radius: 14, child: Text('${i + 1}')),
              title: Text(v.name),
              onTap: () => edit(v, isNew: false),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(formatCents(v.amountCents)),
                  IconButton(
                    tooltip: 'Excluir',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () async {
                      if (await confirmDelete(context, v.name) && context.mounted) {
                        await runGuarded(context, () => repo.vouchers.delete(v.id));
                      }
                    },
                  ),
                ],
              ),
            ),
          const SizedBox(height: 8),
          Center(child: ValuePill(label: 'Total em vales', cents: total)),
        ],
      ),
    );
  }
}
