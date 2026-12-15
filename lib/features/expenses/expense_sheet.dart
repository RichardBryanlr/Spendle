import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/billing.dart';
import '../../core/money.dart';
import '../../core/year_month.dart';
import '../../data/models/models.dart';
import '../../state/providers.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/secondary_screen.dart';
import '../../ui/widgets/spendle_widgets.dart';
import 'bulk_delete.dart';
import 'installment_dialog.dart';
import 'installment_value.dart';
import '../tutorial/tutorial.dart';
import '../../core/i18n.dart';

/// Painel do celular para adicionar uma despesa mensal ou um gasto avulso
/// (o + da tela inicial): nome, valor, cartão e, nas mensais, parcelas.
/// Substitui a linha "Despesa R$ 0,00" que o + criava.
Future<void> showNewExpenseSheet(
  BuildContext context,
  WidgetRef ref, {
  required YearMonth month,
  required bool oneOff,
}) async {
  final house = ref.read(activeHouseholdProvider);
  final company = house == null ? ref.read(activeCompanyProvider) : null;
  final data = ref.read(spendleDataProvider).value;
  final result = await showSpendleDialog<_FormResult>(
    context,
    builder: (_) => _ExpenseForm(
      title: oneOff ? tr('Novo gasto avulso') : tr('Nova despesa mensal'),
      oneOff: oneOff,
      month: month,
      cards: house == null
          ? (data?.cardsFor(company?.id) ?? const [])
          : const [],
      // Já vem com o último cartão usado (ou o filtrado no carrossel).
      cardId: ref.read(newExpenseCardProvider),
      closingDayFor: (id) =>
          data?.closingDayFor(id, companyId: company?.id) ?? 1,
    ),
  );
  if (result == null || !context.mounted) return;
  if (house == null) {
    ref.read(lastCardsProvider.notifier).remember(company?.id, result.cardId);
  }
  final repo = ref.read(repositoryProvider);
  if (oneOff) {
    await runGuarded(
      context,
      () => repo.oneOffs.upsert(
        OneOffExpense(
          id: newId(),
          month: month,
          name: result.name,
          amountCents: result.amountCents,
          cardId: result.cardId,
          householdId: house?.id,
          companyId: company?.id,
        ),
      ),
    );
    return;
  }
  final n = result.installments;
  await runGuarded(
    context,
    () => repo.expenses.upsert(
      Expense(
        id: newId(),
        name: result.name,
        amountCents: result.amountCents,
        startMonth: n > 1 ? result.firstBill! : month,
        installments: n > 1 ? n : null,
        purchaseDate: n > 1 ? result.purchaseDate : null,
        cardId: result.cardId,
        householdId: house?.id,
        companyId: company?.id,
        totalCents: n > 1 ? result.totalCents : null,
      ),
    ),
  );
}

/// Painel de uma despesa mensal (tocar na linha, no celular): nome, valor,
/// pago, cartão e parcelas, e Excluir.
Future<void> showExpenseSheet(
  BuildContext context,
  WidgetRef ref, {
  required Expense expense,
  required YearMonth month,
}) async {
  final data = ref.read(spendleDataProvider).value;
  final repo = ref.read(repositoryProvider);
  final result = await showSpendleDialog<_FormResult>(
    context,
    builder: (_) => _ExpenseForm(
      title: tr('Despesa'),
      oneOff: false,
      month: month,
      name: expense.name,
      amountCents: expense.amountCents,
      paid: expense.isPaidIn(month),
      expense: expense,
      cards: expense.householdId == null
          ? (data?.cardsFor(expense.companyId) ?? const [])
          : const [],
      cardId: expense.cardId,
      closingDayFor: (id) =>
          data?.closingDayFor(id, companyId: expense.companyId) ?? 1,
    ),
  );
  if (result == null || !context.mounted) return;
  if (result.delete) {
    if (await confirmDelete(context, expense.name) && context.mounted) {
      await runGuarded(
        context,
        () => removeExpenseFromMonth(ref, expense, month),
      );
    }
    return;
  }
  var e = (result.expense ?? expense).copyWith(
    name: result.name,
    amountCents: result.amountCents,
  );
  if (e.isPaidIn(month) != result.paid) e = e.togglePaid(month);
  if (e.householdId == null && e.cardId != expense.cardId) {
    ref.read(lastCardsProvider.notifier).remember(e.companyId, e.cardId);
  }
  await runGuarded(context, () => repo.expenses.upsert(e));
}

