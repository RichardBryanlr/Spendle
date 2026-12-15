import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../tutorial/tutorial.dart';
import '../../core/money.dart';
import '../../data/models/models.dart';
import '../../state/providers.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/secondary_screen.dart';
import '../../ui/widgets/spendle_widgets.dart';
import '../../core/i18n.dart';

/// "Gerenciar Vales": [n] [Nome] [R$ 0,00] [lixeira], total e (+).
class ManageVouchersScreen extends ConsumerWidget {
  const ManageVouchersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = SpendleColors.of(context);
    final vouchers = ref.watch(vouchersProvider);
    final repo = ref.read(repositoryProvider);

    return SecondaryScreen(
      title: tr('Gerenciar Vales'),
      center: Text(tr('Vales'), style: TextStyle(color: c.text, fontSize: 14)),
      body: WithTip(
        tip: SpendleTip.vouchers,
        child: AsyncBody(
          value: vouchers,
          builder: (list) {
            final total = list.fold<int>(0, (s, v) => s + v.amountCents);
            Future<void> save(Voucher v) =>
                runGuarded(context, () => repo.vouchers.upsert(v));
            return SquareArea(
              empty: tr('Nenhum vale cadastrado'),
              emptyArt: SpendleArt.emptyVouchers,
              emptyHint: tr(
                'Cadastre seu vale-refeição ou vale-alimentação com o + e o saldo dele aparece aqui todo mês.',
              ),
              rows: [
                for (final (i, v) in list.indexed)
                  ItemRow(
                    key: ValueKey(v.id),
                    leading: CircleAvatar(
                      radius: 11,
                      backgroundColor: c.mainButtons,
                      child: Text(
                        '${i + 1}',
                        style: TextStyle(color: c.icons1, fontSize: 11),
                      ),
                    ),
                    name: NameCell(
                      value: v.name,
                      focusTitle: tr('Renomear vale'),
                      details: formatCents(v.amountCents),
                      onRename: (t) => save(v.copyWith(name: t)),
                    ),
                    details: (phone) => [
                      SizedBox(
                        width: phone ? 120 : 100,
                        child: InlineField(
                          value: formatCents(v.amountCents),
                          money: true,
                          textAlign: phone ? TextAlign.start : TextAlign.center,
                          padding: phone
                              ? phoneDetailPadding
                              : InlineField.defaultPadding,
                          onCommit: (t) =>
                              save(v.copyWith(amountCents: parseCents(t))),
                        ),
                      ),
                    ],
                    actions: [
                      GhostIconButton(
                        icon: SpendleIcons.trash,
                        tooltip: tr('Excluir'),
                        onPressed: () async {
                          if (await confirmDelete(context, v.name) &&
                              context.mounted) {
                            await runGuarded(
                              context,
                              () => repo.vouchers.delete(v.id),
                            );
                          }
                        },
                      ),
                    ],
                  ),
              ],
              footer: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Labeled(
                      label: tr('Total em vales'),
                      child: ValuePill(cents: total),
                    ),
                  ),
                  const SizedBox(width: 16),
                  CircleIconButton(
                    icon: SpendleIcons.plus,
                    size: 32,
                    tooltip: tr('Adicionar vale'),
                    onPressed: () => save(
                      Voucher(
                        id: newId(),
                        name: tr('Vale'),
                        amountCents: 0,
                        position: list.isEmpty ? 0 : list.last.position + 1,
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  const Expanded(child: SizedBox()),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
