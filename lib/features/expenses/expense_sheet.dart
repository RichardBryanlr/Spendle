import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/billing.dart';
import '../../core/expense_kind.dart';
import '../../core/money.dart';
import '../../core/year_month.dart';
import '../../data/models/models.dart';
import '../../state/providers.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/form_help.dart';
import '../../ui/widgets/secondary_screen.dart';
import '../../ui/widgets/spendle_widgets.dart';
import '../financing/financing_screen.dart';
import 'bulk_delete.dart';
import 'installment_dialog.dart';
import 'installment_value.dart';
import '../tutorial/tutorial.dart';
import '../../core/i18n.dart';

/// Painel do celular para adicionar uma despesa mensal ou um gasto avulso
/// (o + da tela inicial): nome, valor, cartão e, nas mensais, parcelas.
/// Substitui a linha "Despesa R$ 0,00" que o + criava.
///
/// Pelo nome, o painel pode sugerir outro lugar (faculdade em despesas
/// mensais, empréstimo em financiamentos) e trocar na hora. Devolve onde o
/// gasto ficou (true = avulso), ou null se nada foi salvo aqui.
Future<bool?> showNewExpenseSheet(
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
      title: '',
      oneOff: oneOff,
      month: month,
      // Casas e empresas não têm financiamentos.
      financingAvailable: house == null && company == null,
      cards: house == null
          ? (data?.cardsFor(company?.id) ?? const [])
          : const [],
      // Já vem com o último cartão usado (ou o filtrado no carrossel).
      cardId: ref.read(newExpenseCardProvider),
      closingDayFor: (id) =>
          data?.closingDayFor(id, companyId: company?.id) ?? 1,
      // No pessoal dá para lançar direto numa casa.
      houses: house == null && company == null
          ? (data?.myHouseholds ?? const [])
          : const [],
    ),
  );
  if (result == null || !context.mounted) return null;
  final houseId = result.householdId ?? house?.id;
  if (result.toFinancing) {
    // Abre a tela de financiamentos já com o formulário e o nome digitado.
    unawaited(pushScreen(context, const FinancingScreen()));
    await editFinancing(context, ref, month: month, name: result.name);
    return null;
  }
  if (houseId == null) {
    ref.read(lastCardsProvider.notifier).remember(company?.id, result.cardId);
  }
  final repo = ref.read(repositoryProvider);
  if (result.oneOff) {
    final cardId = houseId == null ? result.cardId : null;
    // No cartão, a compra de hoje entra na fatura: no dia do fechamento ou
    // depois, vai para o mês seguinte (o painel avisa antes de salvar; um
    // aviso depois cobriria o + por alguns segundos).
    final target = oneOffMonthFromView(month, data?.cardClosingDay(cardId));
    await runGuarded(
      context,
      () => repo.oneOffs.upsert(
        OneOffExpense(
          id: newId(),
          month: target,
          name: result.name,
          amountCents: result.amountCents,
          cardId: cardId,
          householdId: houseId,
          companyId: company?.id,
        ),
      ),
    );
    return true;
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
        cardId: houseId == null ? result.cardId : null,
        householdId: houseId,
        companyId: company?.id,
        totalCents: n > 1 ? result.totalCents : null,
      ),
    ),
  );
  return false;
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
    this.oneOff = false,
    this.householdId,
  }) : delete = false,
       toFinancing = false;

  /// Trocar para um financiamento novo com este nome.
  const _FormResult.financing(this.name)
    : amountCents = 0,
      cardId = null,
      installments = 1,
      firstBill = null,
      purchaseDate = null,
      paid = false,
      expense = null,
      totalCents = null,
      oneOff = false,
      householdId = null,
      delete = false,
      toFinancing = true;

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
      oneOff = false,
      householdId = null,
      toFinancing = false,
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

  /// Onde o gasto novo vai: avulso (true) ou despesa mensal.
  final bool oneOff;

  /// Casa escolhida em "Onde fica" (null = no pessoal ou na casa aberta).
  final String? householdId;
  final bool toFinancing;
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
    this.financingAvailable = false,
    this.houses = const [],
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

  /// Se a dica pelo nome pode mandar para Financiamentos.
  final bool financingAvailable;

  /// Casas da pessoa, para "Onde fica" num gasto novo do pessoal. Vazio
  /// esconde a escolha.
  final List<Household> houses;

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

  /// Casa escolhida em "Onde fica" (null = pessoal).
  String? _houseId;

  /// Avulso ou mensal; num gasto novo a dica pelo nome pode trocar.
  late bool _oneOff = widget.oneOff;

  String get _title => _editing
      ? widget.title
      : _oneOff
      ? tr('Novo gasto avulso')
      : tr('Nova despesa mensal');

  /// Sugestão de outro lugar pelo nome digitado (só num gasto novo).
  KindHint? get _hint => _editing
      ? null
      : kindHintFor(
          _name.text,
          _oneOff ? ExpenseKind.oneOff : ExpenseKind.monthly,
          financingAvailable: widget.financingAvailable,
        );

  void _goTo(ExpenseKind kind) {
    if (kind == ExpenseKind.financing) {
      Navigator.of(context).pop(_FormResult.financing(_name.text.trim()));
      return;
    }
    setState(() {
      _oneOff = kind == ExpenseKind.oneOff;
      _count.text = '1';
      _byTotal = false;
    });
  }

  /// Parcelado: o valor digitado é o total da dívida (true) ou o de cada
  /// parcela (false).
  bool _byTotal = false;

  bool get _parcelado => !_editing && !_oneOff && (_n ?? 1) > 1;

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

  /// Gasto avulso novo no cartão que vai para a fatura seguinte (compra
  /// de hoje no dia do fechamento ou depois). Null quando fica no mês da
  /// tela.
  YearMonth? get _oneOffBill {
    if (!_oneOff || _editing || _houseId != null) return null;
    final closing = widget.cards
        .where((x) => x.id == _cardId)
        .firstOrNull
        ?.closingDay;
    final bill = oneOffMonthFromView(widget.month, closing);
    return bill == widget.month ? null : bill;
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
        oneOff: _oneOff,
        householdId: _houseId,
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
    final hint = _hint;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Header(
          title: _title,
          kind: _oneOff ? tr('Gasto avulso') : tr('Despesa mensal'),
          month: widget.month.longLabel(),
          installment: installment,
          // Num gasto novo, o (i) explica onde lançar cada tipo.
          info: _editing
              ? null
              : InfoButton(
                  title: tr('Onde lançar?'),
                  builder: (_) =>
                      _WhereGuide(financing: widget.financingAvailable),
                ),
        ),
        const SizedBox(height: 16),
        FieldLabel(tr('Nome'), icon: SpendleIcons.pencil),
        PillTextField(
          controller: _name,
          autofocus: !_editing,
          hint: _oneOff ? tr('Ex.: Cinema') : tr('Ex.: Internet'),
          error: _tried && !_nameOk,
          textAlign: TextAlign.start,
          onChanged: (_) => setState(() {}),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: hint == null
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: _KindHintCard(hint: hint, onGo: _goTo),
                ),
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
        if (!_editing && !_oneOff) ...[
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
        if (!_editing && widget.houses.isNotEmpty) ...[
          const SizedBox(height: 14),
          FieldLabel(tr('Onde fica'), icon: SpendleIcons.house),
          PillDropdown<String?>(
            key: const ValueKey('onde-fica'),
            label:
                widget.houses
                    .where((h) => h.id == _houseId)
                    .firstOrNull
                    ?.name ??
                tr('Pessoal'),
            items: [
              (null, tr('Pessoal')),
              for (final h in widget.houses) (h.id, h.name),
            ],
            onSelected: (id) => setState(() => _houseId = id),
            isSelected: (id) => id == _houseId,
            height: 44,
          ),
          if (_houseId != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                tr('Quem divide a casa também vê este gasto.'),
                style: TextStyle(color: c.muted, fontSize: 12),
              ),
            ),
        ],
        if (_houseId == null &&
            widget.cards.isNotEmpty &&
            (_oneOff || widget.expense == null)) ...[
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
          if (_oneOffBill case final bill?)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                tr('Depois do fechamento: entra na fatura de {0}.', [
                  bill.longLabel(),
                ]),
                style: TextStyle(color: c.muted, fontSize: 12),
              ),
            ),
        ],
        if (!_editing && !_oneOff && n != null && n > 1) ...[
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
            label: _oneOff ? tr('Excluir gasto') : tr('Excluir despesa'),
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
    this.info,
  });

  final String title;
  final String kind;
  final String month;
  final String? installment;

  /// Botão (i) ao lado do título.
  final Widget? info;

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
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        tr(title),
                        style: TextStyle(
                          color: c.text,
                          fontSize: 21,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (info != null) ...[const SizedBox(width: 4), info!],
                  ],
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

