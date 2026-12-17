import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/money.dart';
import '../../core/month_summary.dart';
import '../../core/year_month.dart';
import '../../data/models/models.dart';
import '../../state/providers.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/spendle_widgets.dart';
import 'expense_sheet.dart';
import 'installment_dialog.dart';
import '../offline/offline_status.dart';
import '../../core/i18n.dart';

/// Linha de "Despesas mensais":
/// [Nome] [R$ 0,00] [1/3 ou -] (o) [engrenagem] [lixeira]
class ExpenseRow extends ConsumerWidget {
  const ExpenseRow({super.key, required this.expense, required this.month});

  final Expense expense;
  final YearMonth month;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = SpendleColors.of(context);
    final repo = ref.read(repositoryProvider);
    final readOnly = ref.watch(isReadOnlyMonthProvider);
    final compact = isCompactWidth(context);

    Future<void> save(Expense e) =>
        runGuarded(context, () => repo.expenses.upsert(e));

    Future<void> remove() async {
      if (!await confirmDelete(context, expense.name) || !context.mounted) {
        return;
      }
      // Recorrente criada antes deste mês: encerra no mês anterior para não
      // apagar o histórico dos meses passados.
      if (!expense.isInstallment && expense.startMonth.isBefore(month)) {
        await save(expense.copyWith(endMonth: month.previous));
      } else {
        await runGuarded(context, () => repo.expenses.delete(expense.id));
      }
    }

    Future<void> settings() async {
      // Lido só ao abrir o diálogo: se a linha "assistisse" a todos os dados,
      // qualquer mudança em qualquer tabela reconstruiria todas as linhas.
      final data = ref.read(spendleDataProvider).value;
      final updated = await showInstallmentDialog(
        context,
        expense: expense,
        closingDayFor: (cardId) =>
            data?.closingDayFor(cardId, companyId: expense.companyId) ?? 1,
        // Despesas da casa não ficam em cartão pessoal; as da empresa só
        // nos cartões dela.
        cards: expense.householdId == null
            ? (data?.cardsFor(expense.companyId) ?? const [])
            : const [],
      );
      if (updated == null) return;
      if (updated.householdId == null && updated.cardId != expense.cardId) {
        ref
            .read(lastCardsProvider.notifier)
            .remember(updated.companyId, updated.cardId);
      }
      await save(updated);
    }

    final installment = expense.installmentLabel(month);
    final paid = expense.isPaidIn(month);
    // No app do celular a linha só mostra; tocar abre o painel da despesa,
    // com todos os campos e o Excluir.
    if (isMobileApp(context)) {
      return ItemRow(
        done: paid,
        onTap: readOnly
            ? null
            : () => showExpenseSheet(
                context,
                ref,
                expense: expense,
                month: month,
              ),
        name: PlainName(expense.name, muted: readOnly),
        details: (_) => [
          PlainAmount(expense.amountIn(month), muted: readOnly),
          PendingMark(table: 'expenses', id: expense.id),
          if (installment != null)
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  tr('parcela {0}', [installment]),
                  maxLines: 1,
                  style: TextStyle(
                    color: readOnly ? c.muted : c.text.withValues(alpha: 0.7),
                    fontSize: 13,
                  ),
                ),
              ),
            ),
        ],
        actions: [
          RoundCheck(
            value: paid,
            tooltip: tr('Pago'),
            onChanged: readOnly ? null : (_) => save(expense.togglePaid(month)),
          ),
        ],
      );
    }
    return ItemRow(
      done: paid,
      name: NameCell(
        value: expense.name,
        readOnly: readOnly,
        focusTitle: tr('Renomear despesa'),
        details: [
          formatCents(expense.amountIn(month)),
          if (installment != null) tr('parcela {0}', [installment]),
        ].join('  ·  '),
        onRename: (t) => save(expense.copyWith(name: t)),
      ),
      details: (phone) => [
        SizedBox(
          width: phone ? 104 : (compact ? 80 : 92),
          child: InlineField(
            value: formatCents(expense.amountIn(month)),
            money: true,
            readOnly: readOnly,
            textAlign: phone ? TextAlign.start : TextAlign.center,
            padding: phone ? phoneDetailPadding : InlineField.defaultPadding,
            onCommit: (t) {
              final v = parseCents(t);
              // Sem mudança (a última parcela mostra o resto do total).
              if (v == expense.amountIn(month)) return;
              save(expense.copyWith(amountCents: v));
            },
          ),
        ),
        if (phone && installment != null)
          // No celular a parcela divide a segunda linha com o valor; se o
          // espaço for curto, o texto diminui um pouco em vez de vazar.
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                tr('parcela {0}', [installment]),
                maxLines: 1,
                style: TextStyle(
                  color: readOnly ? c.muted : c.text.withValues(alpha: 0.7),
                  fontSize: 13,
                ),
              ),
            ),
          )
        else if (!phone)
          SizedBox(
            width: compact ? 32 : 44,
            child: Tooltip(
              message: expense.isInstallment
                  ? tr('Parcela atual / total')
                  : tr('Sem parcelamento'),
              child: Text(
                installment ?? '-',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: readOnly ? c.muted : c.text.withValues(alpha: 0.7),
                  fontSize: 13,
                ),
              ),
            ),
          ),
        PendingMark(table: 'expenses', id: expense.id),
        if (!phone) SizedBox(width: compact ? 4 : 6),
      ],
      actions: [
        RoundCheck(
          value: paid,
          tooltip: tr('Pago'),
          onChanged: readOnly ? null : (_) => save(expense.togglePaid(month)),
        ),
        if (!isPhoneLayout(context)) SizedBox(width: compact ? 4 : 6),
        GhostIconButton(
          icon: SpendleIcons.gear,
          tooltip: tr('Cartão e parcelas'),
          size: compact ? 26 : 30,
          color: readOnly ? c.muted : null,
          onPressed: readOnly ? null : settings,
        ),
        GhostIconButton(
          icon: SpendleIcons.trash,
          tooltip: tr('Excluir'),
          size: compact ? 26 : 30,
          color: readOnly ? c.muted : null,
          onPressed: readOnly ? null : remove,
        ),
      ],
    );
  }
}

