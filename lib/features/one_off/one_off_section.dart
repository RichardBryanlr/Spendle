import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/money.dart';
import '../../core/month_summary.dart';
import '../../data/models/models.dart';
import '../../state/providers.dart';
import '../../ui/widgets/common.dart';
import '../../ui/widgets/name_value_dialog.dart';

/// "Gastos avulsos": descontados da reserva do mês.
class OneOffSection extends ConsumerWidget {
  const OneOffSection({super.key, required this.summary});

  final MonthSummary summary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final readOnly = ref.watch(isReadOnlyMonthProvider);
    final repo = ref.read(repositoryProvider);

    Future<void> edit(OneOffExpense item, {required bool isNew}) async {
      final result = await showNameValueDialog(
        context,
        title: isNew ? 'Novo gasto avulso' : 'Editar gasto avulso',
        name: item.name,
        cents: item.amountCents,
      );
      if (result == null || !context.mounted) return;
      final (name, cents) = result;
      await runGuarded(
        context,
        () => repo.oneOffs.upsert(item.copyWith(name: name, amountCents: cents)),
      );
    }

    return SectionCard(
      title: 'Gastos avulsos',
      action: readOnly
          ? null
          : IconButton.filled(
              tooltip: 'Adicionar gasto avulso',
              icon: const Icon(Icons.add),
              onPressed: () => edit(
                OneOffExpense(id: newId(), month: summary.month, name: 'Gasto avulso', amountCents: 0),
                isNew: true,
              ),
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (summary.oneOffs.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Text('Nenhum gasto avulso neste mês.', textAlign: TextAlign.center),
            ),
          for (final item in summary.oneOffs)
            Card(
              color: Theme.of(context).colorScheme.surface,
              margin: const EdgeInsets.symmetric(vertical: 4),
              child: ListTile(
                dense: true,
                onTap: readOnly ? null : () => edit(item, isNew: false),
                leading: Checkbox(
                  value: item.paid,
                  onChanged: readOnly
                      ? null
                      : (v) => runGuarded(
                            context,
                            () => repo.oneOffs.upsert(item.copyWith(paid: v ?? false)),
                          ),
                ),
                title: Text(item.name),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(formatCents(item.amountCents)),
                    if (!readOnly)
                      IconButton(
                        tooltip: 'Excluir',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () async {
                          if (await confirmDelete(context, item.name) && context.mounted) {
                            await runGuarded(context, () => repo.oneOffs.delete(item.id));
                          }
                        },
                      ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 12),
          Center(
            child: ValuePill(
              label: 'Reserva restante',
              cents: summary.reserveRemaining,
              highlight: false,
            ),
          ),
        ],
      ),
    );
  }
}
