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
  final data = ref.read(spendleDataProvider).value;
  final result = await showSpendleDialog<_FormResult>(
    context,
    builder: (_) => _ExpenseForm(
      title: oneOff ? 'Novo gasto avulso' : 'Nova despesa mensal',
      oneOff: oneOff,
      month: month,
      cards: house == null ? (data?.cards ?? const []) : const [],
      cardId: house == null ? ref.read(selectedCardProvider) : null,
      closingDayFor: (id) => data?.closingDayFor(id) ?? 1,
    ),
  );
  if (result == null || !context.mounted) return;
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
      title: 'Despesa',
      oneOff: false,
      month: month,
      name: expense.name,
      amountCents: expense.amountCents,
      paid: expense.isPaidIn(month),
      expense: expense,
      cards: expense.householdId == null ? (data?.cards ?? const []) : const [],
      cardId: expense.cardId,
      closingDayFor: (id) => data?.closingDayFor(id) ?? 1,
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
      title: 'Gasto avulso',
      oneOff: true,
      month: item.month,
      name: item.name,
      amountCents: item.amountCents,
      paid: item.paid,
      editing: true,
      cards: item.householdId == null ? (data?.cards ?? const []) : const [],
      cardId: item.cardId,
      closingDayFor: (id) => data?.closingDayFor(id) ?? 1,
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
      delete = true;

  final String name;
  final int amountCents;
  final String? cardId;
  final int installments;
  final YearMonth? firstBill;
  final DateTime? purchaseDate;
  final bool paid;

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
        amountCents: parseCents(_value.text),
        cardId: _cardId,
        installments: _n ?? 1,
        firstBill: _firstBill,
        purchaseDate: _purchase,
        paid: _paid,
        expense: _expense,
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
        'Sem cartão definido';
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DialogLabel(widget.title, size: 18),
        const SizedBox(height: 10),
        const DialogLabel('Nome:', size: 14),
        PillTextField(
          controller: _name,
          autofocus: !_editing,
          hint: widget.oneOff ? 'Ex.: Cinema' : 'Ex.: Internet',
          error: _tried && !_nameOk,
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 14),
        const DialogLabel('Valor:', size: 14),
        PillTextField(
          controller: _value,
          error: _tried && !_valueOk,
          keyboardType: TextInputType.number,
          inputFormatters: [MoneyInputFormatter()],
          onChanged: (_) => setState(() {}),
        ),
        if (!_editing && !widget.oneOff) ...[
          const SizedBox(height: 14),
          const DialogLabel('Parcelas (1 = todo mês):', size: 14),
          PillTextField(
            controller: _count,
            error: n == null,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onChanged: (_) => setState(() {}),
          ),
        ],
        if (widget.cards.isNotEmpty &&
            (widget.oneOff || widget.expense == null)) ...[
          const SizedBox(height: 14),
          const DialogLabel('Cartão:', size: 14),
          PillDropdown<String?>(
            label: cardName,
            items: [
              (null, 'Sem cartão definido'),
              for (final x in widget.cards) (x.id, x.name),
            ],
            onSelected: (id) => setState(() => _cardId = id),
            height: 44,
          ),
        ],
        if (!_editing && !widget.oneOff && n != null && n > 1) ...[
          const SizedBox(height: 10),
          Text(
            parseCents(_value.text) <= 0
                ? 'Informe o valor de cada parcela'
                : '1ª parcela: ${_firstBill.longLabel()}\n'
                      'Total: ${formatCents(parseCents(_value.text) * n)}',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: parseCents(_value.text) <= 0
                  ? SpendleColors.danger
                  : c.text,
              fontSize: 13,
              height: 1.5,
            ),
          ),
        ],
        if (_editing) ...[
          const SizedBox(height: 16),
          _PaidToggle(
            value: _paid,
            onChanged: (v) => setState(() => _paid = v),
          ),
        ],
        if (widget.expense != null) ...[
          const SizedBox(height: 12),
          PillButton(
            label: installment == null
                ? 'Cartão e parcelas · $cardName'
                : 'Parcela $installment · $cardName',
            icon: SpendleIcons.card,
            primary: false,
            height: 44,
            onPressed: _installments,
          ),
        ],
        DialogActions(
          onOk: _ok,
          okLabel: _editing ? 'Salvar' : 'Adicionar',
          okEnabled: _valid,
        ),
        if (_editing) ...[
          const SizedBox(height: 12),
          PillButton(
            label: 'Excluir',
            icon: SpendleIcons.trash,
            height: 44,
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

class _PaidToggle extends StatelessWidget {
  const _PaidToggle({required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => onChanged(!value),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          RoundCheck(value: value, tooltip: 'Pago', onChanged: onChanged),
          Text('Pago neste mês', style: TextStyle(color: c.text, fontSize: 15)),
        ],
      ),
    );
  }
}
