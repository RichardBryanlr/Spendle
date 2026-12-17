import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/i18n.dart';
import '../../core/money.dart';
import '../../core/month_summary.dart';
import '../../data/models/models.dart';
import '../../state/providers.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/glass.dart';
import '../../ui/widgets/secondary_screen.dart';
import '../../ui/widgets/spendle_widgets.dart';

/// Pede o nome, cria a empresa e já abre o perfil dela na tela inicial.
Future<void> createCompany(BuildContext context, WidgetRef ref) async {
  final name = await showTextDialog(
    context,
    title: tr('Nome da empresa:'),
    hint: tr('Ex.: Minha Empresa'),
    okLabel: tr('Criar'),
  );
  if (name == null || name.isEmpty || !context.mounted) return;
  final repo = ref.read(repositoryProvider);
  final data = ref.read(spendleDataProvider).value;
  final company = Company(
    id: newId(),
    name: name,
    closingDay: data?.settings.closingDay ?? 1,
    position: data?.companies.length ?? 0,
  );
  await runGuarded(context, () async {
    await repo.companies.upsert(company);
    ref.read(selectedSpaceProvider.notifier).select(company.id);
    ref.read(selectedCardProvider.notifier).select(null);
  });
}

/// Empresas: quem tem ou administra empresas lança as despesas de cada uma
/// separadas das pessoais. Na tela inicial, o botão redondo do canto superior esquerdo troca entre
/// "Pessoal" e cada empresa; cada uma tem receita, despesas, gastos avulsos,
/// cartões e lista de compras próprios.
class CompaniesScreen extends ConsumerWidget {
  const CompaniesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(spendleDataProvider);
    final month = ref.watch(selectedMonthProvider);
    final unavailable = ref.watch(companiesUnavailableProvider);
    return SecondaryScreen(
      title: tr('Empresas'),
      body: AsyncBody(
        value: data,
        builder: (d) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: d.companies.isEmpty
                  ? EmptyState(
                      art: SpendleArt.companies,
                      title: unavailable
                          ? tr('Empresas ainda não ativadas')
                          : tr('Separe as contas da empresa'),
                      hint: unavailable
                          ? tr(
                              'O banco de dados ainda não tem a tabela de empresas. Rode a migração 0006 no Supabase e abra o app de novo.',
                            )
                          : tr(
                              'Crie uma empresa para lançar as despesas dela longe das suas. No botão redondo do canto superior esquerdo da tela inicial você troca entre Pessoal e cada empresa.',
                            ),
                    )
                  : ListView(
                      padding: const EdgeInsets.only(bottom: 12),
                      children: [
                        for (final co in d.companies)
                          _CompanyCard(
                            key: ValueKey(co.id),
                            company: co,
                            summary: d.companySummary(co, month),
                            monthLabel: month.longLabel(),
                          ),
                      ],
                    ),
            ),
            const SizedBox(height: 12),
            PillButton(
              label: tr('Criar empresa'),
              icon: SpendleIcons.briefcase,
              onPressed: unavailable ? null : () => createCompany(context, ref),
            ),
          ],
        ),
      ),
    );
  }
}

class _CompanyCard extends ConsumerWidget {
  const _CompanyCard({
    super.key,
    required this.company,
    required this.summary,
    required this.monthLabel,
  });

  final Company company;
  final MonthSummary summary;
  final String monthLabel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = SpendleColors.of(context);
    final repo = ref.read(repositoryProvider);
    Future<void> save(Company co) =>
        runGuarded(context, () => repo.companies.upsert(co));
    final small = TextStyle(color: c.text.withValues(alpha: 0.7), fontSize: 12);

    Future<void> editMoney(
      String title,
      int cents,
      Company Function(int) f,
    ) async {
      final v = await showMoneyDialog(context, title: title, cents: cents);
      if (v != null) await save(f(v));
    }

    Future<void> editClosing() async {
      final text = await showTextDialog(
        context,
        title: tr('Dia de fechamento (1 a 31):'),
        initial: '${company.closingDay}',
      );
      final day = int.tryParse(text ?? '');
      if (day != null) {
        await save(company.copyWith(closingDay: day.clamp(1, 31)));
      }
    }