/// Linha de "Gastos Avulsos": [Nome] [R$ 0,00] (o) [lixeira]
class OneOffRow extends ConsumerWidget {
  const OneOffRow({super.key, required this.item});

  final OneOffExpense item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = SpendleColors.of(context);
    final repo = ref.read(repositoryProvider);
    final readOnly = ref.watch(isReadOnlyMonthProvider);
    final compact = isCompactWidth(context);
    Future<void> save(OneOffExpense e) =>
        runGuarded(context, () => repo.oneOffs.upsert(e));

    if (isMobileApp(context)) {
      return ItemRow(
        done: item.paid,
        onTap: readOnly
            ? null
            : () => showOneOffSheet(context, ref, item: item),
        name: PlainName(item.name, muted: readOnly),
        details: (_) => [
          PlainAmount(item.amountCents, muted: readOnly),
          PendingMark(table: 'one_off_expenses', id: item.id),
        ],
        actions: [
          RoundCheck(
            value: item.paid,
            tooltip: tr('Pago'),
            onChanged: readOnly ? null : (v) => save(item.copyWith(paid: v)),
          ),
        ],
      );
    }
    return ItemRow(
      done: item.paid,
      name: NameCell(
        value: item.name,
        readOnly: readOnly,
        focusTitle: tr('Renomear gasto avulso'),
        details: formatCents(item.amountCents),
        onRename: (t) => save(item.copyWith(name: t)),
      ),
      details: (phone) => [
        SizedBox(
          width: phone ? 112 : (compact ? 80 : 92),
          child: InlineField(
            value: formatCents(item.amountCents),
            money: true,
            readOnly: readOnly,
            textAlign: phone ? TextAlign.start : TextAlign.center,
            padding: phone ? phoneDetailPadding : InlineField.defaultPadding,
            onCommit: (t) => save(item.copyWith(amountCents: parseCents(t))),
          ),
        ),
        PendingMark(table: 'one_off_expenses', id: item.id),
        if (!phone) SizedBox(width: compact ? 4 : 6),
      ],
      actions: [
        RoundCheck(
          value: item.paid,
          tooltip: tr('Pago'),
          onChanged: readOnly ? null : (v) => save(item.copyWith(paid: v)),
        ),
        if (!isPhoneLayout(context)) SizedBox(width: compact ? 4 : 6),
        GhostIconButton(
          icon: SpendleIcons.trash,
          tooltip: tr('Excluir'),
          color: readOnly ? c.muted : null,
          onPressed: readOnly
              ? null
              : () async {
                  if (await confirmDelete(context, item.name) &&
                      context.mounted) {
                    await runGuarded(
                      context,
                      () => repo.oneOffs.delete(item.id),
                    );
                  }
                },
        ),
      ],
    );
  }
}

