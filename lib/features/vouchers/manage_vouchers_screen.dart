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
import '../expenses/expense_rows.dart' show householdTint;
import 'voucher_card.dart';
import 'voucher_form.dart';
import 'voucher_uses.dart';
import 'company_vouchers_screen.dart';

/// "Gerenciar Vales": [n] [Nome] [R$ 0,00] [lixeira], total e (+).
///
/// Com uma casa aberta na tela inicial, mostra os vales da casa: todos que
/// estão nela veem, editam e usam os mesmos vales.
class ManageVouchersScreen extends ConsumerWidget {
  const ManageVouchersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Numa empresa os vales são os que ela paga para as pessoas.
    final company = ref.watch(activeCompanyProvider);
    if (company != null) return CompanyVouchersScreen(company: company);
    final c = SpendleColors.of(context);
    final vouchers = ref.watch(spaceVouchersProvider);
    final house = ref.watch(activeHouseholdProvider);
    final repo = ref.read(repositoryProvider);

    return SecondaryScreen(
      title: house == null
          ? tr('Gerenciar Vales')
          : tr('Gerenciar Vales · {0}', [house.name]),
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
              emptyHint: house == null
                  ? tr(
                      'Cadastre seu vale-refeição ou vale-alimentação no botão Novo vale e o saldo dele aparece aqui todo mês.',
                    )
                  : tr(
                      'Os vales que você cadastrar aqui aparecem para todos da casa, com o saldo e os gastos atualizando na hora.',
                    ),
              rows: [
                if (list.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      house == null
                          ? tr(
                              'Cada vale renova sozinho todo mês, no dia em que cai. O que passar do valor dele entra no seu Saldo.',
                            )
                          : tr(
                              'Cada vale renova sozinho todo mês, no dia em que cai. O que passar do valor dele aparece em A completar.',
                            ),
                      style: TextStyle(color: c.muted, fontSize: 12),
                    ),
                  ),
                for (final (i, v) in list.indexed)
                  // A bolinha do lápis fica na quina de cima à direita do
                  // vale, um pouco para fora dela; tocar abre a edição.
                  Stack(
                    key: ValueKey(v.id),
                    clipBehavior: Clip.none,
                    children: [
                      // Espaço em cima e à direita para a bolinha caber
                      // inteira, sem ser cortada pela borda da lista.
                      Padding(
                        padding: const EdgeInsets.only(top: 12, right: 12),
                        child: ItemRow(
                          // Vale de uma casa, visto no pessoal: bolha azul.
                          tint: house == null && v.householdId != null
                              ? householdTint(c)
                              : null,
                          // O cartão do vale, pequeno: tocar escolhe as cores.
                          leading: VoucherCardSwatch(
                            key: ValueKey('cor-${v.id}'),
                            voucher: v,
                            index: i,
                          ),
                          // Embaixo do nome: para que tipos de gasto o vale serve
                          // (um vale pode servir para o mercado e a gasolina).
                          name: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              NameCell(
                                value: v.name,
                                focusTitle: tr('Renomear vale'),
                                details: formatCents(v.amountCents),
                                onRename: (t) => save(v.copyWith(name: t)),
                              ),
                              _UsesLine(
                                key: ValueKey('usos-${v.id}'),
                                voucher: v,
                              ),
                            ],
                          ),
                          details: (phone) => [
                            SizedBox(
                              width: phone ? 108 : 100,
                              child: InlineField(
                                value: formatCents(v.amountCents),
                                money: true,
                                textAlign: phone
                                    ? TextAlign.start
                                    : TextAlign.center,
                                padding: phone
                                    ? phoneDetailPadding
                                    : InlineField.defaultPadding,
                                onCommit: (t) => save(
                                  v.copyWith(amountCents: parseCents(t)),
                                ),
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
                      ),
                      Positioned(
                        top: 12 + 5 - phoneTapTarget / 2,
                        right: 12 + 5 - phoneTapTarget / 2,
                        child: VoucherEditBubble(
                          key: ValueKey('editar-${v.id}'),
                          tooltip: tr('Editar o {0}', [v.name]),
                          onTap: () =>
                              showEditVoucherDialog(context, ref, v, i),
                        ),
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
                  Expanded(
                    child: PillButton(
                      label: tr('Novo vale'),
                      icon: SpendleIcons.plus,
                      onPressed: () => showNewVoucherDialog(context, ref),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// "Serve para Mercado e Gasolina · cai dia 5", embaixo do nome. Para mudar,
/// a bolinha do lápis abre o vale inteiro.
class _UsesLine extends StatelessWidget {
  const _UsesLine({super.key, required this.voucher});

  final Voucher voucher;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final phone = isPhoneLayout(context);
    return Padding(
      padding: EdgeInsets.only(
        left: phone ? 0 : 4,
        top: phone ? 2 : 0,
        bottom: phone ? 2 : 6,
      ),
      child: Text(
        tr('{0} · cai dia {1}', [voucherUsesLabel(voucher), voucher.reloadDay]),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: c.text.withValues(alpha: 0.75), fontSize: 12.5),
      ),
    );
  }
}
