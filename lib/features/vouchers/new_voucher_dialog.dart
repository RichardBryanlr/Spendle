import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/i18n.dart';
import '../../core/money.dart';
import '../../data/models/models.dart';
import '../../state/providers.dart';
import '../../ui/widgets/spendle_widgets.dart';

/// "Novo vale": nome, quanto cai por mês e em que dia. Abre do botão
/// "Novo vale" em Gerenciar Vales e do cartão "Novo vale" na tela de vales.
///
/// Um vale aberto com uma casa na tela inicial fica na casa, como antes.
Future<void> showNewVoucherDialog(BuildContext context, WidgetRef ref) async {
  final picked = await showSpendleDialog<(String, int, int)>(
    context,
    builder: (_) => const NewVoucherForm(),
  );
  if (picked == null || !context.mounted) return;
  final (name, amount, day) = picked;
  final list = ref.read(spaceVouchersProvider).value ?? const <Voucher>[];
  final last = list.isEmpty
      ? -1
      : list.map((v) => v.position).reduce((a, b) => a > b ? a : b);
  final voucher = Voucher(
    id: newId(),
    name: name,
    amountCents: amount,
    reloadDay: day,
    position: last + 1,
    householdId: ref.read(activeHouseholdProvider)?.id,
  );
  await runGuarded(
    context,
    () => ref.read(repositoryProvider).vouchers.upsert(voucher),
  );
}

/// Corpo do [showNewVoucherDialog]. Devolve (nome, valor, dia).
class NewVoucherForm extends StatefulWidget {
  const NewVoucherForm({super.key});

  @override
  State<NewVoucherForm> createState() => _NewVoucherFormState();
}

class _NewVoucherFormState extends State<NewVoucherForm> {
  final _name = TextEditingController();
  final _value = TextEditingController(text: formatCents(0));
  final _day = TextEditingController(text: '1');
  bool _tried = false;

  @override
  void dispose() {
    _name.dispose();
    _value.dispose();
    _day.dispose();
    super.dispose();
  }

  int? get _dayValue {
    final d = int.tryParse(_day.text.trim());
    return d != null && d >= 1 && d <= 31 ? d : null;
  }

  bool get _nameOk => _name.text.trim().isNotEmpty;

  void _ok() {
    setState(() => _tried = true);
    final day = _dayValue;
    if (!_nameOk || day == null) return;
    Navigator.of(context)
        .pop((_name.text.trim(), parseCents(_value.text), day));
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      DialogLabel(tr('Novo vale'), size: 18),
      const SizedBox(height: 10),
      DialogLabel(tr('Nome:'), size: 14),
      PillTextField(
        controller: _name,
        hint: tr('Ex.: Vale-refeição'),
        autofocus: true,
        height: 44,
        error: _tried && !_nameOk,
        onChanged: (_) => setState(() {}),
      ),
      const SizedBox(height: 12),
      Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DialogLabel(tr('Valor por mês:'), size: 14),
                PillTextField(
                  controller: _value,
                  height: 44,
                  keyboardType: TextInputType.number,
                  inputFormatters: [MoneyInputFormatter()],
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DialogLabel(tr('Cai no dia:'), size: 14),
                PillTextField(
                  controller: _day,
                  height: 44,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(2),
                  ],
                  error: _tried && _dayValue == null,
                  onChanged: (_) => setState(() {}),
                ),
              ],
            ),
          ),
        ],
      ),
      DialogActions(onOk: _ok, okLabel: tr('Criar vale')),
    ],
  );
}
