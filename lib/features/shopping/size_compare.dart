/// "Comparar com outro tamanho": duas embalagens do mesmo produto (ex.:
/// Nescau 990g por R$ 21,49 ou 2,01kg por R$ 32,90), lado a lado pelo preço
/// por kg, litro ou unidade, e a troca do item da lista pela que sai mais em
/// conta. As contas ficam em unit_price.dart.
library;

import 'package:material_ui/material_ui.dart';

import '../../core/i18n.dart';
import '../../core/money.dart';
import '../../ui/platform/device_kind.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/spendle_widgets.dart';
import 'price_widgets.dart';
import 'unit_price.dart';

/// O item trocado por outro tamanho: nome com o tamanho novo e o preço.
class SizeSwap {
  const SizeSwap({required this.name, required this.cents, this.barcode});

  final String name;
  final int cents;

  /// Código de barras do outro tamanho, se veio da etiqueta. O do tamanho
  /// antigo não serve mais.
  final String? barcode;
}

/// Preço por unidade de medida já escrito ("R$ 21,71 o kg").
String formatUnitPrice(int cents, PackKind kind) => switch (kind) {
  PackKind.mass => tr('{0} o kg', [formatCents(cents)]),
  PackKind.volume => tr('{0} o litro', [formatCents(cents)]),
  PackKind.count => tr('{0} a unidade', [formatCents(cents)]),
};

/// "R$ 21,71 o kg" para o item [name] a [cents], quando o nome traz o
/// tamanho. null sem tamanho ou sem preço.
String? unitPriceText(String name, int cents) {
  final size = packSizeOf(name);
  if (size == null || cents <= 0) return null;
  // Uma unidade só não tem o que dividir.
  if (size.kind == PackKind.count && size.amount <= 1) return null;
  return formatUnitPrice(unitPriceCents(cents, size), size.kind);
}

/// Frase com o resultado da comparação, ou com o que falta preencher.
String sizeComparisonText({
  required PackSize? a,
  required int aCents,
  required PackSize? b,
  required int bCents,
}) {
  if (a == null || b == null || aCents <= 0 || bCents <= 0) {
    return tr(
      'Escreva o tamanho (ex.: 2kg, 500g, 1L, 12un) e o preço das duas opções.',
    );
  }
  final r = compareSizes(a, aCents, b, bCents);
  if (r == null) {
    return tr('Uma é peso e a outra é volume: não dá para comparar.');
  }
  final aPer = formatUnitPrice(r.aPerUnit, r.kind);
  final bPer = formatUnitPrice(r.bPerUnit, r.kind);
  if (r.same) return tr('As duas saem igual: {0}.', [aPer]);
  final pct = formatPct(r.percent);
  return r.bCheaper
      ? tr('A de {0} sai {1} mais em conta: {2}, contra {3} da de {4}.', [
          b.text,
          pct,
          bPer,
          aPer,
          a.text,
        ])
      : tr(
          'A de {0} continua valendo mais a pena: {1}, contra {2} da de {3}.',
          [a.text, aPer, bPer, b.text],
        );
}

/// Abre a comparação do item [name] (a [cents]) com outro tamanho.
/// Devolve a troca quando a pessoa escolhe levar o outro.
Future<SizeSwap?> showSizeComparison(
  BuildContext context, {
  required String name,
  required int cents,
}) => showSpendleDialog<SizeSwap>(
  context,
  width: 420,
  builder: (_) => _SizeCompareForm(name: name, cents: cents),
);

class _SizeCompareForm extends StatefulWidget {
  const _SizeCompareForm({required this.name, required this.cents});

  final String name;
  final int cents;

  @override
  State<_SizeCompareForm> createState() => _SizeCompareFormState();
}

class _SizeCompareFormState extends State<_SizeCompareForm> {
  late final _aSize = TextEditingController(
    text: packSizeOf(widget.name)?.text ?? '',
  );
  late final _aPrice = TextEditingController(text: formatCents(widget.cents));
  final _bSize = TextEditingController();
  final _bPrice = TextEditingController(text: formatCents(0));
  String? _bBarcode;

  @override
  void dispose() {
    _aSize.dispose();
    _aPrice.dispose();
    _bSize.dispose();
    _bPrice.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final a = packSizeOf(_aSize.text);
    final b = packSizeOf(_bSize.text);
    final aCents = parseCents(_aPrice.text);
    final bCents = parseCents(_bPrice.text);
    final result = a != null && b != null
        ? compareSizes(a, aCents, b, bCents)
        : null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DialogLabel(tr('Qual tamanho vale mais a pena?'), size: 18),
        const SizedBox(height: 4),
        Text(
          widget.name,
          style: TextStyle(color: c.text.withValues(alpha: 0.7), fontSize: 13),
        ),
        const SizedBox(height: 12),
        _OptionRow(
          label: tr('Na lista'),
          size: _aSize,
          price: _aPrice,
          sizeKey: const ValueKey('size-a'),
          priceKey: const ValueKey('size-a-price'),
          onChanged: () => setState(() {}),
        ),
        const SizedBox(height: 10),
        _OptionRow(
          label: tr('Outro tamanho'),
          size: _bSize,
          price: _bPrice,
          sizeKey: const ValueKey('size-b'),
          priceKey: const ValueKey('size-b-price'),
          onChanged: () => setState(() {}),
        ),
        // A etiqueta da prateleira já traz o tamanho no nome e o preço.
        if (hasPriceTagReader)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: PriceTagButton(
              onRead: (tag) => setState(() {
                if (tag.priceCents != null) {
                  _bPrice.text = formatCents(tag.priceCents!);
                }
                final size = tag.name == null ? null : packSizeOf(tag.name!);
                if (size != null) _bSize.text = size.text;
                _bBarcode = tag.barcode;
              }),
            ),
          ),
        const SizedBox(height: 14),
        Text(
          sizeComparisonText(a: a, aCents: aCents, b: b, bCents: bCents),
          key: const ValueKey('size-result'),
          textAlign: TextAlign.center,
          style: TextStyle(
            color: c.text,
            fontSize: 15,
            fontWeight: result == null ? FontWeight.normal : FontWeight.w600,
            height: 1.35,
          ),
        ),
        const SizedBox(height: 14),
        if (result != null && result.bCheaper && b != null)
          PillButton(
            key: const ValueKey('size-swap'),
            label: tr('Trocar pelo de {0}', [b.text]),
            bold: true,
            onPressed: () => Navigator.of(context).pop(
              SizeSwap(
                name: renameWithSize(widget.name, b.text),
                cents: bCents,
                barcode: _bBarcode,
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: PillButton(
            label: tr('Fechar'),
            primary: false,
            onPressed: () => Navigator.of(context).pop(),
          ),
        ),
      ],
    );
  }
}

/// Uma opção: tamanho e preço lado a lado.
class _OptionRow extends StatelessWidget {
  const _OptionRow({
    required this.label,
    required this.size,
    required this.price,
    required this.sizeKey,
    required this.priceKey,
    required this.onChanged,
  });

  final String label;
  final TextEditingController size;
  final TextEditingController price;
  final Key sizeKey;
  final Key priceKey;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      DialogLabel(label, size: 14),
      Row(
        children: [
          Expanded(
            child: PillTextField(
              key: sizeKey,
              controller: size,
              hint: tr('Ex.: 2kg'),
              onChanged: (_) => onChanged(),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: PillTextField(
              key: priceKey,
              controller: price,
              keyboardType: TextInputType.number,
              inputFormatters: [MoneyInputFormatter()],
              onChanged: (_) => onChanged(),
            ),
          ),
        ],
      ),
    ],
  );
}
