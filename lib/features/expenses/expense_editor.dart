import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import '../../core/billing.dart';
import '../../core/money.dart';
import '../../core/year_month.dart';
import '../../data/models/models.dart';
import '../../ui/widgets/money_field.dart';

/// Diálogo para criar/editar uma despesa mensal (recorrente ou parcelada).
///
/// Substitui o antigo "Janela de parcelas". Regras herdadas do protótipo:
/// * não dá para parcelar sem informar um valor (backup 21/23);
/// * parcelas precisam ser maiores que 1;
/// * a primeira fatura respeita o dia de fechamento.
Future<Expense?> showExpenseEditor(
  BuildContext context, {
  required Expense initial,
  required int closingDay,
  bool isNew = false,
}) {
  return showDialog<Expense>(
    context: context,
    builder: (_) => _ExpenseEditor(initial: initial, closingDay: closingDay, isNew: isNew),
  );
}

class _ExpenseEditor extends StatefulWidget {
  const _ExpenseEditor({required this.initial, required this.closingDay, required this.isNew});

  final Expense initial;
  final int closingDay;
  final bool isNew;

  @override
  State<_ExpenseEditor> createState() => _ExpenseEditorState();
}

class _ExpenseEditorState extends State<_ExpenseEditor> {
  late final _name = TextEditingController(text: widget.initial.name);
  late final _installments = TextEditingController(
    text: (widget.initial.installments ?? 2).toString(),
  );
  late int _amount = widget.initial.amountCents;
  late bool _isInstallment = widget.initial.isInstallment;
  late DateTime _purchaseDate = widget.initial.purchaseDate ?? DateTime.now();
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _installments.dispose();
    super.dispose();
  }

  int? get _installmentCount => int.tryParse(_installments.text.trim());

  YearMonth get _firstBill => billMonthFor(_purchaseDate, widget.closingDay);

  void _save() {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Informe um nome.');
      return;
    }
    if (_isInstallment) {
      final count = _installmentCount;
      if (_amount <= 0) {
        setState(() => _error = 'Informe o valor da parcela antes de parcelar.');
        return;
      }
      if (count == null || count < 2) {
        setState(() => _error = 'O número de parcelas deve ser maior que 1.');
        return;
      }
      Navigator.pop(
        context,
        widget.initial.copyWith(
          name: name,
          amountCents: _amount,
          installments: count,
          purchaseDate: _purchaseDate,
          startMonth: _firstBill,
          clearEndMonth: true,
        ),
      );
    } else {
      Navigator.pop(
        context,
        widget.initial.copyWith(
          name: name,
          amountCents: _amount,
          clearInstallments: true,
          clearPurchaseDate: true,
        ),
      );
    }
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _purchaseDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null) setState(() => _purchaseDate = picked);
  }

  @override
  Widget build(BuildContext context) {
    final count = _installmentCount;
    return AlertDialog(
      title: Text(widget.isNew ? 'Nova despesa' : 'Editar despesa'),
      content: SizedBox(
        width: 380,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _name,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Nome'),
              ),
              const SizedBox(height: 12),
              MoneyField(
                initialCents: _amount,
                label: _isInstallment ? 'Valor da parcela' : 'Valor mensal',
                onChanged: (v) => setState(() => _amount = v),
              ),
              const SizedBox(height: 12),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Compra parcelada'),
                value: _isInstallment,
                onChanged: (v) => setState(() => _isInstallment = v),
              ),
              if (_isInstallment) ...[
                TextField(
                  controller: _installments,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Número de parcelas'),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _pickDate,
                  icon: const Icon(Icons.event),
                  label: Text('Data da compra: ${DateFormat('dd/MM/yyyy').format(_purchaseDate)}'),
                ),
                const SizedBox(height: 8),
                Text(
                  'Fechamento no dia ${widget.closingDay}: 1ª parcela na fatura de '
                  '${_firstBill.longLabel()}'
                  '${count != null && count > 1 ? ', última em ${lastBill(_firstBill, count).longLabel()}' : ''}.'
                  '${count != null && count > 1 && _amount > 0 ? '\nTotal: ${formatCents(_amount * count)}' : ''}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: const TextStyle(color: Color(0xFFFF0048))),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(onPressed: _save, child: const Text('Salvar')),
      ],
    );
  }
}
