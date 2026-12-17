import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/i18n.dart';
import '../../core/money.dart';
import '../../core/year_month.dart';
import '../../data/models/models.dart';
import '../../state/providers.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/glass.dart';
import '../../ui/widgets/secondary_screen.dart';
import '../../ui/widgets/spendle_widgets.dart';

/// "Vales da empresa": numa empresa a aba Vales não mostra vales recebidos,
/// e sim os que a empresa paga e distribui. Cada vale (vale-refeição,
/// vale-transporte...) tem quem recebe e quanto, o dia em que a empresa
/// carrega e o total do mês, que entra nas despesas da empresa.
class CompanyVouchersScreen extends ConsumerWidget {
  const CompanyVouchersScreen({super.key, required this.company});

  final Company company;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = SpendleColors.of(context);
    final all = ref.watch(companyVouchersProvider);
    final unavailable = ref.watch(companyVouchersUnavailableProvider);
    final month = ref.watch(selectedMonthProvider);
    final repo = ref.read(repositoryProvider);
    return SecondaryScreen(
      title: tr('Vales da empresa · {0}', [company.name]),
      body: AsyncBody(
        value: all,
        builder: (rows) {
          final list = rows.where((v) => v.companyId == company.id).toList();
          final total = list.fold<int>(0, (s, v) => s + v.totalCents);
          final people = {
            for (final v in list)
              for (final r in v.recipients)
                if (r.name.trim().isNotEmpty) r.name.trim().toLowerCase(),
          }.length;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: list.isEmpty
                    ? EmptyState(
                        art: SpendleArt.emptyVouchers,
                        title: unavailable
                            ? tr('Vales da empresa ainda não ativados')
                            : tr('Nenhum vale distribuído'),
                        hint: unavailable
                            ? tr(
                                'O banco de dados ainda não tem a tabela de vales das empresas. Rode a migração 0024 no Supabase e abra o app de novo.',
                              )
                            : tr(
                                'A empresa não recebe vales: ela paga para as pessoas. Cadastre os vales que ela paga, como vale-refeição e vale-transporte, e quanto vai para cada pessoa. O total entra nas despesas da empresa todo mês.',
                              ),
                      )
                    : ListView(
                        padding: const EdgeInsets.only(bottom: 12),
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Text(
                              tr(
                                'O que a empresa paga de vale para cada pessoa. O total entra nas despesas da empresa todo mês; marque o círculo quando carregar o vale do mês.',
                              ),
                              style: TextStyle(color: c.muted, fontSize: 12),
                            ),
                          ),
                          for (final v in list)
                            _CompanyVoucherCard(
                              key: ValueKey(v.id),
                              voucher: v,
                              month: month,
                            ),
                        ],
                      ),
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Labeled(
                      label: people == 0
                          ? tr('Total por mês')
                          : people == 1
                          ? tr('Total · 1 pessoa')
                          : tr('Total · {0} pessoas', [people]),
                      child: ValuePill(cents: total),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: PillButton(
                      label: tr('Adicionar vale'),
                      icon: SpendleIcons.plus,
                      onPressed: unavailable
                          ? null
                          : () async {
                              final name = await showTextDialog(
                                context,
                                title: tr('Qual vale a empresa paga?'),
                                hint: tr('Ex.: Vale-refeição'),
                                okLabel: tr('Adicionar'),
                              );
                              if (name == null ||
                                  name.trim().isEmpty ||
                                  !context.mounted) {
                                return;
                              }
                              await runGuarded(
                                context,
                                () => repo.companyVouchers.upsert(
                                  CompanyVoucher(
                                    id: newId(),
                                    companyId: company.id,
                                    name: name.trim(),
                                    payDay: company.closingDay,
                                    position: list.isEmpty
                                        ? 0
                                        : list.last.position + 1,
                                  ),
                                ),
                              );
                            },
                    ),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _CompanyVoucherCard extends ConsumerWidget {
  const _CompanyVoucherCard({
    super.key,
    required this.voucher,
    required this.month,
  });

  final CompanyVoucher voucher;
  final YearMonth month;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = SpendleColors.of(context);
    final repo = ref.read(repositoryProvider);
    final v = voucher;
    final paid = v.isPaidIn(month);
    Future<void> save(CompanyVoucher next) =>
        runGuarded(context, () => repo.companyVouchers.upsert(next));
    Future<void> saveRecipient(VoucherRecipient r) => save(
      v.copyWith(
        recipients: [for (final x in v.recipients) x.id == r.id ? r : x],
      ),
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Glass(
        radius: 22,
        color: c.area,
        opacity: 0.55,
        blur: 14,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 10, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  RoundCheck(
                    value: paid,
                    tooltip: tr('Carregado em {0}', [month.longLabel()]),
                    onChanged: (_) => save(v.togglePaid(month)),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: NameCell(
                      value: v.name,
                      focusTitle: tr('Renomear vale'),
                      details: formatCents(v.totalCents),
                      onRename: (t) => save(v.copyWith(name: t)),
                    ),
                  ),
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: PillButton(
                        label: tr('Cai dia {0}', [v.payDay]),
                        primary: false,
                        height: 28,
                        fontSize: 12,
                        onPressed: () async {
                          final text = await showTextDialog(
                            context,
                            title: tr(
                              'Dia em que a empresa carrega o vale (1 a 31):',
                            ),
                            initial: '${v.payDay}',
                          );
                          final day = int.tryParse(text?.trim() ?? '');
                          if (day != null && context.mounted) {
                            await save(v.copyWith(payDay: day.clamp(1, 31)));
                          }
                        },
                      ),
                    ),
                  ),
                  GhostIconButton(
                    icon: SpendleIcons.trash,
                    tooltip: tr('Excluir'),
                    onPressed: () async {
                      if (await confirmDelete(context, v.name) &&
                          context.mounted) {
                        await runGuarded(
                          context,
                          () => repo.companyVouchers.delete(v.id),
                        );
                      }
                    },
                  ),
                ],
              ),
              const SizedBox(height: 6),
              if (v.recipients.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Text(
                    tr('Ninguém recebe este vale ainda.'),
                    style: TextStyle(color: c.muted, fontSize: 12),
                  ),
                ),
              for (final r in v.recipients)
                ItemRow(
                  key: ValueKey(r.id),
                  name: NameCell(
                    value: r.name,
                    focusTitle: tr('Nome de quem recebe'),
                    details: formatCents(r.amountCents),
                    onRename: (t) => saveRecipient(r.copyWith(name: t)),
                  ),
                  details: (phone) => [
                    SizedBox(
                      width: phone ? 108 : 110,
                      child: InlineField(
                        value: formatCents(r.amountCents),
                        money: true,
                        textAlign: phone ? TextAlign.start : TextAlign.center,
                        padding: phone
                            ? phoneDetailPadding
                            : InlineField.defaultPadding,
                        onCommit: (t) => saveRecipient(
                          r.copyWith(amountCents: parseCents(t)),
                        ),
                      ),
                    ),
                  ],
                  actions: [
                    GhostIconButton(
                      icon: SpendleIcons.trash,
                      tooltip: tr('Tirar do vale'),
                      onPressed: () => save(
                        v.copyWith(
                          recipients: [
                            for (final x in v.recipients)
                              if (x.id != r.id) x,
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              const SizedBox(height: 6),
              Row(
                children: [
                  PillButton(
                    label: tr('Pessoa'),
                    icon: SpendleIcons.plus,
                    primary: false,
                    height: 30,
                    fontSize: 12,
                    onPressed: () async {
                      final name = await showTextDialog(
                        context,
                        title: tr('Quem recebe o {0}?', [v.name]),
                        hint: tr('Ex.: Ana'),
                        okLabel: tr('Adicionar'),
                      );
                      if (name == null ||
                          name.trim().isEmpty ||
                          !context.mounted) {
                        return;
                      }
                      final amount = await showMoneyDialog(
                        context,
                        title: tr('Quanto {0} recebe por mês?', [name.trim()]),
                        cents: v.recipients.isEmpty
                            ? 0
                            : v.recipients.last.amountCents,
                      );
                      if (!context.mounted) return;
                      await save(
                        v.copyWith(
                          recipients: [
                            ...v.recipients,
                            VoucherRecipient(
                              id: newId(),
                              name: name.trim(),
                              amountCents: amount ?? 0,
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          tr('{0} por mês', [formatCents(v.totalCents)]),
                          style: TextStyle(
                            color: c.text,
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
