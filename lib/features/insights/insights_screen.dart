import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/i18n.dart';
import '../../core/insights.dart';
import '../../core/money.dart';
import '../../state/providers.dart';
import '../../state/suggestions_providers.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/glass.dart';
import '../../ui/widgets/secondary_screen.dart';
import '../../ui/widgets/spendle_widgets.dart';
import 'suggestions_view.dart';

Color insightColor(InsightTone tone, SpendleColors c) => switch (tone) {
  InsightTone.good => SpendleColors.ok,
  InsightTone.bad => SpendleColors.danger,
  InsightTone.neutral => c.mainButtons,
};

/// "Resumo do mês": gráfico dos últimos 6 meses + dicas cruzando os dados.
class InsightsScreen extends ConsumerWidget {
  const InsightsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final insights = ref.watch(insightsProvider);
    return SecondaryScreen(
      title: tr('Resumo do mês'),
      body: AsyncBody(
        value: insights,
        builder: (list) => ListView(
          padding: const EdgeInsets.only(bottom: 16),
          children: [
            const _History(),
            const SizedBox(height: 14),
            const SuggestionsSection(),
            if (list.isEmpty)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  tr(
                    'Lance salário e despesas para o Spendle começar a cruzar seus dados.',
                  ),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: SpendleColors.of(context).muted),
                ),
              ),
            for (final i in list) _InsightTile(insight: i),
          ],
        ),
      ),
    );
  }
}

class _InsightTile extends StatelessWidget {
  const _InsightTile({required this.insight});

  final Insight insight;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final color = insightColor(insight.tone, c);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Glass(
        radius: 18,
        color: c.window,
        opacity: c.brightness == Brightness.dark ? 0.45 : 0.7,
        blur: 12,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                margin: const EdgeInsets.only(top: 5),
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      insight.title,
                      style: TextStyle(
                        color: c.text,
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      insight.detail,
                      style: TextStyle(
                        color: c.text.withValues(alpha: 0.75),
                        fontSize: 12.5,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Barras dos gastos dos últimos 6 meses, com a renda como linha de fundo.
class _History extends ConsumerWidget {
  const _History();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = SpendleColors.of(context);
    final data = ref.watch(spendleDataProvider).value;
    final month = ref.watch(selectedMonthProvider);
    if (data == null) return const SizedBox.shrink();
    final months = [for (var i = 5; i >= 0; i--) month.addMonths(-i)];
    final summaries = [for (final m in months) data.personalSummary(m)];
    final maxValue = summaries
        .map((s) => s.spentTotal > s.income ? s.spentTotal : s.income)
        .fold<int>(1, (a, b) => a > b ? a : b);

    return Glass(
      radius: 22,
      color: c.area,
      opacity: 0.55,
      blur: 14,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr('Gastos x renda, últimos 6 meses'),
              style: TextStyle(
                color: c.text,
                fontWeight: FontWeight.bold,
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 110,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (var i = 0; i < months.length; i++)
                    Expanded(
                      child: Tooltip(
                        message: tr('{0}\nGastos: {1}\nRenda: {2}', [
                          months[i].longLabel(),
                          formatCents(summaries[i].spentTotal),
                          formatCents(summaries[i].income),
                        ]),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 5),
                          child: Stack(
                            alignment: Alignment.bottomCenter,
                            children: [
                              // Renda (fundo claro).
                              FractionallySizedBox(
                                heightFactor: summaries[i].income / maxValue,
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: c.mainButtons.withValues(
                                      alpha: 0.14,
                                    ),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                ),
                              ),
                              // Gastos.
                              FractionallySizedBox(
                                heightFactor:
                                    (summaries[i].spentTotal / maxValue).clamp(
                                      0.02,
                                      1.0,
                                    ),
                                widthFactor: 0.62,
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: summaries[i].balance < 0
                                        ? SpendleColors.danger
                                        : (months[i] == month
                                              ? c.mainButtons
                                              : c.mainButtons.withValues(
                                                  alpha: 0.55,
                                                )),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                for (final m in months)
                  Expanded(
                    child: Text(
                      DateFormat.MMM(currentIntlLocale)
                          .format(DateTime(m.year, m.month))
                          .replaceAll('.', ''),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: c.text.withValues(alpha: m == month ? 1 : 0.6),
                        fontSize: 11,
                        fontWeight: m == month
                            ? FontWeight.bold
                            : FontWeight.normal,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Faixa de vidro com a dica mais importante, na tela inicial.
class InsightStrip extends ConsumerWidget {
  const InsightStrip({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = SpendleColors.of(context);
    final first = ref.watch(insightsProvider).value?.firstOrNull;
    final suggestions = ref.watch(suggestionsProvider).value?.length ?? 0;
    return GestureDetector(
      onTap: onTap,
      child: Glass(
        radius: 16,
        color: c.window,
        opacity: c.brightness == Brightness.dark ? 0.4 : 0.6,
        blur: 10,
        child: ConstrainedBox(
          // No celular a faixa é mais alta, para ser fácil de tocar, e o
          // texto pode ocupar duas linhas em vez de ser cortado.
          constraints: BoxConstraints(
            minHeight: isPhoneLayout(context) ? phoneTapTarget : 34,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(
              children: [
                SpendleIcon(
                  SpendleIcons.sparkle,
                  color: first == null
                      ? c.mainButtons
                      : insightColor(first.tone, c),
                  size: 16,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    first?.title ?? tr('Resumo do mês'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: c.text,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Text(
                  suggestions == 0
                      ? tr('ver resumo')
                      : suggestions == 1
                      ? tr('1 sugestão')
                      : tr('{0} sugestões', [suggestions]),
                  style: TextStyle(
                    color: c.text.withValues(alpha: 0.6),
                    fontSize: 11,
                  ),
                ),
                const SizedBox(width: 4),
                SpendleIcon(
                  SpendleIcons.rightArrow,
                  color: c.text.withValues(alpha: 0.6),
                  size: 10,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
