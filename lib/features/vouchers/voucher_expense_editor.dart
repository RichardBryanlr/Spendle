import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import '../../data/models/models.dart';
import '../../ui/widgets/money_field.dart';

const defaultCategories = ['Mercado', 'Restaurante', 'Gasolina', 'Farmácia', 'Médico', 'Outros'];

/// Diálogo para criar/editar um gasto relacionado a vales.
Future<VoucherExpense?> showVoucherExpenseEditor(
  BuildContext context, {
  required VoucherExpense initial,
  required List<Voucher> vouchers,
  required List<String> knownCategories,
}) {
  return showDialog<VoucherExpense>(
    context: context,
    builder: (_) => _Editor(
      initial: initial,
      vouchers: vouchers,
      categories: {...defaultCategories, ...knownCategories}.where((c) => c.isNotEmpty).toList(),
    ),
  );
}

class _Editor extends StatefulWidget {
  const _Editor({required this.initial, required this.vouchers, required this.categories});

  final VoucherExpense initial;
  final List<Voucher> vouchers;
  final List<String> categories;

  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  late final _name = TextEditingController(text: widget.initial.name);
  late final _category = TextEditingController(text: widget.initial.category);
  late int _amount = widget.initial.amountCents;
  late DateTime _date = widget.initial.date;
  late String? _voucherId =
      widget.vouchers.any((v) => v.id == widget.initial.voucherId) ? widget.initial.voucherId : null;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _category.dispose();
    super.dispose();
  }

  void _save() {
    final name = _name.text.trim();
    final category = _category.text.trim();
    if (name.isEmpty || category.isEmpty || _amount <= 0) {
      setState(() => _error = 'Preencha nome, tipo e valor.');
      return;
    }
    Navigator.pop(
      context,
      widget.initial.copyWith(
        name: name,
        category: category,
        amountCents: _amount,
        date: _date,
        voucherId: _voucherId,
        clearVoucher: _voucherId == null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Gasto com vale'),
      content: SizedBox(
        width: 380,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(controller: _name, autofocus: true, decoration: const InputDecoration(labelText: 'Nome')),
              const SizedBox(height: 12),
              MoneyField(initialCents: _amount, onChanged: (v) => _amount = v),
              const SizedBox(height: 12),
              TextField(controller: _category, decoration: const InputDecoration(labelText: 'Tipo')),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final c in widget.categories)
                    ActionChip(label: Text(c), onPressed: () => setState(() => _category.text = c)),
                ],
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String?>(
                initialValue: _voucherId,
                decoration: const InputDecoration(labelText: 'Vale'),
                items: [
                  const DropdownMenuItem(value: null, child: Text('Sem vale')),
                  for (final v in widget.vouchers) DropdownMenuItem(value: v.id, child: Text(v.name)),
                ],
                onChanged: (v) => setState(() => _voucherId = v),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                icon: const Icon(Icons.event),
                label: Text(DateFormat('dd/MM/yyyy').format(_date)),
                onPressed: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: _date,
                    firstDate: DateTime(2000),
                    lastDate: DateTime(2100),
                  );
                  if (picked != null) setState(() => _date = picked);
                },
              ),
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
