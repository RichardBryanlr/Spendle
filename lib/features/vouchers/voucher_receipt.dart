import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/i18n.dart';
import '../../core/money.dart';
import '../../core/year_month.dart';
import '../../data/models/models.dart';
import '../../state/providers.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/secondary_screen.dart';
import '../../ui/widgets/spendle_widgets.dart';
import '../receipts/nfce.dart';
import '../receipts/receipt_import.dart';
import '../receipts/receipt_match.dart';
import '../receipts/receipt_vs_list.dart';
import 'voucher_uses.dart';

class _VoucherReceiptChoice {
  const _VoucherReceiptChoice({
    required this.name,
    required this.category,
    required this.voucherId,
    required this.updatePrices,
    required this.checkList,
  });

  final String name;
  final String category;
  final String? voucherId;
  final bool updatePrices;
  final bool checkList;
}

/// Câmera → nota fiscal → lança o total como gasto com vale, com o tipo e o
/// vale escolhidos. Como na nota lançada nos gastos, também guarda os preços
/// e marca os itens da lista de compras.
Future<void> importReceiptAsVoucherExpense(
  BuildContext context,
  WidgetRef ref, {
  required List<Voucher> vouchers,
  required List<String> categories,
}) async {
  final receipt = await scanReceipt(context);
  if (receipt == null || !context.mounted) return;
  if (await onlyUpdateListIfPaid(context, ref, receipt)) return;
  if (!context.mounted) return;

  final choice = await showSpendleDialog<_VoucherReceiptChoice>(
    context,
    width: 460,
    builder: (_) => VoucherReceiptDialog(
      receipt: receipt,
      vouchers: vouchers,
      categories: categories,
    ),
  );
  if (choice == null || !context.mounted) return;

  final messenger = ScaffoldMessenger.maybeOf(context);
  final date = receipt.date ?? DateTime.now();
  final expenseId = newId();
  ReceiptVsList? vs;
  await runGuarded(context, () async {
    await ref
        .read(repositoryProvider)
        .voucherExpenses
        .upsert(
          VoucherExpense(
            id: expenseId,
            month: YearMonth.fromDate(date),
            date: date,
            category: choice.category,
            name: choice.name,
            amountCents: receipt.totalCents,
            voucherId: choice.voucherId,
            householdId: ref.read(voucherHouseholdIdProvider),
          ),
        );
    vs = await applyReceiptToShopping(
      ref,
      receipt,
      updatePrices: choice.updatePrices,
      checkList: choice.checkList,
      launchedExpenseId: expenseId,
    );
  });
  if (vs != null && context.mounted) {
    await showReceiptVsList(context, vs!);
    return;
  }
  messenger?.showSnackBar(
    SnackBar(
      content: Text(
        tr('{0}: {1} lançado.', [choice.name, formatCents(receipt.totalCents)]),
      ),
    ),
  );
}

/// Painel da nota lida nos gastos com vale: nome, tipo e vale.
class VoucherReceiptDialog extends StatefulWidget {
  const VoucherReceiptDialog({
    super.key,
    required this.receipt,
    required this.vouchers,
    required this.categories,
  });

  final Receipt receipt;
  final List<Voucher> vouchers;
  final List<String> categories;

  @override
  State<VoucherReceiptDialog> createState() => _VoucherReceiptDialogState();
}

class _VoucherReceiptDialogState extends State<VoucherReceiptDialog> {
  late final _name = TextEditingController(
    text: shortStoreName(widget.receipt.store),
  );

  /// Nota fiscal quase sempre é de mercado.
  String _category = 'Mercado';
  late String? _voucherId = autoVoucherFor(widget.vouchers, _category);
  bool _voucherPicked = false;
  bool _updatePrices = true;
  bool _checkList = true;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final small = TextStyle(color: c.text.withValues(alpha: 0.7), fontSize: 12);
    final voucherName =
        widget.vouchers.where((v) => v.id == _voucherId).firstOrNull?.name ??
        tr('Sem vale');
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ReceiptSummary(receipt: widget.receipt),
        const SizedBox(height: 14),
        DialogLabel(tr('Nome do lançamento:'), size: 14),
        PillTextField(controller: _name, height: 40),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DialogLabel(tr('Tipo:'), size: 14),
                  PillDropdown<String>(
                    key: const ValueKey('nota-tipo'),
                    label: tr(_category),
                    height: 40,
                    expand: true,
                    items: [for (final t in widget.categories) (t, tr(t))],
                    isSelected: (t) => t == _category,
                    onSelected: (t) => setState(() {
                      _category = t;
                      if (!_voucherPicked) {
                        _voucherId = autoVoucherFor(widget.vouchers, t);
                      }
                    }),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DialogLabel(tr('Vale:'), size: 14),
                  PillDropdown<String?>(
                    key: const ValueKey('nota-vale'),
                    label: voucherName,
                    height: 40,
                    expand: true,
                    items: [
                      (null, tr('Sem vale')),
                      for (final v in vouchersForCategory(
                        widget.vouchers,
                        _category,
                        keep: _voucherId,
                      ))
                        (v.id, v.name),
                    ],
                    isSelected: (v) => v == _voucherId,
                    onSelected: (v) => setState(() {
                      _voucherId = v;
                      _voucherPicked = true;
                    }),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        ReceiptCheckLine(
          label: tr('Guardar os preços para a lista de compras'),
          value: _updatePrices,
          onChanged: (v) => setState(() => _updatePrices = v),
        ),
        ReceiptCheckLine(
          label: tr('Marcar os itens comprados na lista'),
          value: _checkList,
          onChanged: (v) => setState(() => _checkList = v),
        ),
        Text(
          tr('Entra nos gastos com vale com a data da nota.'),
          textAlign: TextAlign.center,
          style: small,
        ),
        DialogActions(
          okLabel: tr('Lançar'),
          onOk: () => Navigator.of(context).pop(
            _VoucherReceiptChoice(
              name: _name.text.trim().isEmpty
                  ? tr('Compra')
                  : _name.text.trim(),
              category: _category,
              voucherId: _voucherId,
              updatePrices: _updatePrices,
              checkList: _checkList,
            ),
          ),
        ),
      ],
    );
  }
}