/// Largura da coluna do valor, a mesma da linha de despesa em cada layout
/// (no app do celular, a de [PlainAmount]).
double amountColumnWidth(BuildContext context) => isMobileApp(context)
    ? 112
    : isPhoneLayout(context)
    ? 104
    : (isCompactWidth(context) ? 80 : 92);

/// Espaço vazio do tamanho de um botão da linha (ou do círculo de pago,
/// com [check]), para as linhas sem esse botão ficarem alinhadas às outras.
class EmptyActionSlot extends StatelessWidget {
  const EmptyActionSlot({super.key, this.check = false});

  final bool check;

  @override
  Widget build(BuildContext context) {
    final double width = isPhoneLayout(context)
        ? phoneTapTarget
        : check
        ? 20
        : (isCompactWidth(context) ? 26 : 30);
    return SizedBox(width: width);
  }
}

/// Cor da bolha das parcelas de financiamento: a cor forte do tema.
Color financingTint(SpendleColors c) => c.strong;

/// Cor da bolha do que passou do vale: âmbar, a cor de alerta do app (a
/// mesma da bolinha de fatura perto do limite).
Color voucherOverflowTint(SpendleColors c) => SpendleColors.warning;

/// Nome de uma linha pintada, com a etiqueta da bolha ao lado.
class BadgedName extends StatelessWidget {
  const BadgedName({
    super.key,
    required this.text,
    required this.badge,
    required this.tint,
    this.muted = false,
  });

  final String text;
  final String badge;
  final Color tint;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final phone = isPhoneLayout(context);
    // A etiqueta desce para a linha de baixo quando não cabe ao lado do
    // nome, para o nome não ser quebrado no meio da palavra.
    return Wrap(
      spacing: 6,
      runSpacing: 3,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          text,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: muted ? c.muted : c.text,
            fontSize: phone ? 15 : 14,
            height: 1.25,
            fontWeight: phone ? FontWeight.w600 : FontWeight.normal,
          ),
        ),
        RowBadge(text: badge, tint: tint),
      ],
    );
  }
}

/// O que passou de um vale no mês, nos gastos avulsos, numa bolha âmbar.
/// Não é um gasto salvo: vem da conta dos vales (já está na fatura) e some
/// sozinha quando os gastos voltam a caber no vale. O círculo marca como
/// pago no mês (guardado no vale, migração 0017); tocar na linha abre os
/// gastos com vale.
class VoucherOverflowRow extends ConsumerWidget {
  const VoucherOverflowRow({
    super.key,
    required this.overflow,
    required this.onOpen,
  });

  final VoucherOverflow overflow;
  final VoidCallback onOpen;

  static String labelFor(VoucherOverflow o) => o.voucher == null
      ? tr('Gastos sem vale além dos vales')
      : tr('Excedeu o {0}', [o.voucher!.name]);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = SpendleColors.of(context);
    final readOnly = ref.watch(isReadOnlyMonthProvider);
    final compact = isCompactWidth(context);
    final phone = isPhoneLayout(context);
    final label = labelFor(overflow);
    final tint = voucherOverflowTint(c);
    final mobile = isMobileApp(context);
    final voucher = overflow.voucher;
    final month = ref.watch(selectedMonthProvider);
    final paid = voucher?.isPaidIn(month) ?? false;
    final card = GhostIconButton(
      icon: SpendleIcons.card,
      tooltip: tr('Gastos com vales'),
      // Mesmo tamanho da lixeira dos avulsos.
      size: 30,
      onPressed: onOpen,
    );
    return Tooltip(
      message: tr(
        'Passou do valor do vale e já entrou na fatura. Some se os gastos voltarem a caber nele.',
      ),
      child: ItemRow(
        done: paid,
        onTap: onOpen,
        tint: tint,
        name: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onOpen,
          child: Padding(
            padding: phone
                ? EdgeInsets.zero
                : const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
            child: BadgedName(
              text: label,
              badge: tr('Vale'),
              tint: tint,
              muted: readOnly,
            ),
          ),
        ),
        details: (phone) => [
          SizedBox(
            width: phone ? 112 : (compact ? 80 : 92),
            child: Padding(
              padding: phone ? phoneDetailPadding : InlineField.defaultPadding,
              child: Text(
                formatCents(overflow.amountCents),
                maxLines: 1,
                textAlign: phone ? TextAlign.start : TextAlign.center,
                style: TextStyle(
                  color: readOnly ? c.muted : c.text,
                  fontSize: 14,
                ),
              ),
            ),
          ),
          // Pago marcado sem internet: a nuvem mostra que ainda vai subir.
          if (voucher != null) PendingMark(table: 'vouchers', id: voucher.id),
          if (!phone) SizedBox(width: compact ? 4 : 6),
        ],
        // Mesmas colunas da linha de gasto avulso: o círculo de pago no lugar
        // do círculo e o botão do cartão no lugar da lixeira (no app do
        // celular só fica o círculo; tocar na linha abre os gastos com vale).
        actions: [
          if (voucher == null)
            // O que passou dos gastos sem vale não tem onde guardar a marca.
            if (mobile) card else const EmptyActionSlot(check: true)
          else
            RoundCheck(
              value: paid,
              tooltip: tr('Pago'),
              onChanged: readOnly
                  ? null
                  : (_) => runGuarded(
                      context,
                      () => ref
                          .read(repositoryProvider)
                          .vouchers
                          .upsert(voucher.togglePaid(month)),
                    ),
            ),
          if (!mobile) ...[if (!phone) SizedBox(width: compact ? 4 : 6), card],
        ],
      ),
    );
  }
}