    Widget valueRow(String label, String value, VoidCallback onTap) => RowCard(
      children: [
        Expanded(
          child: Text(label, style: TextStyle(color: c.text, fontSize: 14)),
        ),
        InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  value,
                  style: TextStyle(
                    color: c.text,
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(width: 6),
                SpendleIcon(SpendleIcons.pencil, color: c.icons2, size: 13),
              ],
            ),
          ),
        ),
      ],
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Glass(
        radius: 22,
        color: c.area,
        opacity: 0.55,
        blur: 14,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  SpendleIcon(
                    SpendleIcons.briefcase,
                    color: c.strong,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Builder(
                      builder: (nameContext) => InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () async {
                          final name = await showRenameFocus(
                            nameContext,
                            title: tr('Nome da empresa'),
                            initial: company.name,
                            from: itemRectOf(nameContext),
                          );
                          if (name != null &&
                              name.isNotEmpty &&
                              name != company.name) {
                            await save(company.copyWith(name: name));
                          }
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Text(
                            company.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: c.text,
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              valueRow(
                tr('Receita mensal'),
                formatCents(company.revenueCents),
                () => editMoney(
                  tr('Receita mensal da empresa:'),
                  company.revenueCents,
                  (v) => company.copyWith(revenueCents: v),
                ),
              ),
              valueRow(
                tr('Separado para gastar no mês'),
                formatCents(company.reserveCents),
                () => editMoney(
                  tr('Livre para gastar da empresa no mês:'),
                  company.reserveCents,
                  (v) => company.copyWith(reserveCents: v),
                ),
              ),
              valueRow(
                tr('Fechamento'),
                tr('Dia {0}', [company.closingDay]),
                editClosing,
              ),
              const SizedBox(height: 4),
              Text(
                tr('Em {0}: despesas {1}, saldo {2}', [
                  monthLabel,
                  formatCents(summary.billTotal),
                  formatCents(summary.balance),
                ]),
                style: small,
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: PillButton(
                      label: tr('Abrir'),
                      height: 36,
                      onPressed: () {
                        ref
                            .read(selectedSpaceProvider.notifier)
                            .select(company.id);
                        ref.read(selectedCardProvider.notifier).select(null);
                        Navigator.of(context).pop();
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: PillButton(
                      label: tr('Excluir'),
                      primary: false,
                      height: 36,
                      onPressed: () => deleteCompany(context, ref, company),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Exclui a empresa e tudo que é dela (despesas, avulsos, cartões, receitas
/// extras e lista de compras). No Supabase o banco também apaga em cascata;
/// apagar aqui antes deixa o modo demonstração e os testes iguais.
Future<void> deleteCompany(
  BuildContext context,
  WidgetRef ref,
  Company company,
) async {
  if (!await confirmDeleteCompany(context, company.name) || !context.mounted) {
    return;
  }
  final repo = ref.read(repositoryProvider);
  final data = ref.read(spendleDataProvider).value;
  final shopping = ref.read(shoppingItemsProvider).value ?? const [];
  if (ref.read(selectedSpaceProvider) == company.id) {
    ref.read(selectedSpaceProvider.notifier).select(null);
    ref.read(selectedCardProvider.notifier).select(null);
  }
  bool mine(String? id) => id == company.id;
  await runGuarded(context, () async {
    for (final e in data?.expenses ?? const <Expense>[]) {
      if (mine(e.companyId)) await repo.expenses.delete(e.id);
    }
    for (final o in data?.oneOffs ?? const <OneOffExpense>[]) {
      if (mine(o.companyId)) await repo.oneOffs.delete(o.id);
    }
    for (final x in data?.extras ?? const <ExtraIncome>[]) {
      if (mine(x.companyId)) await repo.extraIncomes.delete(x.id);
    }
    for (final i in shopping) {
      if (mine(i.companyId)) await repo.shoppingItems.delete(i.id);
    }
    for (final card in data?.cards ?? const <SpendleCard>[]) {
      if (mine(card.companyId)) await repo.cards.delete(card.id);
    }
    for (final v in data?.companyVouchers ?? const <CompanyVoucher>[]) {
      if (mine(v.companyId)) await repo.companyVouchers.delete(v.id);
    }
    await repo.companies.delete(company.id);
  });
}

Future<bool> confirmDeleteCompany(BuildContext context, String name) async {
  final result = await showSpendleDialog<bool>(
    context,
    builder: (ctx) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DialogLabel(tr('Excluir a empresa "{0}"?', [name])),
        Text(
          tr(
            'As despesas, gastos avulsos, cartões, receitas, vales e a lista de compras dela também serão excluídos. Suas finanças pessoais não mudam.',
          ),
          textAlign: TextAlign.center,
          style: TextStyle(color: SpendleColors.of(ctx).muted, fontSize: 12),
        ),
        DialogActions(
          okLabel: tr('Excluir'),
          danger: true,
          onOk: () => Navigator.of(ctx).pop(true),
        ),
      ],
    ),
  );
  return result ?? false;
}
