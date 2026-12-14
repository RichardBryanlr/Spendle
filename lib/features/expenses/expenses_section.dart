import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/money.dart';
import '../../core/month_summary.dart';
import '../../data/models/models.dart';
import '../../state/providers.dart';
import '../../ui/widgets/common.dart';
import 'expense_editor.dart';

Color statusColor(BillStatus status) => switch (status) {
      BillStatus.ok => const Color(0xFF33CD57),
      BillStatus.warning => const Color(0xFFFFBF00),
      BillStatus.danger => const Color(0xFFFF0048),
    };

/// Lista "Despesas mensais" com Fatura e Saldo.
class ExpensesSection extends ConsumerWidget {
  const ExpensesSection({super.key, required this.summary});

  final MonthSummary summary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final readOnly = ref.watch(isReadOnlyMonthProvider);
    final settings = ref.watch(settingsProvider).value;
    final repo = ref.read(repositoryProvider);
    final month = summary.month;

    Future<void> add() async {
      final created = await showExpenseEditor(
        context,
        initial: Expense(id: newId(), name: 'Despesa', amountCents: 0, startMonth: month),
        closingDay: settings?.closingDay ?? 1,
        isNew: true,
      );
      if (created != null && context.mounted) {
        await runGuarded(context, () => repo.expenses.upsert(created));
      }
    }

    Future<void> edit(Expense expense) async {
      final updated = await showExpenseEditor(
        context,
        initial: expense,
        closingDay: settings?.closingDay ?? 1,
      );
      if (updated != null && context.mounted) {
        await runGuarded(context, () => repo.expenses.upsert(updated));
      }
    }

    Future<void> remove(Expense expense) async {
      if (!await confirmDelete(context, expense.name) || !context.mounted) return;
      // Recorrente criada antes deste mês: encerra no mês anterior para
      // não apagar o histórico dos meses passados.
      if (!expense.isInstallment && expense.startMonth.isBefore(month)) {
        await runGuarded(
          context,
          () => repo.expenses.upsert(expense.copyWith(endMonth: month.previous)),
        );
      } else {
        await runGuarded(context, () => repo.expenses.delete(expense.id));
      }
    }

    final expenses = [...summary.expenses]..sort((a, b) => a.name.compareTo(b.name));

    return SectionCard(
      title: 'Despesas mensais',
      action: readOnly
          ? null
          : IconButton.filled(
              tooltip: 'Adicionar despesa',
              onPressed: add,
              icon: const Icon(Icons.add),
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (expenses.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Text('Nenhuma despesa neste mês.', textAlign: TextAlign.center),
            ),
          for (final e in expenses)
            _ExpenseTile(
              expense: e,
              installmentLabel: e.installmentLabel(month),
              paid: e.isPaidIn(month),
              readOnly: readOnly,
              onTap: () => edit(e),
              onDelete: () => remove(e),
              onTogglePaid: () => runGuarded(context, () => repo.expenses.upsert(e.togglePaid(month))),
            ),
          const SizedBox(height: 12),
          Wrap(
            alignment: WrapAlignment.spaceAround,
            spacing: 16,
            runSpacing: 8,
            children: [
              ValuePill(label: 'Fatura', cents: summary.billTotal, dotColor: statusColor(summary.status)),
              ValuePill(label: 'Saldo', cents: summary.balance),
            ],
          ),
          if (summary.voucherOverflow > 0)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'Inclui ${formatCents(summary.voucherOverflow)} de gastos que passaram do valor dos vales.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
        ],
      ),
    );
  }
}

class _ExpenseTile extends StatelessWidget {
  const _ExpenseTile({
    required this.expense,
    required this.installmentLabel,
    required this.paid,
    required this.readOnly,
    required this.onTap,
    required this.onDelete,
    required this.onTogglePaid,
  });

  final Expense expense;
  final String? installmentLabel;
  final bool paid;
  final bool readOnly;
  final VoidCallback onTap;
  final VoidCallback onDelete;
  final VoidCallback onTogglePaid;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = readOnly ? Colors.grey : scheme.onSurface;
    return Card(
      color: scheme.surface,
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: ListTile(
        dense: true,
        onTap: readOnly ? null : onTap,
        leading: Checkbox(
          value: paid,
          onChanged: readOnly ? null : (_) => onTogglePaid(),
        ),
        title: Text(
          expense.name,
          style: TextStyle(
            color: color,
            decoration: paid ? TextDecoration.lineThrough : null,
          ),
        ),
        subtitle: installmentLabel == null
            ? null
            : Text('Parcela $installmentLabel', style: TextStyle(color: color)),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(formatCents(expense.amountCents), style: TextStyle(color: color)),
            if (!readOnly)
              IconButton(
                tooltip: 'Excluir',
                icon: const Icon(Icons.delete_outline),
                onPressed: onDelete,
              ),
          ],
        ),
      ),
    );
  }
}