/// Parcela de um financiamento na lista de despesas do mês, numa bolha da
/// cor do tema com a etiqueta "Financiamento". O valor vem da tabela do
/// financiamento e o círculo marca a parcela do mês como paga; para mudar
/// algo, a engrenagem abre a tela de financiamentos.
class FinancingRow extends ConsumerWidget {
  const FinancingRow({
    super.key,
    required this.installment,
    required this.month,
    required this.onOpen,
  });

  final FinancingInstallment installment;
  final YearMonth month;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = SpendleColors.of(context);
    final f = installment.financing;
    final readOnly = ref.watch(isReadOnlyMonthProvider);
    final compact = isCompactWidth(context);
    final paid = f.isPaidIn(month);
    final phone = isPhoneLayout(context);
    final label = tr('parcela {0}', [installment.label]);
    final style = TextStyle(
      color: readOnly ? c.muted : c.text.withValues(alpha: 0.7),
      fontSize: 13,
    );
    final mobile = isMobileApp(context);
    final tint = financingTint(c);
    return ItemRow(
      done: paid,
      tint: tint,
      onTap: mobile ? onOpen : null,
      name: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onOpen,
        child: Padding(
          padding: phone
              ? EdgeInsets.zero
              : const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          child: BadgedName(
            text: f.name,
            badge: tr('Financiamento'),
            tint: tint,
            muted: readOnly,
          ),
        ),
      ),
      details: (phone) => [
        SizedBox(
          width: amountColumnWidth(context),
          child: Padding(
            padding: phone ? phoneDetailPadding : InlineField.defaultPadding,
            child: Text(
              formatCents(installment.amountCents),
              maxLines: 1,
              textAlign: phone ? TextAlign.start : TextAlign.center,
              style: TextStyle(
                color: readOnly ? c.muted : c.text,
                fontSize: 14,
              ),
            ),
          ),
        ),
        if (phone)
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(tr(label), maxLines: 1, style: style),
            ),
          )
        else ...[
          SizedBox(
            width: compact ? 32 : 44,
            child: Tooltip(
              message: tr('Financiamento: parcela atual / total'),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(installment.label, style: style),
              ),
            ),
          ),
        ],
        // Pago marcado sem internet: a nuvem mostra que ainda vai subir.
        // Mesmo lugar da nuvem nas despesas.
        PendingMark(table: 'financings', id: f.id),
        if (!phone) SizedBox(width: compact ? 4 : 6),
      ],
      actions: [
        RoundCheck(
          value: paid,
          tooltip: tr('Pago'),
          onChanged: readOnly
              ? null
              : (_) => runGuarded(
                  context,
                  () => ref
                      .read(repositoryProvider)
                      .financings
                      .upsert(f.togglePaid(month)),
                ),
        ),
        if (!phone) SizedBox(width: compact ? 4 : 6),
        if (!mobile)
          GhostIconButton(
            icon: SpendleIcons.gear,
            tooltip: tr('Financiamento'),
            size: compact ? 26 : 30,
            onPressed: onOpen,
          ),
        // A parcela se apaga na tela de financiamentos; o espaço da lixeira
        // fica vazio para as colunas baterem com as despesas.
        if (!mobile) const EmptyActionSlot(),
      ],
    );
  }
}

