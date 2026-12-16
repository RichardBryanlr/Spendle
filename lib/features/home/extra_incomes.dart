import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/i18n.dart';
import '../../core/money.dart';
import '../../core/year_month.dart';
import '../../data/models/models.dart';
import '../../data/repositories/spendle_repository.dart';
import '../../state/providers.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/spendle_widgets.dart';

/// Tamanho máximo do nome de uma receita (o banco recusa mais que isso).
const extraIncomeNameMax = 60;

/// Receitas extras do mês, em ordem de lançamento: a linha antiga (de quando
/// era um valor só por mês) vem primeiro.
List<ExtraIncome> extraIncomesOf(
  SpendleData? data,
  YearMonth month, {
  String? companyId,
}) {
  final list = [
    for (final (i, e)
        in (data?.extrasOf(companyId: companyId) ?? const <ExtraIncome>[])
            .indexed)
      if (e.month == month) (i, e),
  ];
  list.sort((a, b) {
    final x = a.$2.createdAt, y = b.$2.createdAt;
    if (x != null && y != null && x != y) return x.compareTo(y);
    return a.$1.compareTo(b.$1);
  });
  return [for (final (_, e) in list) e];
}

/// Grava a receita. Num banco ainda sem a migração 0020 (sem a coluna do
/// nome) grava de novo sem o nome, para o valor não se perder.
Future<void> saveExtraIncome(SpendleRepository repo, ExtraIncome income) async {
  try {
    await repo.extraIncomes.upsert(income);
  } catch (_) {
    if (income.name.isEmpty) rethrow;
    await repo.extraIncomes.upsert(income.copyWith(name: ''));
  }
}

/// Lista das receitas extras do mês: cada uma separada, com o nome, para
/// lançar uma de cada vez (200 da mãe, depois 50 de um amigo).
Future<void> showExtraIncomes(
  BuildContext context,
  WidgetRef ref,
  YearMonth month,
) => showSpendleDialog<void>(
  context,
  width: 440,
  builder: (_) => ExtraIncomesSheet(month: month),
);

class ExtraIncomesSheet extends ConsumerWidget {
  const ExtraIncomesSheet({super.key, required this.month});

  final YearMonth month;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = SpendleColors.of(context);
    final data = ref.watch(spendleDataProvider).value;
    final company = ref.watch(activeCompanyProvider);
    final readOnly = ref.watch(isReadOnlyMonthProvider);
    final items = extraIncomesOf(data, month, companyId: company?.id);
    final total = items.fold<int>(0, (s, e) => s + e.amountCents);

    Future<void> edit([ExtraIncome? income]) async {
      final result = await showExtraIncomeEditor(context, income: income);
      if (result == null || !context.mounted) return;
      final (cents, name) = result;
      final repo = ref.read(repositoryProvider);
      await runGuarded(context, () async {
        if (cents == 0) {
          if (income != null) await repo.extraIncomes.delete(income.id);
          return;
        }
        await saveExtraIncome(
          repo,
          income?.copyWith(amountCents: cents, name: name) ??
              ExtraIncome(
                id: newId(),
                month: month,
                amountCents: cents,
                name: name,
                companyId: company?.id,
              ),
        );
      });
    }

    Future<void> remove(ExtraIncome income) async {
      final label = income.name.isEmpty
          ? formatCents(income.amountCents)
          : income.name;
      if (!await confirmDelete(context, label) || !context.mounted) return;
      final repo = ref.read(repositoryProvider);
      await runGuarded(context, () => repo.extraIncomes.delete(income.id));
    }

    final rowStyle = TextStyle(color: c.onField, fontSize: 14);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DialogLabel(tr('Receitas extras de {0}', [month.longLabel()])),
        Container(
          padding: const EdgeInsets.fromLTRB(14, 8, 6, 8),
          decoration: BoxDecoration(
            color: c.fieldFill,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: c.fieldBorder, width: 1.2),
          ),
          child: items.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Text(
                    tr(
                      'Nenhuma receita extra neste mês. Presentes, um bico ou uma venda entram aqui, uma de cada vez.',
                    ),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: c.onField.withValues(alpha: 0.75),
                      fontSize: 13,
                    ),
                  ),
                )
              : ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 280),
                  child: ListView(
                    shrinkWrap: true,
                    padding: EdgeInsets.zero,
                    children: [
                      for (final e in items)
                        InkWell(
                          key: ValueKey('receita-${e.id}'),
                          borderRadius: BorderRadius.circular(12),
                          onTap: readOnly ? null : () => edit(e),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    e.name.isEmpty
                                        ? tr('Receita extra')
                                        : e.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: rowStyle,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  formatCents(e.amountCents),
                                  style: rowStyle.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                IconButton(
                                  tooltip: tr('Excluir'),
                                  onPressed: readOnly ? null : () => remove(e),
                                  icon: SpendleIcon(
                                    SpendleIcons.trash,
                                    color: c.onField.withValues(alpha: 0.7),
                                    size: 15,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
        ),
        if (items.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 48, 0),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    tr('Total do mês'),
                    style: TextStyle(
                      color: c.text,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                Text(
                  formatCents(total),
                  style: TextStyle(color: c.text, fontWeight: FontWeight.bold),
                ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(top: 16),
          child: Row(
            children: [
              Expanded(
                child: PillButton(
                  label: tr('Fechar'),
                  primary: false,
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: PillButton(
                  key: const ValueKey('receita-adicionar'),
                  label: tr('Adicionar receita'),
                  onPressed: readOnly ? null : () => edit(),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Nome e valor de uma receita extra. Devolve (centavos, nome), ou null se
/// cancelou. Valor zero numa receita que já existe apaga a receita.
Future<(int, String)?> showExtraIncomeEditor(
  BuildContext context, {
  ExtraIncome? income,
}) {
  final name = TextEditingController(text: income?.name ?? '');
  final value = TextEditingController(
    text: formatCents(income?.amountCents ?? 0),
  );
  (int, String) result() => (parseCents(value.text), name.text.trim());
  return showSpendleDialog<(int, String)>(
    context,
    builder: (ctx) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DialogLabel(
          income == null ? tr('Nova receita extra') : tr('Editar receita'),
        ),
        PillTextField(
          key: const ValueKey('receita-nome'),
          controller: name,
          hint: tr('De onde veio (ex.: presente da mãe)'),
          autofocus: income == null,
          inputFormatters: [
            LengthLimitingTextInputFormatter(extraIncomeNameMax),
          ],
        ),
        const SizedBox(height: 10),
        PillTextField(
          key: const ValueKey('receita-valor'),
          controller: value,
          autofocus: income != null,
          keyboardType: TextInputType.number,
          inputFormatters: [MoneyInputFormatter()],
          onSubmitted: (_) => Navigator.of(ctx).pop(result()),
        ),
        DialogActions(
          okLabel: income == null ? tr('Adicionar') : tr('Salvar'),
          onOk: () => Navigator.of(ctx).pop(result()),
        ),
      ],
    ),
  ).whenComplete(() {
    name.dispose();
    value.dispose();
  });
}