/// Painel de um gasto avulso (tocar na linha, no celular).
Future<void> showOneOffSheet(
  BuildContext context,
  WidgetRef ref, {
  required OneOffExpense item,
}) async {
  final data = ref.read(spendleDataProvider).value;
  final repo = ref.read(repositoryProvider);
  final result = await showSpendleDialog<_FormResult>(
    context,
    builder: (_) => _ExpenseForm(
      title: tr('Gasto avulso'),
      oneOff: true,
      month: item.month,
      name: item.name,
      amountCents: item.amountCents,
      paid: item.paid,
      editing: true,
      cards: item.householdId == null
          ? (data?.cardsFor(item.companyId) ?? const [])
          : const [],
      cardId: item.cardId,
      closingDayFor: (id) =>
          data?.closingDayFor(id, companyId: item.companyId) ?? 1,
    ),
  );
  if (result == null || !context.mounted) return;
  if (result.delete) {
    if (await confirmDelete(context, item.name) && context.mounted) {
      await runGuarded(context, () => repo.oneOffs.delete(item.id));
    }
    return;
  }
  final updated = item.copyWith(
    name: result.name,
    amountCents: result.amountCents,
    paid: result.paid,
    cardId: result.cardId,
    clearCard: result.cardId == null,
  );
  if (item.householdId == null && updated.cardId != item.cardId) {
    ref
        .read(lastCardsProvider.notifier)
        .remember(item.companyId, updated.cardId);
  }
  await runGuarded(context, () => repo.oneOffs.upsert(updated));
}

class _FormResult {
  const _FormResult({
    required this.name,
    required this.amountCents,
    required this.cardId,
    this.installments = 1,
    this.firstBill,
    this.purchaseDate,
    this.paid = false,
    this.expense,
    this.totalCents,
  }) : delete = false;

  const _FormResult.delete()
    : name = '',
      amountCents = 0,
      cardId = null,
      installments = 1,
      firstBill = null,
      purchaseDate = null,
      paid = false,
      expense = null,
      totalCents = null,
      delete = true;

  final String name;
  final int amountCents;
  final String? cardId;
  final int installments;
  final YearMonth? firstBill;
  final DateTime? purchaseDate;
  final bool paid;

  /// Total da dívida, quando a parcelada foi digitada pelo total.
  final int? totalCents;

  /// Despesa com cartão e parcelas já trocados pelo diálogo de parcelas.
  final Expense? expense;
  final bool delete;
}

class _ExpenseForm extends StatefulWidget {
  const _ExpenseForm({
    required this.title,
    required this.oneOff,
    required this.month,
    required this.cards,
    required this.cardId,
    required this.closingDayFor,
    this.name = '',
    this.amountCents = 0,
    this.paid = false,
    this.expense,
    this.editing = false,
  });

  final String title;
  final bool oneOff;
  final YearMonth month;
  final List<SpendleCard> cards;
  final String? cardId;
  final int Function(String? cardId) closingDayFor;
  final String name;
  final int amountCents;
  final bool paid;

  /// Despesa mensal sendo editada (null = nova ou gasto avulso).
  final Expense? expense;
  final bool editing;

  @override
  State<_ExpenseForm> createState() => _ExpenseFormState();
}

class _ExpenseFormState extends State<_ExpenseForm> {
  late final _name = TextEditingController(text: widget.name);
  late final _value = TextEditingController(
    text: formatCents(widget.amountCents),
  );
  final _count = TextEditingController(text: '1');
  late String? _cardId = widget.cardId;
  late bool _paid = widget.paid;
  late Expense? _expense = widget.expense;
  bool _tried = false;

  /// Parcelado: o valor digitado é o total da dívida (true) ou o de cada
  /// parcela (false).
  bool _byTotal = false;

  bool get _parcelado => !_editing && !widget.oneOff && (_n ?? 1) > 1;

  /// Valor de cada parcela, vindo do total quando for o caso.
  int get _parcelCents {
    final cents = parseCents(_value.text);
    return _parcelado && _byTotal ? installmentFromTotal(cents, _n!) : cents;
  }

  bool get _editing => widget.editing || widget.expense != null;
  bool get _nameOk => _name.text.trim().isNotEmpty;
  int? get _n {
    final n = int.tryParse(_count.text.trim());
    return n == null || n < 1 || n > 420 ? null : n;
  }

  bool get _valueOk => parseCents(_value.text) > 0 || (_n ?? 1) == 1;
  bool get _valid => _nameOk && _n != null && _valueOk;

  DateTime get _purchase {
    final now = DateTime.now();
    return widget.month == YearMonth.fromDate(now)
        ? now
        : widget.month.dateAt(1);
  }

  YearMonth get _firstBill =>
      billMonthFor(_purchase, widget.closingDayFor(_cardId));

  @override
  void dispose() {
    _name.dispose();
    _value.dispose();
    _count.dispose();
    super.dispose();
  }