/// Linha de um vale que a empresa paga para as pessoas, na lista de
/// despesas mensais da empresa:
/// [Nome · Vale distribuído] [R$ total] [n pessoas] (o) [engrenagem]
/// O círculo marca que a empresa já carregou o vale no mês. Os valores e
/// quem recebe mudam na tela dos vales da empresa.
class CompanyVoucherRow extends ConsumerWidget {
  const CompanyVoucherRow({
    super.key,
    required this.voucher,
    required this.month,
    required this.onOpen,
  });

  final CompanyVoucher voucher;
  final YearMonth month;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = SpendleColors.of(context);
    final v = voucher;
    final readOnly = ref.watch(isReadOnlyMonthProvider);
    final compact = isCompactWidth(context);
    final paid = v.isPaidIn(month);
    final phone = isPhoneLayout(context);
    final mobile = isMobileApp(context);
    final tint = financingTint(c);
    final n = v.recipients.length;
    final people = n == 1 ? tr('1 pessoa') : tr('{0} pessoas', [n]);
    final style = TextStyle(
      color: readOnly ? c.muted : c.text.withValues(alpha: 0.7),
      fontSize: 13,
    );
    return ItemRow(
      done: paid,
      tint: tint,
      onTap: mobile ? onOpen : null,
      name: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onOpen,
        child: Padding(
          padding: phone
              ? EdgeInsets.zero
              : const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          child: BadgedName(
            text: v.name,
            badge: tr('Vale distribuído'),
            tint: tint,
            muted: readOnly,
          ),
        ),
      ),
      details: (phone) => [
        SizedBox(
          width: amountColumnWidth(context),
          child: Padding(
            padding: phone ? phoneDetailPadding : InlineField.defaultPadding,
            child: Text(
              formatCents(v.totalCents),
              maxLines: 1,
              textAlign: phone ? TextAlign.start : TextAlign.center,
              style: TextStyle(
                color: readOnly ? c.muted : c.text,
                fontSize: 14,
              ),
            ),
          ),
        ),
        if (phone)
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(people, maxLines: 1, style: style),
            ),
          )
        else
          SizedBox(
            width: compact ? 32 : 44,
            child: Tooltip(
              message: tr('Quantas pessoas recebem este vale'),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text('$n', style: style),
              ),
            ),
          ),
        PendingMark(table: 'company_vouchers', id: v.id),
        if (!phone) SizedBox(width: compact ? 4 : 6),
      ],
      actions: [
        RoundCheck(
          value: paid,
          tooltip: tr('Carregado'),
          onChanged: readOnly
              ? null
              : (_) => runGuarded(
                  context,
                  () => ref
                      .read(repositoryProvider)
                      .companyVouchers
                      .upsert(v.togglePaid(month)),
                ),
        ),
        if (!phone) SizedBox(width: compact ? 4 : 6),
        if (!mobile)
          GhostIconButton(
            icon: SpendleIcons.gear,
            tooltip: tr('Vales da empresa'),
            size: compact ? 26 : 30,
            onPressed: onOpen,
          ),
        // O vale se apaga na tela dos vales da empresa; o espaço da lixeira
        // fica vazio para as colunas baterem com as despesas.
        if (!mobile) const EmptyActionSlot(),
      ],
    );
  }
}

/// Nome de uma linha no app do celular: só texto (tocar na linha abre o
/// painel do item).
class PlainName extends StatelessWidget {
  const PlainName(this.text, {super.key, this.muted = false});

  final String text;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return Text(
      tr(text),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: muted ? c.muted : c.text,
        fontSize: 15,
        height: 1.25,
        fontWeight: FontWeight.w600,
      ),
    );
  }
}

/// Valor de uma linha no app do celular: só texto.
class PlainAmount extends StatelessWidget {
  const PlainAmount(this.cents, {super.key, this.muted = false});

  final int cents;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return SizedBox(
      width: 112,
      child: Padding(
        padding: phoneDetailPadding,
        child: Text(
          formatCents(cents),
          maxLines: 1,
          style: TextStyle(color: muted ? c.muted : c.text, fontSize: 14),
        ),
      ),
    );
  }
}
