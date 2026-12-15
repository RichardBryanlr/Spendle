/// Explicação das cores da bolinha de status da fatura (verde, amarelo e
/// vermelho), aberta ao tocar na pílula da Fatura.
library;

import 'package:material_ui/material_ui.dart';

import '../../core/i18n.dart';
import '../../core/month_summary.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/spendle_widgets.dart';

/// Abre a explicação das cores, com a de agora ([current]) em destaque.
/// [company] troca "salário" por "receita da empresa" na nota do fim.
Future<void> showStatusLegend(
  BuildContext context, {
  required BillStatus current,
  bool company = false,
}) => showSpendleDialog<void>(
  context,
  builder: (ctx) => StatusLegend(current: current, company: company),
);

class StatusLegend extends StatelessWidget {
  const StatusLegend({super.key, required this.current, this.company = false});

  final BillStatus current;
  final bool company;

  static (String, String) textOf(BillStatus s) => switch (s) {
    BillStatus.ok => (
      tr('Tudo certo'),
      tr('A fatura está abaixo de 95% do que entra no mês.'),
    ),
    BillStatus.warning => (
      tr('Atenção'),
      tr('A fatura chegou a 95% ou mais do que entra no mês. Sobra pouco.'),
    ),
    BillStatus.danger => (
      tr('Saldo negativo'),
      tr(
        'A fatura passou do que entra no mês, e o saldo ficou abaixo de zero.',
      ),
    ),
  };

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          tr('O que a cor da bolinha quer dizer'),
          textAlign: TextAlign.center,
          style: TextStyle(
            color: c.text,
            fontSize: 16,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 16),
        for (final s in BillStatus.values) ...[
          _LegendRow(status: s, current: s == current),
          const SizedBox(height: 8),
        ],
        const SizedBox(height: 4),
        Text(
          company
              ? tr(
                  'O que entra no mês é a receita da empresa mais as receitas extras do mês.',
                )
              : tr(
                  'O que entra no mês é o seu salário mais as receitas extras do mês.',
                ),
          textAlign: TextAlign.center,
          style: TextStyle(color: c.text.withValues(alpha: 0.75), fontSize: 12),
        ),
        const SizedBox(height: 16),
        Center(
          child: PillButton(
            label: tr('Entendi'),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ),
      ],
    );
  }
}

class _LegendRow extends StatelessWidget {
  const _LegendRow({required this.status, required this.current});

  final BillStatus status;
  final bool current;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final (title, body) = StatusLegend.textOf(status);
    final color = statusColor(status);
    return Semantics(
      selected: current,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(
          color: current ? color.withValues(alpha: 0.14) : c.fieldFill,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: current ? color : c.fieldBorder,
            width: current ? 1.6 : 1,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          style: TextStyle(
                            color: c.onField,
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                      ),
                      if (current) ...[
                        const SizedBox(width: 8),
                        Text(
                          tr('agora'),
                          style: TextStyle(
                            color: c.onField.withValues(alpha: 0.7),
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(body, style: TextStyle(color: c.onField, fontSize: 13)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