  void _ok() {
    setState(() => _tried = true);
    if (!_valid) return;
    Navigator.of(context).pop(
      _FormResult(
        name: _name.text.trim(),
        amountCents: _parcelCents,
        cardId: _cardId,
        installments: _n ?? 1,
        firstBill: _firstBill,
        purchaseDate: _purchase,
        paid: _paid,
        expense: _expense,
        totalCents: _parcelado && _byTotal ? parseCents(_value.text) : null,
      ),
    );
  }

  Future<void> _installments() async {
    final base = (_expense ?? widget.expense!).copyWith(
      amountCents: parseCents(_value.text),
    );
    final updated = await showInstallmentDialog(
      context,
      expense: base,
      closingDayFor: widget.closingDayFor,
      cards: widget.cards,
    );
    if (updated != null && mounted) {
      setState(() {
        _expense = updated;
        _cardId = updated.cardId;
        // O valor pode ter vindo do total da dívida, digitado lá.
        _value.text = formatCents(updated.amountCents);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final n = _n;
    final current = _expense ?? widget.expense;
    final installment = current?.installmentLabel(widget.month);
    final cardName =
        widget.cards.where((x) => x.id == _cardId).firstOrNull?.name ??
        tr('Sem cartão definido');
    final cents = parseCents(_value.text);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Header(
          title: widget.title,
          kind: widget.oneOff ? tr('Gasto avulso') : tr('Despesa mensal'),
          month: widget.month.longLabel(),
          installment: installment,
        ),
        const SizedBox(height: 16),
        FieldLabel(tr('Nome'), icon: SpendleIcons.pencil),
        PillTextField(
          controller: _name,
          autofocus: !_editing,
          hint: widget.oneOff ? tr('Ex.: Cinema') : tr('Ex.: Internet'),
          error: _tried && !_nameOk,
          textAlign: TextAlign.start,
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 14),
        FieldLabel(
          _parcelado && _byTotal
              ? tr('Valor total da dívida')
              : installment != null || (n != null && n > 1)
              ? tr('Valor da parcela')
              : tr('Valor'),
          icon: SpendleIcons.addMoney,
        ),
        PillTextField(
          controller: _value,
          error: _tried && !_valueOk,
          keyboardType: TextInputType.number,
          inputFormatters: [MoneyInputFormatter()],
          textAlign: TextAlign.start,
          onChanged: (_) => setState(() {}),
        ),
        if (!_editing && !widget.oneOff) ...[
          const SizedBox(height: 14),
          TipBubble.single(SpendleTip.installments),
          FieldLabel(
            tr('Parcelas'),
            icon: SpendleIcons.receipt,
            trailing: tr('1 = todo mês'),
          ),
          PillTextField(
            controller: _count,
            error: n == null,
            keyboardType: TextInputType.number,
            textAlign: TextAlign.start,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onChanged: (_) => setState(() {}),
          ),
        ],
        if (_parcelado) ...[
          const SizedBox(height: 14),
          // O valor digitado é o de cada parcela ou o total da dívida; o
          // outro aparece calculado logo abaixo.
          FieldLabel(tr('O valor digitado é')),
          PillTabs(
            key: const ValueKey('valor-parcela-ou-total'),
            labels: [tr('Da parcela'), tr('Total da dívida')],
            index: _byTotal ? 1 : 0,
            onChanged: (i) => setState(() => _byTotal = i == 1),
          ),
        ],
        if (widget.cards.isNotEmpty &&
            (widget.oneOff || widget.expense == null)) ...[
          const SizedBox(height: 14),
          FieldLabel(tr('Cartão'), icon: SpendleIcons.card),
          PillDropdown<String?>(
            label: cardName,
            items: [
              (null, tr('Sem cartão definido')),
              for (final x in widget.cards) (x.id, x.name),
            ],
            onSelected: (id) => setState(() => _cardId = id),
            isSelected: (id) => id == _cardId,
            height: 44,
          ),
        ],
        if (!_editing && !widget.oneOff && n != null && n > 1) ...[
          const SizedBox(height: 10),
          Text(
            cents <= 0
                ? (_byTotal
                      ? tr('Informe o valor total da dívida')
                      : tr('Informe o valor de cada parcela'))
                : _byTotal
                ? _totalSplit(_firstBill.longLabel(), cents, n)
                : tr('1ª parcela: {0}\nTotal: {1}', [
                    _firstBill.longLabel(),
                    formatCents(cents * n),
                  ]),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: cents <= 0 ? SpendleColors.danger : c.text,
              fontSize: 13,
              height: 1.5,
            ),
          ),
        ],
        if (_editing) ...[
          const SizedBox(height: 18),
          _PaidToggle(
            value: _paid,
            onChanged: (v) => setState(() => _paid = v),
          ),
        ],
        if (widget.expense != null) ...[
          const SizedBox(height: 10),
          _OptionTile(
            icon: SpendleIcons.card,
            label: tr('Cartão e parcelas'),
            value: installment == null
                ? cardName
                : tr('{0} · parcela {1}', [cardName, installment]),
            onTap: _installments,
          ),
        ],
        const SizedBox(height: 4),
        DialogActions(
          onOk: _ok,
          okLabel: _editing ? tr('Salvar') : tr('Adicionar'),
          okEnabled: _valid,
        ),
        if (_editing) ...[
          const SizedBox(height: 12),
          PillButton(
            label: widget.oneOff ? tr('Excluir gasto') : tr('Excluir despesa'),
            icon: SpendleIcons.trash,
            height: 40,
            background: SpendleColors.danger,
            foreground: Colors.white,
            onPressed: () =>
                Navigator.of(context).pop(const _FormResult.delete()),
          ),
        ],
      ],
    );
  }
}

