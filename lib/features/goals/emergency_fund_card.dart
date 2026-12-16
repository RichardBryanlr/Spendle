/// Reserva de emergência: um valor guardado para imprevistos, separado do
/// dinheiro do dia a dia (o "Livre para gastar"). Fica no topo de Metas. O que
/// a pessoa guarda num mês sai do Saldo desse mês; o que usa volta para ele.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/emergency.dart';
import '../../core/i18n.dart';
import '../../core/money.dart';
import '../../core/year_month.dart';
import '../../data/models/models.dart';
import '../../state/providers.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/info_button.dart';
import '../../ui/widgets/spendle_widgets.dart';

/// Contas fixas do mês atual (para sugerir a meta e dizer quantos meses o
/// valor guardado cobre).
final _monthlyCostsProvider = Provider<int>((ref) {
  final data = ref.watch(spendleDataProvider).value;
  if (data == null) return 0;
  return monthlyCostsOf(data.personalSummary(YearMonth.now()));
});

class EmergencyFundCard extends ConsumerWidget {
  const EmergencyFundCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = SpendleColors.of(context);
    final fund =
        ref.watch(emergencyFundProvider).value ??
        EmergencyFund(id: ref.watch(userIdProvider));
    final unavailable = ref.watch(emergencyFundUnavailableProvider);
    final costs = ref.watch(_monthlyCostsProvider);
    final suggestion = costs * emergencyMonths;
    final data = ref.watch(spendleDataProvider).value;
    final saved = data?.emergencyBalance ?? 0;
    final thisMonth = data?.emergencySavedIn(YearMonth.now()) ?? 0;
    final empty = fund.targetCents == 0 && saved == 0;
    final percent = emergencyPercent(saved, fund.targetCents);
    final covered = monthsCovered(saved, costs);
    final muted = TextStyle(
      color: c.text.withValues(alpha: 0.75),
      fontSize: 13,
    );

    Future<void> save(EmergencyFund next) => runGuarded(
      context,
      () => ref.read(repositoryProvider).emergencyFunds.upsert(next),
    );

    Future<void> editTarget() async {
      final v = await showMoneyDialog(
        context,
        title: tr('Quanto quer ter guardado?'),
        cents: fund.targetCents > 0 ? fund.targetCents : suggestion,
      );
      if (v != null && context.mounted) {
        await save(fund.copyWith(targetCents: v));
      }
    }

    Future<void> move({required bool add}) async {
      final v = await showMoneyDialog(
        context,
        title: add ? tr('Quanto você guardou?') : tr('Quanto você usou?'),
        cents: 0,
      );
      if (v == null || v <= 0 || !context.mounted) return;
      // Não dá para usar mais do que tem guardado.
      final delta = emergencyAfter(saved, add ? v : -v) - saved;
      if (delta == 0) return;
      await runGuarded(
        context,
        () => ref
            .read(repositoryProvider)
            .emergencyMoves
            .upsert(
              EmergencyMove(
                id: newId(),
                month: YearMonth.now(),
                amountCents: delta,
              ),
            ),
      );
    }

    void notActive() => ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(
          tr('A reserva de emergência ainda não foi ativada no servidor.'),
        ),
      ),
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Material(
        color: c.window.withValues(
          alpha: c.brightness == Brightness.dark ? 0.45 : 0.6,
        ),
        borderRadius: BorderRadius.circular(22),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 12, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  SpendleIcon(SpendleIcons.shield, color: c.strong, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      tr('Reserva de emergência'),
                      style: TextStyle(
                        color: c.text,
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                  ),
                  InfoButton(
                    title: 'Reserva de emergência',
                    size: 18,
                    builder: (_) => emergencyInfo(),
                  ),
                  if (!empty)
                    IconButton(
                      tooltip: tr('Mudar a meta'),
                      onPressed: unavailable ? notActive : editTarget,
                      icon: SpendleIcon(
                        SpendleIcons.pencil,
                        color: c.text.withValues(alpha: 0.7),
                        size: 15,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              if (empty) ...[
                Text(
                  tr('Dinheiro guardado só para imprevistos.'),
                  style: muted,
                ),
                if (suggestion > 0) ...[
                  const SizedBox(height: 4),
                  Text(
                    tr('Sugestão: {0} ({1} meses das suas contas)', [
                      formatCents(suggestion),
                      emergencyMonths,
                    ]),
                    style: muted,
                  ),
                ],
                const SizedBox(height: 12),
                PillButton(
                  label: tr('Definir meta'),
                  icon: SpendleIcons.plus,
                  onPressed: unavailable ? notActive : editTarget,
                ),
              ] else ...[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: formatCents(saved),
                              style: TextStyle(
                                color: c.text,
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                              ),
                            ),
                            if (fund.targetCents > 0)
                              TextSpan(
                                text: tr(' de {0}', [
                                  formatCents(fund.targetCents),
                                ]),
                                style: muted,
                              ),
                          ],
                        ),
                      ),
                    ),
                    Text(
                      '$percent%',
                      style: TextStyle(
                        color: percent >= 100 ? SpendleColors.ok : c.text,
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                _Bar(percent: percent),
                if (covered != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    covered == 1
                        ? tr('Cobre 1 mês das suas contas')
                        : tr('Cobre {0} meses das suas contas', [
                            _months(covered),
                          ]),
                    style: muted,
                  ),
                ],
                if (thisMonth != 0) ...[
                  const SizedBox(height: 4),
                  Text(
                    thisMonth > 0
                        ? tr('Neste mês, {0} saiu do Saldo para cá.', [
                            formatCents(thisMonth),
                          ])
                        : tr('Neste mês, {0} voltou daqui para o Saldo.', [
                            formatCents(-thisMonth),
                          ]),
                    style: muted,
                  ),
                ],
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: PillButton(
                        label: tr('Guardar'),
                        icon: SpendleIcons.plus,
                        onPressed: unavailable
                            ? notActive
                            : () => move(add: true),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: PillButton(
                        label: tr('Usar'),
                        primary: false,
                        onPressed: unavailable || saved == 0
                            ? (unavailable ? notActive : null)
                            : () => move(add: false),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

String _months(double m) =>
    NumberFormat('#0.#', I18n.instance.language.intlLocale).format(m);

class _Bar extends StatelessWidget {
  const _Bar({required this.percent});

  final int percent;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return Semantics(
      label: tr('{0}% da meta', [percent]),
      child: Container(
        height: 10,
        decoration: BoxDecoration(
          color: c.text.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(5),
        ),
        alignment: Alignment.centerLeft,
        child: FractionallySizedBox(
          widthFactor: percent / 100,
          heightFactor: 1,
          child: Container(
            decoration: BoxDecoration(
              color: percent >= 100 ? SpendleColors.ok : c.strong,
              borderRadius: BorderRadius.circular(5),
            ),
          ),
        ),
      ),
    );
  }
}

/// O que o (i) da reserva de emergência explica.
Widget emergencyInfo() => Column(
  mainAxisSize: MainAxisSize.min,
  crossAxisAlignment: CrossAxisAlignment.stretch,
  children: [
    InfoNote(
      tr(
        'Dinheiro para imprevistos, como uma conta de saúde, um conserto ou '
        'ficar sem renda. Não é para o dia a dia.',
      ),
    ),
    InfoNote(
      tr(
        'O costume é guardar de 3 a 6 meses das suas contas. Use Guardar e '
        'Usar para registrar o que entra e sai dela.',
      ),
    ),
    InfoNote(
      tr(
        'O que você guarda num mês sai do Saldo desse mês. O que você usa '
        'volta para o Saldo do mês em que usou.',
      ),
    ),
  ],
);
