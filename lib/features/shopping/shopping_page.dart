import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/money.dart';
import '../../data/models/models.dart';
import '../../state/providers.dart';
import '../../ui/widgets/common.dart';
import '../../ui/widgets/money_field.dart';

/// Lista de compras do mês (antigo "squarearea4").
class ShoppingPage extends ConsumerWidget {
  const ShoppingPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(monthShoppingItemsProvider);
    final month = ref.watch(selectedMonthProvider);
    final repo = ref.read(repositoryProvider);

    Future<void> edit(ShoppingItem item, {required bool isNew}) async {
      final result = await showDialog<ShoppingItem>(
        context: context,
        builder: (_) => _ShoppingItemDialog(item: item, isNew: isNew),
      );
      if (result != null && context.mounted) {
        await runGuarded(context, () => repo.shoppingItems.upsert(result));
      }
    }

    return AsyncBody(
      value: items,
      builder: (list) {
        final sorted = [...list]
          ..sort((a, b) => a.checked == b.checked ? a.name.compareTo(b.name) : (a.checked ? 1 : -1));
        final total = list.fold<int>(0, (s, i) => s + i.totalCents);
        final inCart = list.where((i) => i.checked).fold<int>(0, (s, i) => s + i.totalCents);
        return ListView(
          padding: const EdgeInsets.all(8),
          children: [
            SectionCard(
              title: 'Lista de compras',
              action: IconButton.filled(
                tooltip: 'Adicionar item',
                icon: const Icon(Icons.add),
                onPressed: () => edit(
                  ShoppingItem(id: newId(), month: month, name: 'Item de mercado'),
                  isNew: true,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (sorted.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 16),
                      child: Text('Lista vazia.', textAlign: TextAlign.center),
                    ),
                  for (final item in sorted)
                    Card(
                      color: Theme.of(context).colorScheme.surface,
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      child: ListTile(
                        dense: true,
                        onTap: () => edit(item, isNew: false),
                        leading: Checkbox(
                          value: item.checked,
                          onChanged: (v) => runGuarded(
                            context,
                            () => repo.shoppingItems.upsert(item.copyWith(checked: v ?? false)),
                          ),
                        ),
                        title: Text(
                          item.name,
                          style: TextStyle(
                            decoration: item.checked ? TextDecoration.lineThrough : null,
                          ),
                        ),
                        subtitle: Text('${item.quantity} × ${formatCents(item.priceCents)}'),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(formatCents(item.totalCents)),
                            IconButton(
                              tooltip: 'Excluir',
                              icon: const Icon(Icons.delete_outline),
                              onPressed: () async {
                                if (await confirmDelete(context, item.name) && context.mounted) {
                                  await runGuarded(context, () => repo.shoppingItems.delete(item.id));
                                }
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                  const SizedBox(height: 12),
                  Wrap(
                    alignment: WrapAlignment.spaceAround,
                    spacing: 16,
                    runSpacing: 8,
                    children: [
                      ValuePill(label: 'Total', cents: total),
                      ValuePill(label: 'No carrinho', cents: inCart, highlight: false),
                    ],
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _ShoppingItemDialog extends StatefulWidget {
  const _ShoppingItemDialog({required this.item, required this.isNew});

  final ShoppingItem item;
  final bool isNew;

  @override
  State<_ShoppingItemDialog> createState() => _ShoppingItemDialogState();
}

class _ShoppingItemDialogState extends State<_ShoppingItemDialog> {
  late final _name = TextEditingController(text: widget.item.name);
  late final _qty = TextEditingController(text: widget.item.quantity.toString());
  late int _price = widget.item.priceCents;

  @override
  void dispose() {
    _name.dispose();
    _qty.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.isNew ? 'Novo item' : 'Editar item'),
      content: SizedBox(
        width: 340,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: _name, autofocus: true, decoration: const InputDecoration(labelText: 'Nome')),
            const SizedBox(height: 12),
            MoneyField(initialCents: _price, label: 'Preço unitário', onChanged: (v) => _price = v),
            const SizedBox(height: 12),
            TextField(
              controller: _qty,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Quantidade'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(
          onPressed: () {
            final qty = int.tryParse(_qty.text.trim()) ?? 1;
            Navigator.pop(
              context,
              widget.item.copyWith(
                name: _name.text.trim().isEmpty ? 'Item de mercado' : _name.text.trim(),
                priceCents: _price,
                quantity: qty < 1 ? 1 : qty,
              ),
            );
          },
          child: const Text('Salvar'),
        ),
      ],
    );
  }
}
