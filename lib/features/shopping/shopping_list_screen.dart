import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/money.dart';
import '../../data/models/models.dart';
import '../../state/providers.dart';
import '../../ui/widgets/secondary_screen.dart';
import '../../ui/widgets/spendle_widgets.dart';

/// "Lista de compras" (antiga squarearea4):
/// [Nome] [R$ 0,00] [Qtd] (✔) [lixeira] ... Total (+) No carrinho
class ShoppingListScreen extends ConsumerWidget {
  const ShoppingListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(monthShoppingItemsProvider);
    final month = ref.watch(selectedMonthProvider);
    final repo = ref.read(repositoryProvider);

    return SecondaryScreen(
      title: 'Lista de compras',
      body: AsyncBody(
        value: items,
        builder: (list) {
          final sorted = [...list]
            ..sort((a, b) => a.checked == b.checked ? a.name.compareTo(b.name) : (a.checked ? 1 : -1));
          final total = list.fold<int>(0, (s, i) => s + i.totalCents);
          final inCart = list.where((i) => i.checked).fold<int>(0, (s, i) => s + i.totalCents);
          Future<void> save(ShoppingItem i) => runGuarded(context, () => repo.shoppingItems.upsert(i));

          return SquareArea(
            empty: 'Lista vazia',
            rows: [
              for (final item in sorted)
                RowCard(
                  key: ValueKey(item.id),
                  children: [
                    Expanded(
                      child: InlineField(
                        value: item.name,
                        hint: 'Nome',
                        onCommit: (t) => save(item.copyWith(name: t)),
                      ),
                    ),
                    SizedBox(
                      width: 86,
                      child: InlineField(
                        value: formatCents(item.priceCents),
                        money: true,
                        textAlign: TextAlign.center,
                        onCommit: (t) => save(item.copyWith(priceCents: parseCents(t))),
                      ),
                    ),
                    SizedBox(
                      width: 40,
                      child: Tooltip(
                        message: 'Quantidade',
                        child: InlineField(
                          value: '${item.quantity}',
                          textAlign: TextAlign.center,
                          keyboardType: TextInputType.number,
                          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                          onCommit: (t) {
                            final q = int.tryParse(t) ?? 1;
                            save(item.copyWith(quantity: q < 1 ? 1 : q));
                          },
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    RoundCheck(
                      value: item.checked,
                      tooltip: 'Já peguei',
                      onChanged: (v) => save(item.copyWith(checked: v)),
                    ),
                    const SizedBox(width: 6),
                    GhostIconButton(
                      icon: SpendleIcons.trash,
                      tooltip: 'Excluir',
                      onPressed: () async {
                        if (await confirmDelete(context, item.name) && context.mounted) {
                          await runGuarded(context, () => repo.shoppingItems.delete(item.id));
                        }
                      },
                    ),
                  ],
                ),
            ],
            footer: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(child: Labeled(label: 'Total', child: ValuePill(cents: total))),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: CircleIconButton(
                    icon: SpendleIcons.plus,
                    size: 32,
                    tooltip: 'Adicionar item',
                    onPressed: () => save(ShoppingItem(id: newId(), month: month, name: 'Item de mercado')),
                  ),
                ),
                Expanded(
                  child: Labeled(
                    label: 'No carrinho',
                    child: ValuePill(cents: inCart, primary: false),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
