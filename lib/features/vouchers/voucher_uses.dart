import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/i18n.dart';
import '../../data/models/models.dart';
import '../../state/providers.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/spendle_widgets.dart';

/// Tipos de gasto que o app sugere (o campo "Tipo" aceita outros).
const defaultCategories = [
  'Mercado',
  'Restaurante',
  'Gasolina',
  'Farmácia',
  'Médico',
  'Outros',
];

/// O que aparece embaixo do nome do vale: "Serve para tudo" ou os tipos
/// dele ("Serve para Mercado e Gasolina").
String voucherUsesLabel(Voucher v) {
  if (v.uses.isEmpty) return tr('Serve para tudo');
  final names = [for (final u in v.uses) tr(u)];
  final list = names.length <= 2
      ? names.join(tr(' e '))
      : tr('{0} e mais {1}', [names.take(2).join(', '), names.length - 2]);
  return tr('Serve para {0}', [list]);
}

/// Vales que podem pagar um gasto do tipo [category], na ordem da lista. O
/// vale [keep] (o que já está escolhido) fica mesmo se não servir, para a
/// pessoa ver o que escolheu.
List<Voucher> vouchersForCategory(
  List<Voucher> vouchers,
  String category, {
  String? keep,
}) => [
  for (final v in vouchers)
    if (v.servesFor(category) || v.id == keep) v,
];

/// Vale que o formulário escolhe sozinho para um gasto do tipo [category]:
/// o único vale marcado para esse tipo. Vales que servem para tudo não
/// entram, para quem não marcou nada continuar escolhendo como antes.
String? autoVoucherFor(List<Voucher> vouchers, String category) {
  if (category.trim().isEmpty) return null;
  final marked = [
    for (final v in vouchers)
      if (v.uses.isNotEmpty && v.servesFor(category)) v,
  ];
  return marked.length == 1 ? marked.single.id : null;
}

/// Tipos para marcar num vale: os sugeridos, os que já foram usados nos
/// gastos com vale e os que o vale já tem.
List<String> knownCategories(
  Iterable<VoucherExpense> expenses, [
  Iterable<String> extra = const [],
]) {
  final seen = <String>{};
  final out = <String>[];
  for (final c in [
    ...defaultCategories,
    ...expenses.map((e) => e.category),
    ...extra,
  ]) {
    final t = c.trim();
    if (t.isEmpty || !seen.add(t.toLowerCase())) continue;
    out.add(t);
  }
  return out;
}

/// Painel para marcar para que tipos de gasto o vale serve. Devolve a lista
/// nova (vazia = serve para tudo) ou null se a pessoa cancelar.
Future<List<String>?> pickVoucherUses(
  BuildContext context,
  WidgetRef ref,
  Voucher voucher,
) {
  final expenses =
      ref.read(voucherExpensesProvider).value ?? const <VoucherExpense>[];
  return showSpendleDialog<List<String>>(
    context,
    builder: (_) => VoucherUsesPicker(
      voucher: voucher,
      categories: knownCategories(expenses, voucher.uses),
    ),
  );
}

class VoucherUsesPicker extends StatefulWidget {
  const VoucherUsesPicker({
    super.key,
    required this.voucher,
    required this.categories,
  });

  final Voucher voucher;
  final List<String> categories;

  @override
  State<VoucherUsesPicker> createState() => _VoucherUsesPickerState();
}

class _VoucherUsesPickerState extends State<VoucherUsesPicker> {
  late final List<String> _all = [...widget.categories];
  late final Set<String> _on = {
    for (final u in widget.voucher.uses) u.toLowerCase(),
  };
  final _other = TextEditingController();

  @override
  void dispose() {
    _other.dispose();
    super.dispose();
  }

  void _addOther() {
    final t = _other.text.trim();
    if (t.isEmpty) return;
    setState(() {
      if (!_all.any((c) => c.toLowerCase() == t.toLowerCase())) _all.add(t);
      _on.add(t.toLowerCase());
      _other.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DialogLabel(tr('Para que o {0} serve?', [widget.voucher.name])),
        const SizedBox(height: 4),
        Text(
          tr(
            'Marque todos os tipos de gasto em que dá para usar este vale. Sem nada marcado, ele serve para tudo.',
          ),
          textAlign: TextAlign.center,
          style: TextStyle(color: c.muted, fontSize: 12),
        ),
        const SizedBox(height: 10),
        for (final cat in _all)
          InkWell(
            key: ValueKey('uso-$cat'),
            onTap: () => setState(() {
              final k = cat.toLowerCase();
              _on.contains(k) ? _on.remove(k) : _on.add(k);
            }),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  RoundCheck(
                    value: _on.contains(cat.toLowerCase()),
                    onChanged: (v) => setState(
                      () => v
                          ? _on.add(cat.toLowerCase())
                          : _on.remove(cat.toLowerCase()),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      tr(cat),
                      style: TextStyle(color: c.text, fontSize: 14),
                    ),
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: PillTextField(
                controller: _other,
                hint: tr('Outro tipo'),
                height: 40,
                textAlign: TextAlign.start,
                onSubmitted: (_) => _addOther(),
              ),
            ),
            const SizedBox(width: 8),
            CircleIconButton(
              icon: SpendleIcons.plus,
              size: 32,
              tooltip: tr('Adicionar tipo'),
              onPressed: _addOther,
            ),
          ],
        ),
        DialogActions(
          okLabel: tr('Salvar'),
          onOk: () {
            // Um tipo digitado e ainda não adicionado também conta.
            _addOther();
            Navigator.of(context).pop([
              for (final cat in _all)
                if (_on.contains(cat.toLowerCase())) cat,
            ]);
          },
        ),
      ],
    );
  }
}
