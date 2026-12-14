import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/billing.dart';
import '../../core/money.dart';
import '../../data/models/models.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/spendle_widgets.dart';

/// "Janela de parcelas" (engrenagem da linha da despesa).
///
/// 1 parcela (ou vazio) = despesa recorrente, sem parcelamento.
/// Regras herdadas do protótipo: não dá para parcelar sem valor, e a
/// primeira fatura respeita o dia de fechamento.
Future<Expense?> showInstallmentDialog(
  BuildContext context, {
  required Expense expense,
  required int closingDay,
}) {
  return showSpendleDialog<Expense>(
    context,
    width: 440,
    builder: (_) => _InstallmentDialog(expense: expense, closingDay: closingDay),
  );
}

class _InstallmentDialog extends StatefulWidget {
  const _InstallmentDialog({required this.expense, required this.closingDay});

  final Expense expense;
  final int closingDay;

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

  int? get _n => int.tryParse(_count.text.trim());
  DateTime? get _purchase => parseBrDate(_date.text);
  bool get _wantsInstallments => (_n ?? 1) > 1;
  bool get _countValid => _n != null && _n! >= 1 && _n! <= 420;
  bool get _dateValid => !_wantsInstallments || _purchase != null;
  bool get _amountValid => !_wantsInstallments || widget.expense.amountCents > 0;
  bool get _valid => _countValid && _dateValid && _amountValid;

  @override
  void dispose() {
    _count.dispose();
    _date.dispose();
    super.dispose();
  }

  String _info() {
    if (!_countValid) return 'Informe um número de parcelas válido';
    if (!_wantsInstallments) return 'Sem parcelamento';
    if (!_amountValid) return 'Informe um valor na despesa antes de parcelar';
    final date = _purchase;
    if (date == null) return 'Informe a data da compra (dd/mm/aaaa)';
    final first = billMonthFor(date, widget.closingDay);
    final last = lastBill(first, _n!);
    return '1ª parcela: ${first.longLabel()}\n'
        'Última: ${last.longLabel()}\n'
        'Total: ${formatCents(widget.expense.amountCents * _n!)}';
  }

  void _ok() {
    if (!_valid) {
      setState(() {});
      return;
    }
    final e = widget.expense;
    if (_wantsInstallments) {
      final date = _purchase!;
      Navigator.of(context).pop(
        e.copyWith(
          installments: _n,
          purchaseDate: date,
          startMonth: billMonthFor(date, widget.closingDay),
          clearEndMonth: true,
        ),
      );
    } else {
      Navigator.of(context).pop(e.copyWith(clearInstallments: true, clearPurchaseDate: true));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const DialogLabel('Número de parcelas:'),
        PillTextField(
          controller: _count,
          autofocus: true,
          error: !_countValid,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 20),
        const DialogLabel('Data da compra:'),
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
          'Fechamento da fatura: dia ${widget.closingDay}',
          textAlign: TextAlign.center,
          style: TextStyle(color: c.muted, fontSize: 11),
        ),
        DialogActions(onOk: _ok, okEnabled: _valid),
      ],
    );
  }
}
