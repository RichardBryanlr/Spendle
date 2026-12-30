/// Quadro da reserva da volta das férias, no cartão das férias: quanto
/// guardar para o mês da volta, quanto já está guardado na meta ligada e o
/// botão para criar ou escolher essa meta (a mesma que aparece em Metas).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/i18n.dart';
import '../../core/money.dart';
import '../../core/return_reserve.dart';
import '../../data/models/models.dart';
import '../../data/repositories/memory_table_repository.dart';
import '../../state/goals_providers.dart';
import '../../state/providers.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/form_help.dart';
import '../../ui/widgets/spendle_widgets.dart';
import '../goals/goals_screen.dart';
import '../settings/people_names.dart';

/// Reserva das férias [vacation], ou null quando os dados ainda não chegaram
/// ou as férias não pedem reserva.
ReturnReserve? watchReturnReserve(WidgetRef ref, SalaryBenefit vacation) {
  final data = ref.watch(spendleDataProvider).value;
  if (data == null) return null;
  final goals = ref.watch(goalsProvider).value ?? const <Goal>[];
  return data.returnReserveOf(vacation, goals: goals);
}

/// "Em janeiro de 2027 entram R$ X e saem R$ Y..."
String returnReserveExplanation(ReturnReserve r) {
  final month = r.month.longLabel();
  final lines = [
    if (r.fromSalary)
      tr(
        'Em {0} o salário vem menor, porque parte dele já veio nas férias. Como {0} ainda não tem contas no Spendle, a sugestão é o salário desses dias: guardando esse valor, {0} fica parecido com um mês normal.',
        [month],
      )
    else if (r.needed)
      tr(
        'Em {0} o salário vem menor, porque parte dele já veio nas férias. Pelas contas desse mês que já estão no Spendle, entram {1} e saem {2}: faltam {3}.',
        [
          month,
          formatCents(r.incomeCents),
          formatCents(r.spentCents),
          formatCents(r.neededCents),
        ],
      )
    else
      tr(
        'Pelas contas de {0} que já estão no Spendle, a renda desse mês cobre tudo.',
        [month],
      ),
    tr(
      'O que você guardar na reserva sai do Saldo do mês em que guardou e entra sozinho no Saldo de {0}, sem precisar retirar. Tirar o dinheiro da caixinha em {0} não conta de novo.',
      [month],
    ),
    tr('A sugestão muda quando você lança ou apaga contas de {0}.', [month]),
  ];
  return lines.join('\n\n');
}

class ReturnReserveBox extends ConsumerWidget {
  const ReturnReserveBox({super.key, required this.vacation});

  final SalaryBenefit vacation;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = watchReturnReserve(ref, vacation);
    if (r == null) return const SizedBox.shrink();
    final c = SpendleColors.of(context);
    final accent = r.done ? SpendleColors.ok : c.labelColor;
    final muted = TextStyle(
      color: c.text.withValues(alpha: 0.75),
      fontSize: 13,
    );
    final strong = TextStyle(
      color: c.text,
      fontSize: 14,
      fontWeight: FontWeight.w700,
    );