/// Topo do painel: título grande à esquerda, o tipo e o mês embaixo, e a
/// parcela do mês num selo à direita.
class _Header extends StatelessWidget {
  const _Header({
    required this.title,
    required this.kind,
    required this.month,
    this.installment,
  });

  final String title;
  final String kind;
  final String month;
  final String? installment;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr(title),
                  style: TextStyle(
                    color: c.text,
                    fontSize: 21,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '$kind · $month',
                  style: TextStyle(
                    color: c.text.withValues(alpha: 0.65),
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
          if (installment != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: c.mainButtons,
                borderRadius: BorderRadius.circular(14),
                border: c.edgeBorder(c.mainButtons),
              ),
              child: Text(
                tr('parcela {0}', [installment]),
                style: TextStyle(
                  color: c.icons1,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// "Pago neste mês": a pílula inteira é o botão e muda de cor quando a
/// despesa está paga, para o estado ficar claro de longe.
class _PaidToggle extends StatelessWidget {
  const _PaidToggle({required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final fg = value ? c.icons1 : c.text;
    final h = isPhoneLayout(context) ? 52.0 : 46.0;
    return Semantics(
      button: true,
      toggled: value,
      label: tr('Pago neste mês'),
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onChanged(!value),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          height: h,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: value ? c.mainButtons : c.fieldFill,
            borderRadius: BorderRadius.circular(h / 2),
            border: value
                ? c.edgeBorder(c.mainButtons)
                : Border.all(color: c.fieldBorder, width: 1.2),
          ),
          child: Row(
            children: [
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                transitionBuilder: (child, anim) =>
                    ScaleTransition(scale: anim, child: child),
                child: Container(
                  key: ValueKey(value),
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: value ? c.icons1 : Colors.transparent,
                    border: Border.all(
                      color: value ? c.icons1 : c.icons2,
                      width: 1.6,
                    ),
                  ),
                  child: value
                      ? Center(
                          child: SpendleIcon(
                            SpendleIcons.check,
                            color: c.mainButtons,
                            size: 14,
                          ),
                        )
                      : null,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  tr('Pago neste mês'),
                  style: TextStyle(
                    color: fg,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              AnimatedDefaultTextStyle(
                duration: const Duration(milliseconds: 220),
                style: TextStyle(
                  color: fg.withValues(alpha: 0.85),
                  fontSize: 13,
                  fontFamily: DefaultTextStyle.of(context).style.fontFamily,
                ),
                child: Text(value ? tr('Pago') : tr('Em aberto')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Linha que abre outra opção: ícone, rótulo em destaque, o valor atual e
/// uma seta, para ficar claro que dá para tocar.
class _OptionTile extends StatelessWidget {
  const _OptionTile({
    required this.icon,
    required this.label,
    required this.value,
    required this.onTap,
  });

  final SpendleIcons icon;
  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return Material(
      color: c.fieldFill,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: c.fieldBorder, width: 1.2),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 10, 14, 10),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: c.mainButtons,
                  shape: BoxShape.circle,
                  border: c.edgeBorder(c.mainButtons),
                ),
                alignment: Alignment.center,
                child: SpendleIcon(icon, color: c.icons1, size: 15),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr(label),
                      style: TextStyle(
                        color: c.labelColor,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: c.text, fontSize: 15),
                    ),
                  ],
                ),
              ),
              SpendleIcon(
                SpendleIcons.rightArrow,
                color: c.text.withValues(alpha: 0.7),
                size: 14,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "1ª parcela: … / 10x de R$ 300,00", ou, quando sobram centavos,
/// "9x de R$ 333,33 e a última de R$ 333,37".
String _totalSplit(String first, int totalCents, int n) {
  final parcel = installmentFromTotal(totalCents, n);
  final last = lastInstallmentFromTotal(totalCents, n);
  return last == parcel
      ? tr('1ª parcela: {0}\n{1}x de {2}', [first, n, formatCents(parcel)])
      : tr('1ª parcela: {0}\n{1}x de {2} e a última de {3}', [
          first,
          n - 1,
          formatCents(parcel),
          formatCents(last),
        ]);
}
