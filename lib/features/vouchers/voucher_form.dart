import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/i18n.dart';
import '../../core/money.dart';
import '../../data/models/models.dart';
import '../../state/providers.dart';
import '../../ui/widgets/spendle_widgets.dart';
import 'voucher_card.dart';
import 'voucher_uses.dart';

/// "Novo vale": nome, quanto cai por mês, em que dia e para que serve. Abre
/// do botão "Novo vale" em Gerenciar Vales e do cartão "Novo vale" na tela
/// de vales.
///
/// Um vale criado com uma casa na tela inicial fica na casa, como antes.
Future<void> showNewVoucherDialog(BuildContext context, WidgetRef ref) async {
  final picked = await showSpendleDialog<_Picked>(
    context,
    builder: (_) => const VoucherForm(),
  );
  if (picked == null || !context.mounted) return;
  final list = ref.read(spaceVouchersProvider).value ?? const <Voucher>[];
  final last = list.isEmpty
      ? -1
      : list.map((v) => v.position).reduce((a, b) => a > b ? a : b);
  final voucher = Voucher(
    id: newId(),
    name: picked.name,
    amountCents: picked.amountCents,
    reloadDay: picked.reloadDay,
    uses: picked.uses,
    position: last + 1,
    householdId: ref.read(activeHouseholdProvider)?.id,
  );
  await runGuarded(
    context,
    () => ref.read(repositoryProvider).vouchers.upsert(voucher),
  );
}

/// "Editar vale": o mesmo formulário do novo, já preenchido, com o botão das
/// cores do cartão. Abre do botão "Editar" em Gerenciar Vales e tocando no
/// cartão do vale na tela de vales.
Future<void> showEditVoucherDialog(
  BuildContext context,
  WidgetRef ref,
  Voucher voucher,
  int index, {
  int spentCents = 0,
}) async {
  final picked = await showSpendleDialog<_Picked>(
    context,
    builder: (_) =>
        VoucherForm(voucher: voucher, index: index, spentCents: spentCents),
  );
  if (picked == null || !context.mounted) return;
  // As cores podem ter mudado com o formulário aberto: parte do vale como
  // está agora, para não voltar a cor antiga.
  final latest =
      (ref.read(spaceVouchersProvider).value ?? const <Voucher>[])
          .where((v) => v.id == voucher.id)
          .firstOrNull ??
      voucher;
  final changed = latest.copyWith(
    name: picked.name,
    amountCents: picked.amountCents,
    reloadDay: picked.reloadDay,
    uses: picked.uses,
  );
  await runGuarded(
    context,
    () => ref.read(repositoryProvider).vouchers.upsert(changed),
  );
}

typedef _Picked = ({
  String name,
  int amountCents,
  int reloadDay,
  List<String> uses,
});

/// Corpo do [showNewVoucherDialog] e do [showEditVoucherDialog].
class VoucherForm extends ConsumerStatefulWidget {
  const VoucherForm({
    super.key,
    this.voucher,
    this.index = 0,
    this.spentCents = 0,
  });

  /// O vale que está sendo editado; sem ele é um vale novo.
  final Voucher? voucher;
  final int index;
  final int spentCents;

  @override
  ConsumerState<VoucherForm> createState() => _VoucherFormState();
}

class _VoucherFormState extends ConsumerState<VoucherForm> {
  late final _name = TextEditingController(text: widget.voucher?.name ?? '');
  late final _value = TextEditingController(
    text: formatCents(widget.voucher?.amountCents ?? 0),
  );
  late final _day = TextEditingController(
    text: '${widget.voucher?.reloadDay ?? 1}',
  );
  late List<String> _uses = widget.voucher?.uses ?? const [];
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

  /// O vale como está no formulário, para mostrar os usos e as cores.
  Voucher get _draft =>
      (widget.voucher ?? const Voucher(id: 'novo', name: '', amountCents: 0))
          .copyWith(
            name: _name.text.trim().isEmpty ? tr('Vale') : _name.text.trim(),
            uses: _uses,
          );

  void _ok() {
    setState(() => _tried = true);
    final day = _dayValue;
    if (!_nameOk || day == null) return;
    Navigator.of(context).pop((
      name: _name.text.trim(),
      amountCents: parseCents(_value.text),
      reloadDay: day,
      uses: _uses,
    ));
  }

  Future<void> _pickUses() async {
    final uses = await pickVoucherUses(context, ref, _draft);
    if (uses != null && mounted) setState(() => _uses = uses);
  }

  Future<void> _pickColors() async {
    final current = widget.voucher!;
    final latest =
        (ref.read(spaceVouchersProvider).value ?? const <Voucher>[])
            .where((v) => v.id == current.id)
            .firstOrNull ??
        current;
    await showVoucherColorEditor(
      context,
      ref,
      latest.copyWith(name: _draft.name, uses: _uses),
      widget.index,
      spentCents: widget.spentCents,
    );
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.voucher != null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DialogLabel(editing ? tr('Editar vale') : tr('Novo vale'), size: 18),
        const SizedBox(height: 10),
        DialogLabel(tr('Nome:'), size: 14),
        PillTextField(
          controller: _name,
          hint: tr('Ex.: Vale-refeição'),
          autofocus: !editing,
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
        const SizedBox(height: 12),
        // Para que tipos de gasto o vale serve, num botão do tamanho dos
        // campos (antes era um lápis pequeno do lado do texto).
        PillButton(
          key: const ValueKey('vale-usos'),
          label: voucherUsesLabel(_draft),
          icon: SpendleIcons.pencil,
          primary: false,
          onPressed: _pickUses,
        ),
        if (editing) ...[
          const SizedBox(height: 10),
          PillButton(
            key: const ValueKey('vale-cores'),
            label: tr('Cores do cartão'),
            primary: false,
            onPressed: _pickColors,
          ),
        ],
        DialogActions(
          onOk: _ok,
          okLabel: editing ? tr('Salvar') : tr('Criar vale'),
        ),
      ],
    );
  }
}
