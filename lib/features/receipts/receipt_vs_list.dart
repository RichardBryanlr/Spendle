/// Resumo depois de ler a nota: quanto o caixa cobrou contra o que a lista
/// dizia, e de onde veio a diferença.
library;

import 'package:material_ui/material_ui.dart';

import '../../core/i18n.dart';
import '../../core/money.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/spendle_widgets.dart';
import 'receipt_match.dart';

Future<void> showReceiptVsList(BuildContext context, ReceiptVsList vs) =>
    showSpendleDialog<void>(
      context,
      width: 440,
      builder: (_) => ReceiptVsListPanel(vs: vs),
    );

class ReceiptVsListPanel extends StatelessWidget {
  const ReceiptVsListPanel({super.key, required this.vs});

  final ReceiptVsList vs;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final diff = vs.diffCents;
    final muted = TextStyle(color: c.muted, fontSize: 12, height: 1.3);

    // Uma linha por motivo, só os que existem; embaixo, os itens.
    Widget reason(String label, int cents, List<String> names) {
      final color = cents > 0
          ? SpendleColors.danger
          : cents < 0
          ? SpendleColors.ok
          : c.text;
      return Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      color: c.text,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Text(
                  '${cents > 0
                      ? '+'
                      : cents < 0
                      ? '−'
                      : ''}${formatCents(cents.abs())}',
                  style: TextStyle(
                    color: color,
                    fontSize: 13.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            if (names.isNotEmpty)
              Text(
                [
                  ...names.take(4),
                  if (names.length > 4) tr('e mais {0}', [names.length - 4]),
                ].join(', '),
                style: muted,
              ),
          ],
        ),
      );
    }

    String gap(PriceGap g) =>
        '${g.name} ${formatCents(g.listCents)} → ${formatCents(g.receiptCents)}';

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DialogLabel(tr('Nota × lista'), size: 18),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: Labeled(
                label: tr('Nota'),
                child: ValuePill(cents: vs.receiptCents),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Labeled(
                label: tr('Lista'),
                child: ValuePill(cents: vs.listCents, primary: false),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          diff == 0
              ? tr('Igual à lista.')
              : diff > 0
              ? tr('{0} a mais que a lista', [formatCents(diff)])
              : tr('{0} a menos que a lista', [formatCents(-diff)]),
          textAlign: TextAlign.center,
          style: TextStyle(
            color: diff > 0
                ? SpendleColors.danger
                : diff < 0
                ? SpendleColors.ok
                : c.text,
            fontSize: 15,
            fontWeight: FontWeight.bold,
          ),
        ),
        if (vs.extra.isNotEmpty)
          reason(tr('Fora da lista'), vs.extraCents, [
            for (final l in vs.extra) l.name,
          ]),
        if (vs.unchecked.isNotEmpty)
          reason(tr('Pegos sem check'), vs.uncheckedCents, [
            for (final g in vs.unchecked) g.name,
          ]),
        if (vs.priceGaps.isNotEmpty)
          reason(tr('Preço diferente no caixa'), vs.gapsCents, [
            for (final g in vs.priceGaps) gap(g),
          ]),
        if (vs.notFound.isNotEmpty)
          reason(tr('Com check e fora da nota'), -vs.notFoundCents, [
            for (final i in vs.notFound) i.name,
          ]),
        if (vs.discountCents > 0)
          reason(tr('Descontos'), -vs.discountCents, const []),
        Padding(
          padding: const EdgeInsets.only(top: 16),
          child: PillButton(
            label: tr('Fechar'),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ),
      ],
    );
  }
}