/// Dica pelo nome: o texto e, quando o lugar é outro, o botão que troca.
class _KindHintCard extends StatelessWidget {
  const _KindHintCard({required this.hint, required this.onGo});

  final KindHint hint;
  final ValueChanged<ExpenseKind> onGo;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final goTo = hint.goTo;
    return Container(
      key: const ValueKey('dica-onde-lancar'),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: BoxDecoration(
        color: c.fieldFill,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: c.fieldBorder, width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            hint.text,
            style: TextStyle(color: c.text, fontSize: 13, height: 1.4),
          ),
          if (goTo != null) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: PillButton(
                label: goTo == ExpenseKind.financing
                    ? tr('Cadastrar como financiamento')
                    : tr('Mudar para despesa mensal'),
                icon: goTo == ExpenseKind.financing
                    ? SpendleIcons.key
                    : SpendleIcons.receipt,
                height: 34,
                fontSize: 13,
                onPressed: () => onGo(goTo),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// O (i) do painel: os lugares, com exemplos, e a pergunta que decide.
class _WhereGuide extends StatelessWidget {
  const _WhereGuide({required this.financing});

  /// Casas e empresas não têm financiamentos.
  final bool financing;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    Widget item(String title, String text) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '$title\n',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            TextSpan(text: text),
          ],
        ),
        style: TextStyle(color: c.text, fontSize: 14, height: 1.4),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        item(
          tr('Despesa mensal'),
          tr(
            'Se repete todo mês, mesmo que um dia acabe. Ex.: aluguel, '
            'internet, faculdade, compra parcelada no cartão.',
          ),
        ),
        item(
          tr('Gasto avulso'),
          tr('Acontece uma vez. Ex.: mercado, lanche, presente.'),
        ),
        if (financing) ...[
          item(
            tr('Financiamento'),
            tr(
              'Dinheiro emprestado com juros, que o Spendle divide em '
              'parcelas. Ex.: carro, apartamento, FIES.',
            ),
          ),
          Text(
            tr(
              'Na dúvida: paga juros sobre um valor emprestado? Financiamento. '
              'Senão, se repete todo mês? Despesa mensal.',
            ),
            style: TextStyle(
              color: c.text.withValues(alpha: 0.75),
              fontSize: 13,
              height: 1.4,
            ),
          ),
        ],
      ],
    );
  }
}
