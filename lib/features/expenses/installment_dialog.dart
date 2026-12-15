import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/billing.dart';
import '../../core/money.dart';
import '../../data/models/models.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/secondary_screen.dart';
import '../../ui/widgets/spendle_widgets.dart';
import '../../core/i18n.dart';
import 'installment_value.dart';

/// "Janela de parcelas" (engrenagem da linha da despesa).
///
/// 1 parcela (ou vazio) = despesa recorrente, sem parcelamento.
/// Regras herdadas do protótipo: não dá para parcelar sem valor, e a
/// primeira fatura respeita o dia de fechamento.
Future<Expense?> showInstallmentDialog(
  BuildContext context, {
  required Expense expense,
  required int Function(String? cardId) closingDayFor,
  List<SpendleCard> cards = const [],
}) {
  return showSpendleDialog<Expense>(
    context,
    width: 440,
    builder: (_) => _InstallmentDialog(
      expense: expense,
      closingDayFor: closingDayFor,
      cards: cards,
    ),
  );
}

class _InstallmentDialog extends StatefulWidget {
  const _InstallmentDialog({
    required this.expense,
    required this.closingDayFor,
    required this.cards,
  });

  final Expense expense;
  final int Function(String? cardId) closingDayFor;
  final List<SpendleCard> cards;

  @override
  State<_InstallmentDialog> createState() => _InstallmentDialogState();
}

class _InstallmentDialogState extends State<_InstallmentDialog> {
  late final _count = TextEditingController(
    text: widget.expense.isInstallment ? '${widget.expense.installments}' : '1',
  );
  late final _date = TextEditingController(
    text: formatBrDate(widget.expense.purchaseDate ?? DateTime.now()),
  );
  late String? _cardId = widget.expense.cardId;

  /// Valor que a pessoa digita aqui: o da parcela ou o total da dívida.
  late final _value = TextEditingController(
    text: (widget.expense.totalCents ?? widget.expense.amountCents) > 0
        ? formatCents(widget.expense.totalCents ?? widget.expense.amountCents)
        : '',
  );

  /// Parcelada lançada pelo total volta a abrir pelo total.
  late bool _byTotal = widget.expense.totalCents != null;

  /// Valor de cada parcela, vindo do total quando for o caso.
  int get _parcelCents {
    final cents = parseCents(_value.text);
    return _byTotal && _n != null ? installmentFromTotal(cents, _n!) : cents;
  }

  int get _closingDay => widget.closingDayFor(_cardId);

  int? get _n => int.tryParse(_count.text.trim());
  DateTime? get _purchase => parseBrDate(_date.text);
  bool get _wantsInstallments => (_n ?? 1) > 1;
  bool get _countValid => _n != null && _n! >= 1 && _n! <= 420;
  bool get _dateValid => !_wantsInstallments || _purchase != null;
  bool get _amountValid => !_wantsInstallments || _parcelCents > 0;
  bool get _valid => _countValid && _dateValid && _amountValid;

  @override
  void dispose() {
    _count.dispose();
    _date.dispose();
    _value.dispose();
    super.dispose();
  }

  String _info() {
    if (!_countValid) return tr('Informe um número de parcelas válido');
    if (!_wantsInstallments) return tr('Sem parcelamento');
    if (!_amountValid) {
      return _byTotal
          ? tr('Informe o valor total da dívida')
          : tr('Informe o valor de cada parcela');
    }
    final date = _purchase;
    if (date == null) return tr('Informe a data da compra (dd/mm/aaaa)');
    final first = billMonthFor(date, _closingDay);
    final last = lastBill(first, _n!);
    if (_byTotal) {
      final total = parseCents(_value.text);
      final lastCents = lastInstallmentFromTotal(total, _n!);
      if (lastCents != _parcelCents) {
        return tr(
          '1ª parcela: {0}\nÚltima: {1}\n{2}x de {3} e a última de {4}',
          [
            first.longLabel(),
            last.longLabel(),
            _n! - 1,
            formatCents(_parcelCents),
            formatCents(lastCents),
          ],
        );
      }
      return tr('1ª parcela: {0}\nÚltima: {1}\n{2}x de {3}', [
        first.longLabel(),
        last.longLabel(),
        _n!,
        formatCents(_parcelCents),
      ]);
    }
    return tr('1ª parcela: {0}\nÚltima: {1}\nTotal: {2}', [
      first.longLabel(),
      last.longLabel(),
      formatCents(_parcelCents * _n!),
    ]);
  }

  void _ok() {
    if (!_valid) {
      setState(() {});
      return;
    }
    final e = _cardId == null
        ? widget.expense.copyWith(clearCard: true)
        : widget.expense.copyWith(cardId: _cardId);
    if (_wantsInstallments) {
      final date = _purchase!;
      Navigator.of(context).pop(
        e.copyWith(
          amountCents: _parcelCents,
          // Pelo total: a última parcela fica com os centavos que sobram.
          totalCents: _byTotal ? parseCents(_value.text) : null,
          clearTotal: !_byTotal,
          installments: _n,
          purchaseDate: date,
          startMonth: billMonthFor(date, _closingDay),
          clearEndMonth: true,
        ),
      );
    } else {
      Navigator.of(context)
          .pop(e.copyWith(clearInstallments: true, clearPurchaseDate: true));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.cards.isNotEmpty) ...[
          DialogLabel(tr('Cartão:')),
          PillDropdown<String?>(
            label:
                widget.cards.where((x) => x.id == _cardId).firstOrNull?.name ??
                tr('Sem cartão definido'),
            items: [
              (null, tr('Sem cartão definido')),
              for (final x in widget.cards) (x.id, x.name),
            ],
            onSelected: (id) => setState(() => _cardId = id),
            isSelected: (id) => id == _cardId,
            height: 40,
          ),
          const SizedBox(height: 20),
        ],
        DialogLabel(tr('Número de parcelas:')),
        PillTextField(
          controller: _count,
          autofocus: true,
          error: !_countValid,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          onChanged: (_) => setState(() {}),
        ),
        if (_wantsInstallments) ...[
          const SizedBox(height: 20),
          // Dá para digitar o valor de cada parcela ou o total da dívida; o
          // outro aparece calculado no resumo.
          PillTabs(
            key: const ValueKey('valor-parcela-ou-total'),
            labels: [tr('Valor da parcela'), tr('Valor total')],
            index: _byTotal ? 1 : 0,
            onChanged: (i) => setState(() => _byTotal = i == 1),
          ),
          const SizedBox(height: 10),
          PillTextField(
            key: const ValueKey('valor-do-parcelamento'),
            controller: _value,
            error: !_amountValid,
            keyboardType: TextInputType.number,
            inputFormatters: [MoneyInputFormatter()],
            onChanged: (_) => setState(() {}),
          ),
        ],
        const SizedBox(height: 20),
        DialogLabel(tr('Data da compra:')),
        PillTextField(
          controller: _date,
          error: !_dateValid,
          keyboardType: TextInputType.datetime,
          inputFormatters: [DateInputFormatter()],
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => _ok(),
        ),
        const SizedBox(height: 16),
        Text(
          _info(),
          textAlign: TextAlign.center,
          style: TextStyle(
            color: _valid ? c.text : SpendleColors.danger,
            fontSize: 13,
            height: 1.5,
          ),
        ),
        Text(
          tr('Fechamento da fatura: dia {0}', [_closingDay]),
          textAlign: TextAlign.center,
          style: TextStyle(color: c.muted, fontSize: 11),
        ),
        DialogActions(onOk: _ok, okEnabled: _valid),
      ],
    );
  }
}