    Widget row(String label, int cents, {Color? color}) => Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        children: [
          Expanded(child: Text(label, style: muted)),
          Text(
            formatCents(cents),
            style: strong.copyWith(color: color ?? c.text),
          ),
        ],
      ),
    );

    final goal = r.goal;
    // Sem a migração 0036 a férias não guarda a meta ligada. Sem servidor
    // (dados só no aparelho), sempre guarda.
    final canLink =
        vacation.hasReserveGoalColumn ||
        ref.read(repositoryProvider).salaryBenefits is MemoryTableRepository;

    return Container(
      key: const ValueKey('reserva-volta-ferias'),
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.fromLTRB(12, 8, 6, 10),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  tr('Reserva para a volta em {0}', [r.month.longLabel()]),
                  style: TextStyle(
                    color: accent,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              InfoButton(
                title: 'Reserva da volta das férias',
                info: returnReserveExplanation(r),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                row(tr('Sugestão: guardar'), r.neededCents),
                if (goal != null) ...[
                  row(tr('Guardado em {0}', [_name(goal)]), r.savedCents),
                  if (r.done)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        tr('Tudo guardado. Entra no Saldo de {0}.', [
                          r.month.longLabel(),
                        ]),
                        key: const ValueKey('reserva-tudo-guardado'),
                        style: strong.copyWith(color: SpendleColors.ok),
                      ),
                    )
                  else
                    row(
                      tr('Falta guardar'),
                      r.remainingCents,
                      color: c.labelColor,
                    ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 8),
          if (!canLink)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Text(
                tr(
                  'Para guardar a reserva numa meta, aplique a migração 0036 no Supabase.',
                ),
                style: muted.copyWith(fontSize: 12),
              ),
            )
          else if (goal == null)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Row(
                children: [
                  Expanded(
                    child: PillButton(
                      label: tr('Criar a reserva'),
                      icon: SpendleIcons.plus,
                      height: 36,
                      onPressed: () => _create(context, ref, r),
                    ),
                  ),
                  if ((ref.watch(goalsProvider).value ?? const [])
                      .isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Expanded(
                      child: PillButton(
                        label: tr('Usar uma meta'),
                        primary: false,
                        height: 36,
                        onPressed: () => _pick(context, ref),
                      ),
                    ),
                  ],
                ],
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Row(
                children: [
                  Expanded(
                    child: PillButton(
                      label: tr('Ver nas Metas'),
                      primary: false,
                      height: 36,
                      onPressed: () => pushScreen(
                        context,
                        GoalDetailScreen(goalId: goal.id),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  GhostIconButton(
                    icon: SpendleIcons.x,
                    tooltip: tr('Desligar a meta das férias'),
                    onPressed: () => _link(context, ref, null),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  static String _name(Goal g) => g.name.isEmpty ? tr('Meta') : g.name;

  /// Liga as férias à meta [goalId] (null desliga).
  Future<void> _link(BuildContext context, WidgetRef ref, String? goalId) =>
      runGuarded(
        context,
        () => ref
            .read(repositoryProvider)
            .salaryBenefits
            .upsert(
              goalId == null
                  ? vacation.copyWith(clearReserveGoal: true)
                  : vacation.copyWith(reserveGoalId: goalId),
            ),
      );

  /// Cria uma meta "Volta das férias" com a sugestão e liga às férias.
  Future<void> _create(
    BuildContext context,
    WidgetRef ref,
    ReturnReserve r,
  ) async {
    final repo = ref.read(repositoryProvider);
    String? id;
    await runGuarded(context, () async {
      id = await repo.goalActions.create(
        name: tr('Volta das férias'),
        targetCents: r.neededCents,
        // Guardar até o mês antes da volta.
        targetMonth: r.month.previous,
        displayName: await myDefaultName(ref),
      );
      refreshGoals(ref);
    });
    if (id == null || !context.mounted) return;
    await _link(context, ref, id);
  }

  /// Escolhe uma meta que já existe para ser a reserva.
  Future<void> _pick(BuildContext context, WidgetRef ref) async {
    final goals = ref.read(goalsProvider).value ?? const <Goal>[];
    final picked = await showSpendleDialog<String>(
      context,
      width: 400,
      builder: (ctx) {
        final c = SpendleColors.of(ctx);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DialogLabel(tr('Qual meta guarda a reserva?')),
            for (final g in goals)
              InkWell(
                key: ValueKey('escolher-meta-${g.id}'),
                borderRadius: BorderRadius.circular(12),
                onTap: () => Navigator.of(ctx).pop(g.id),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 12,
                  ),
                  child: Text(
                    _name(g),
                    style: TextStyle(
                      color: c.text,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
    if (picked == null || !context.mounted) return;
    await _link(context, ref, picked);
  }
}
