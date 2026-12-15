import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/goals.dart';
import '../../core/i18n.dart';
import '../../core/money.dart';
import '../../core/year_month.dart';
import '../../data/friendly_error.dart';
import '../../data/models/models.dart';
import '../../state/goals_providers.dart';
import '../../state/providers.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/secondary_screen.dart';
import '../../ui/widgets/spendle_widgets.dart';
import '../auth/auth.dart';
import '../financing/financing_screen.dart'
    show MonthInputFormatter, formatMonthField, parseMonthField;

/// "Metas": guardar dinheiro aos poucos para um objetivo (apartamento,
/// viagem, reserva). Uma meta pode ser só sua ou conjunta: quem entra com o
/// código de convite guarda junto, e cada um vê quanto já foi juntado e
/// quanto cada pessoa colocou.
class GoalsScreen extends ConsumerWidget {
  const GoalsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = SpendleColors.of(context);
    final views = ref.watch(goalViewsProvider);
    final unavailable = ref.watch(goalsUnavailableProvider);
    final userId = ref.watch(userIdProvider);

    return SecondaryScreen(
      title: tr('Metas'),
      center: const SizedBox.shrink(),
      body: AsyncBody(
        value: views,
        builder: (items) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: items.isEmpty
                  ? EmptyState(
                      art: SpendleArt.goals,
                      title: unavailable
                          ? tr('Metas ainda não ativadas')
                          : tr('Guarde dinheiro para um objetivo'),
                      hint: unavailable
                          ? tr(
                              'Aplique a migração 0008_metas.sql no Supabase para usar esta tela.',
                            )
                          : tr(
                              'Crie uma meta, como um apartamento ou uma viagem, e registre cada valor que guardar. Para juntar com alguém, mande o código da meta para a pessoa.',
                            ),
                    )
                  : ListView(
                      padding: const EdgeInsets.only(bottom: 12),
                      children: [
                        for (final v in items)
                          GoalCard(
                            key: ValueKey(v.goal.id),
                            view: v,
                            userId: userId,
                            onOpen: () => pushScreen(
                              context,
                              GoalDetailScreen(goalId: v.goal.id),
                            ),
                          ),
                      ],
                    ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: PillButton(
                    label: tr('Nova meta'),
                    icon: SpendleIcons.plus,
                    onPressed: unavailable
                        ? () => _notActive(context)
                        : () => createGoal(context, ref),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: PillButton(
                    label: tr('Entrar com código'),
                    primary: false,
                    onPressed: unavailable
                        ? () => _notActive(context)
                        : () => joinGoal(context, ref),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      trailing: [
        if (unavailable)
          Tooltip(
            message: tr('Aplique a migração 0008 no Supabase'),
            child: Icon(Icons.info_outline, color: c.text, size: 20),
          ),
      ],
    );
  }
}

void _notActive(BuildContext context) => ScaffoldMessenger.maybeOf(context)
    ?.showSnackBar(
      SnackBar(
        content: Text(
          tr('As metas ainda não foram ativadas no servidor do Spendle.'),
        ),
      ),
    );

/// Nome que aparece para os outros participantes (a parte do e-mail antes
/// do @, como nas casas). Dá para trocar depois na meta.
String _defaultName(WidgetRef ref) {
  final email = ref.read(authServiceProvider)?.currentEmail ?? '';
  final name = email.split('@').first;
  return name.isEmpty ? tr('Eu') : name[0].toUpperCase() + name.substring(1);
}

/// Cria uma meta e abre a tela dela.
Future<void> createGoal(BuildContext context, WidgetRef ref) async {
  final result = await showSpendleDialog<_GoalFormResult>(
    context,
    width: 440,
    builder: (_) => const _GoalForm(),
  );
  if (result == null || !context.mounted) return;
  final repo = ref.read(repositoryProvider);
  String? id;
  await runGuarded(context, () async {
    id = await repo.goalActions.create(
      name: result.name,
      targetCents: result.targetCents,
      targetMonth: result.targetMonth,
      displayName: _defaultName(ref),
    );
    refreshGoals(ref);
  });
  if (id != null && context.mounted) {
    await pushScreen(context, GoalDetailScreen(goalId: id!));
  }
}

/// Entra na meta de outra pessoa pelo código de convite.
Future<void> joinGoal(BuildContext context, WidgetRef ref) async {
  final code = await showTextDialog(
    context,
    title: tr('Código da meta:'),
    hint: tr('Ex.: 7F3A9C'),
    okLabel: tr('Entrar'),
    upperCase: true,
  );
  if (code == null || code.isEmpty || !context.mounted) return;
  final repo = ref.read(repositoryProvider);
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    final id = await repo.goalActions.join(code, _defaultName(ref));
    refreshGoals(ref);
    messenger?.showSnackBar(
      SnackBar(content: Text(tr('Você entrou na meta!'))),
    );
    if (context.mounted) {
      await pushScreen(context, GoalDetailScreen(goalId: id));
    }
  } catch (e) {
    messenger?.showSnackBar(SnackBar(content: Text(friendlyError(e))));
  }
}

/// Registra um valor guardado (ou tirado) numa meta.
Future<void> addContribution(
  BuildContext context,
  WidgetRef ref,
  Goal goal, {
  bool withdrawal = false,
}) async {
  final result = await showSpendleDialog<GoalContribution>(
    context,
    builder: (_) => _ContributionForm(
      goal: goal,
      userId: ref.read(userIdProvider),
      withdrawal: withdrawal,
    ),
  );
  if (result == null || !context.mounted) return;
  await runGuarded(
    context,
    () => ref.read(repositoryProvider).goalContributions.upsert(result),
  );
}

// ---------------------------------------------------------------------------
// Cartão da meta (lista e topo da tela da meta)
// ---------------------------------------------------------------------------

class GoalCard extends ConsumerWidget {
  const GoalCard({
    super.key,
    required this.view,
    required this.userId,
    this.onOpen,
  });

  final GoalView view;
  final String userId;

  /// Toque no cartão (na lista abre a meta). Null na tela da própria meta.
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = SpendleColors.of(context);
    final g = view.goal;
    final p = view.progress;
    final muted = TextStyle(color: c.text.withValues(alpha: 0.7), fontSize: 12);
    final others = view.members.where((m) => m.userId != userId).toList();

    final String who;
    if (others.isEmpty) {
      who = tr('Só sua');
    } else {
      who = tr('Com {0}', [
        others
            .map((m) => m.displayName.isEmpty ? tr('Sem nome') : m.displayName)
            .join(', '),
      ]);
    }

    final card = Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              SpendleIcon(
                view.isJoint ? SpendleIcons.people : SpendleIcons.addMoney,
                color: c.strong,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      g.name.isEmpty ? tr('Meta') : g.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: c.text,
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                    Text(who, style: muted),
                  ],
                ),
              ),
              Text(
                p.reached ? tr('Alcançada') : '${p.percent}%',
                style: TextStyle(
                  color: p.reached ? SpendleColors.ok : c.text,
                  fontWeight: FontWeight.bold,
                  fontSize: 15,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          GoalProgressBar(progress: p),
          const SizedBox(height: 8),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: formatCents(p.savedCents),
                  style: TextStyle(
                    color: c.text,
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                  ),
                ),
                TextSpan(
                  text: tr(' de {0}', [formatCents(g.targetCents)]),
                  style: TextStyle(color: c.text, fontSize: 14),
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          Text(goalPlanText(view), style: muted.copyWith(height: 1.4)),
          if (view.isJoint) ...[
            const SizedBox(height: 10),
            for (final s in p.shares)
              _ShareLine(
                name: _personName(view, s.userId, userId),
                cents: s.savedCents,
                fraction: s.fraction,
              ),
          ],
          if (onOpen != null) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: PillButton(
                    label: tr('Guardar dinheiro'),
                    height: 36,
                    onPressed: () => addContribution(context, ref, g),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: PillButton(
                    label: tr('Ver meta'),
                    primary: false,
                    height: 36,
                    onPressed: onOpen,
                  ),
                ),
              ],
            ),
          ],
        ],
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
        child: onOpen == null ? card : InkWell(onTap: onOpen, child: card),
      ),
    );
  }
}

/// "Faltam R$ X. Guardando R$ Y por mês, vocês chegam lá em ..."
String goalPlanText(GoalView view, {YearMonth? today}) {
  final p = view.progress;
  final g = view.goal;
  if (p.reached) {
    return view.isJoint
        ? tr('Vocês chegaram lá! Parabéns.')
        : tr('Você chegou lá! Parabéns.');
  }
  if (g.targetCents <= 0) return tr('Defina quanto quer juntar.');
  final left = tr('Faltam {0}.', [formatCents(p.remainingCents)]);
  final month = g.targetMonth;
  if (month == null) return left;
  if (p.overdue) {
    return '$left ${tr('O prazo era {0}.', [month.longLabel()])}';
  }
  final monthly = formatCents(p.monthlyNeededCents ?? p.remainingCents);
  return '$left ${view.isJoint ? tr('Guardando {0} por mês, vocês chegam lá em {1}.', [monthly, month.longLabel()]) : tr('Guardando {0} por mês, você chega lá em {1}.', [monthly, month.longLabel()])}';
}

String _personName(GoalView view, String personId, String userId) {
  final name = view.nameOf(personId);
  if (personId == userId) {
    return tr('{0} (você)', [name.isEmpty ? tr('Você') : name]);
  }
  if (!view.hasMember(personId)) return tr('Alguém que saiu');
  return name.isEmpty ? tr('Sem nome') : name;
}

/// Barra de progresso da meta.
class GoalProgressBar extends StatelessWidget {
  const GoalProgressBar({super.key, required this.progress, this.height = 12});

  final GoalProgress progress;
  final double height;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final fill = progress.reached ? SpendleColors.ok : c.strong;
    return Semantics(
      label: tr('{0}% da meta', [progress.percent]),
      child: Container(
        height: height,
        decoration: BoxDecoration(
          color: c.text.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(height / 2),
        ),
        alignment: Alignment.centerLeft,
        child: FractionallySizedBox(
          widthFactor: progress.fraction,
          heightFactor: 1,
          child: Container(
            decoration: BoxDecoration(
              color: fill,
              borderRadius: BorderRadius.circular(height / 2),
            ),
          ),
        ),
      ),
    );
  }
}

class _ShareLine extends StatelessWidget {
  const _ShareLine({
    required this.name,
    required this.cents,
    required this.fraction,
  });

  final String name;
  final int cents;
  final double fraction;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: c.text, fontSize: 13),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            formatCents(cents),
            style: TextStyle(
              color: c.text,
              fontWeight: FontWeight.w600,
              fontSize: 13,
            ),
          ),
          SizedBox(
            width: 48,
            child: Text(
              '${(fraction * 100).round()}%',
              textAlign: TextAlign.right,
              style: TextStyle(
                color: c.text.withValues(alpha: 0.7),
                fontSize: 12,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Tela de uma meta: histórico, participantes, código e ajustes
// ---------------------------------------------------------------------------

class GoalDetailScreen extends ConsumerWidget {
  const GoalDetailScreen({super.key, required this.goalId});

  final String goalId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final views = ref.watch(goalViewsProvider);
    final userId = ref.watch(userIdProvider);
    final view = views.value?.where((v) => v.goal.id == goalId).firstOrNull;
    final repo = ref.read(repositoryProvider);

    return SecondaryScreen(
      title: view?.goal.name ?? tr('Meta'),
      center: const SizedBox.shrink(),
      trailing: [
        if (view != null)
          GhostIconButton(
            icon: SpendleIcons.gear,
            tooltip: tr('Editar meta'),
            onPressed: () async {
              final r = await showSpendleDialog<_GoalFormResult>(
                context,
                width: 440,
                builder: (_) => _GoalForm(current: view.goal),
              );
              if (r == null || !context.mounted) return;
              await runGuarded(
                context,
                () => repo.goals.update(
                  view.goal.copyWith(
                    name: r.name,
                    targetCents: r.targetCents,
                    targetMonth: r.targetMonth,
                    clearTargetMonth: r.targetMonth == null,
                  ),
                ),
              );
            },
          ),
      ],
      body: AsyncBody(
        value: views,
        builder: (_) {
          if (view == null) {
            return Center(
              child: Text(
                tr('Esta meta não existe mais.'),
                style: TextStyle(color: SpendleColors.of(context).text),
              ),
            );
          }
          return _GoalDetailBody(view: view, userId: userId);
        },
      ),
    );
  }
}

class _GoalDetailBody extends ConsumerWidget {
  const _GoalDetailBody({required this.view, required this.userId});

  final GoalView view;
  final String userId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = SpendleColors.of(context);
    final g = view.goal;
    final repo = ref.read(repositoryProvider);
    final me = view.members.where((m) => m.userId == userId).firstOrNull;
    final title = TextStyle(
      color: c.text,
      fontWeight: FontWeight.bold,
      fontSize: 14,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.only(bottom: 12),
            children: [
              GoalCard(view: view, userId: userId),
              Row(
                children: [
                  Expanded(child: Text(tr('Quem participa'), style: title)),
                  _InviteChip(code: g.inviteCode),
                ],
              ),
              const SizedBox(height: 6),
              for (final m in view.members)
                RowCard(
                  children: [
                    Expanded(
                      child: Text(
                        _personName(view, m.userId, userId),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: c.text, fontSize: 14),
                      ),
                    ),
                    Text(
                      formatCents(view.progress.savedBy(m.userId)),
                      style: TextStyle(
                        color: c.text,
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    ),
                    if (m.userId == userId)
                      Builder(
                        builder: (rowContext) => GhostIconButton(
                          icon: SpendleIcons.pencil,
                          tooltip: tr('Seu nome na meta'),
                          size: 28,
                          onPressed: () async {
                            final name = await showRenameFocus(
                              rowContext,
                              title: tr('Seu nome na meta'),
                              initial: m.displayName,
                              details: g.name,
                              from: itemRectOf(rowContext),
                            );
                            if (name != null &&
                                name != m.displayName &&
                                context.mounted) {
                              await runGuarded(
                                context,
                                () => repo.goalMembers.update(
                                  m.copyWith(displayName: name),
                                ),
                              );
                            }
                          },
                        ),
                      ),
                  ],
                ),
              if (!view.isJoint)
                Padding(
                  padding: const EdgeInsets.only(top: 4, bottom: 4),
                  child: Text(
                    tr(
                      'Para guardar junto com alguém, toque no código e mande para a pessoa. Ela entra em Metas > Entrar com código.',
                    ),
                    style: TextStyle(
                      color: c.text.withValues(alpha: 0.7),
                      fontSize: 12,
                      height: 1.4,
                    ),
                  ),
                ),
              const SizedBox(height: 16),
              Text(tr('Histórico'), style: title),
              const SizedBox(height: 6),
              if (view.contributions.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    tr('Nenhum valor guardado ainda.'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: c.text.withValues(alpha: 0.7),
                      fontSize: 13,
                    ),
                  ),
                ),
              for (final entry in view.contributions)
                _ContributionRow(
                  key: ValueKey(entry.id),
                  entry: entry,
                  who: entry.userId == userId
                      ? tr('Você')
                      : _personName(view, entry.userId, userId),
                  mine: entry.userId == userId,
                  goal: g,
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: PillButton(
                label: tr('Guardar dinheiro'),
                icon: SpendleIcons.addMoney,
                onPressed: () => addContribution(context, ref, g),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: PillButton(
                label: tr('Retirar'),
                primary: false,
                onPressed: () =>
                    addContribution(context, ref, g, withdrawal: true),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            if (me != null)
              Expanded(
                child: PillButton(
                  label: tr('Sair da meta'),
                  primary: false,
                  height: 36,
                  onPressed: () async {
                    if (!await _confirmLeaveGoal(context, view) ||
                        !context.mounted) {
                      return;
                    }
                    final nav = Navigator.of(context);
                    await runGuarded(context, () async {
                      await repo.goalActions.leave(g.id);
                      refreshGoals(ref);
                      nav.pop();
                    });
                  },
                ),
              ),
            if (g.createdBy == userId) ...[
              const SizedBox(width: 12),
              Expanded(
                child: PillButton(
                  label: tr('Excluir meta'),
                  primary: false,
                  height: 36,
                  background: SpendleColors.danger,
                  foreground: Colors.white,
                  onPressed: () async {
                    if (!await _confirmDeleteGoal(context, view) ||
                        !context.mounted) {
                      return;
                    }
                    final nav = Navigator.of(context);
                    await runGuarded(context, () async {
                      await repo.goals.delete(g.id);
                      refreshGoals(ref);
                      nav.pop();
                    });
                  },
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

class _InviteChip extends StatelessWidget {
  const _InviteChip({required this.code});

  final String code;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return Tooltip(
      message: tr('Copiar código de convite'),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () {
          Clipboard.setData(ClipboardData(text: code));
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
            SnackBar(
              content: Text(
                tr('Código {0} copiado. Envie para quem vai guardar junto.', [
                  code,
                ]),
              ),
            ),
          );
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: c.accent,
            borderRadius: BorderRadius.circular(14),
            border: c.edgeBorder(c.accent),
          ),
          child: Text(
            tr('Código {0}', [code]),
            style: TextStyle(
              color: c.onAccent,
              fontWeight: FontWeight.bold,
              fontSize: 12,
              letterSpacing: 0.6,
            ),
          ),
        ),
      ),
    );
  }
}

class _ContributionRow extends ConsumerWidget {
  const _ContributionRow({
    super.key,
    required this.entry,
    required this.who,
    required this.mine,
    required this.goal,
  });

  final GoalContribution entry;
  final String who;
  final bool mine;
  final Goal goal;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = SpendleColors.of(context);
    final repo = ref.read(repositoryProvider);
    final amount = formatCents(entry.amountCents.abs());
    final details = [
      formatBrDate(entry.date),
      who,
      if (entry.note.trim().isNotEmpty) entry.note.trim(),
    ].join(' · ');
    return RowCard(
      height: 48,
      children: [
        Expanded(
          child: Text(
            details,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: c.text, fontSize: 13),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          entry.isWithdrawal ? '− $amount' : '+ $amount',
          style: TextStyle(
            color: entry.isWithdrawal ? SpendleColors.danger : c.text,
            fontWeight: FontWeight.bold,
            fontSize: 14,
          ),
        ),
        if (mine) ...[
          GhostIconButton(
            icon: SpendleIcons.pencil,
            tooltip: tr('Editar'),
            size: 28,
            onPressed: () async {
              final result = await showSpendleDialog<GoalContribution>(
                context,
                builder: (_) => _ContributionForm(
                  goal: goal,
                  userId: entry.userId,
                  current: entry,
                ),
              );
              if (result != null && context.mounted) {
                await runGuarded(
                  context,
                  () => repo.goalContributions.upsert(result),
                );
              }
            },
          ),
          GhostIconButton(
            icon: SpendleIcons.trash,
            tooltip: tr('Excluir'),
            size: 28,
            onPressed: () async {
              if (await confirmDelete(
                    context,
                    tr('{0} de {1}', [amount, formatBrDate(entry.date)]),
                  ) &&
                  context.mounted) {
                await runGuarded(
                  context,
                  () => repo.goalContributions.delete(entry.id),
                );
              }
            },
          ),
        ],
      ],
    );
  }
}

Future<bool> _confirmLeaveGoal(BuildContext context, GoalView view) async {
  final alone = !view.isJoint;
  final result = await showSpendleDialog<bool>(
    context,
    builder: (ctx) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DialogLabel(tr('Sair da meta "{0}"?', [view.goal.name])),
        Text(
          alone
              ? tr(
                  'Você é a única pessoa na meta, então ela e o histórico serão apagados.',
                )
              : tr(
                  'O que você guardou continua contando na meta para os outros participantes. Para voltar, você vai precisar do código.',
                ),
          textAlign: TextAlign.center,
          style: TextStyle(color: SpendleColors.of(ctx).muted, fontSize: 12),
        ),
        DialogActions(
          okLabel: tr('Sair'),
          danger: true,
          onOk: () => Navigator.of(ctx).pop(true),
        ),
      ],
    ),
  );
  return result ?? false;
}

Future<bool> _confirmDeleteGoal(BuildContext context, GoalView view) async {
  final result = await showSpendleDialog<bool>(
    context,
    builder: (ctx) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DialogLabel(tr('Excluir a meta "{0}"?', [view.goal.name])),
        Text(
          view.isJoint
              ? tr(
                  'A meta e todo o histórico somem para todos os participantes. Isso não pode ser desfeito.',
                )
              : tr(
                  'A meta e todo o histórico serão apagados. Isso não pode ser desfeito.',
                ),
          textAlign: TextAlign.center,
          style: TextStyle(color: SpendleColors.of(ctx).muted, fontSize: 12),
        ),
        DialogActions(
          okLabel: tr('Excluir'),
          danger: true,
          onOk: () => Navigator.of(ctx).pop(true),
        ),
      ],
    ),
  );
  return result ?? false;
}

// ---------------------------------------------------------------------------
// Formulários
// ---------------------------------------------------------------------------

typedef _GoalFormResult = ({
  String name,
  int targetCents,
  YearMonth? targetMonth,
});

class _GoalForm extends StatefulWidget {
  const _GoalForm({this.current});

  final Goal? current;

  @override
  State<_GoalForm> createState() => _GoalFormState();
}

class _GoalFormState extends State<_GoalForm> {
  late final _name = TextEditingController(text: widget.current?.name ?? '');
  late final _target = TextEditingController(
    text: formatCents(widget.current?.targetCents ?? 0),
  );
  late final _month = TextEditingController(
    text: widget.current?.targetMonth == null
        ? ''
        : formatMonthField(widget.current!.targetMonth!),
  );

  int get _cents => parseCents(_target.text);
  bool get _monthOk =>
      _month.text.trim().isEmpty || parseMonthField(_month.text) != null;
  bool get _valid => _cents > 0 && _monthOk;

  @override
  void dispose() {
    for (final c in [_name, _target, _month]) {
      c.dispose();
    }
    super.dispose();
  }

  void _ok() {
    if (!_valid) {
      setState(() {});
      return;
    }
    Navigator.of(context).pop((
      name: _name.text.trim().isEmpty ? tr('Meta') : _name.text.trim(),
      targetCents: _cents,
      targetMonth: _month.text.trim().isEmpty
          ? null
          : parseMonthField(_month.text),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    void changed(String _) => setState(() {});
    final String info;
    if (_cents <= 0) {
      info = tr('Informe quanto quer juntar');
    } else if (!_monthOk) {
      info = tr('Informe o mês no formato mm/aaaa, ou deixe em branco');
    } else {
      final m = parseMonthField(_month.text);
      final now = YearMonth.now();
      if (m == null) {
        info = tr('Sem prazo. Você pode definir um depois.');
      } else if (m.isBefore(now)) {
        info = tr('Esse mês já passou.');
      } else {
        final p = GoalProgress.compute(
          targetCents: _cents,
          movements: const [],
          targetMonth: m,
          today: now,
        );
        info = widget.current == null
            ? tr('Para chegar lá, guarde cerca de {0} por mês.', [
                formatCents(p.monthlyNeededCents ?? 0),
              ])
            : '';
      }
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DialogLabel(
          widget.current == null ? tr('Nova meta') : tr('Editar meta'),
        ),
        const SizedBox(height: 8),
        DialogLabel(tr('Nome (ex.: Apartamento, Viagem):'), size: 14),
        PillTextField(
          controller: _name,
          autofocus: widget.current == null,
          hint: tr('Apartamento'),
          onChanged: changed,
        ),
        const SizedBox(height: 14),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              flex: 3,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DialogLabel(tr('Quanto quer juntar:'), size: 14),
                  PillTextField(
                    controller: _target,
                    error: _cents <= 0,
                    keyboardType: TextInputType.number,
                    inputFormatters: [MoneyInputFormatter()],
                    onChanged: changed,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DialogLabel(tr('Até (opcional):'), size: 14),
                  PillTextField(
                    controller: _month,
                    hint: 'mm/aaaa',
                    error: !_monthOk,
                    keyboardType: TextInputType.number,
                    inputFormatters: [MonthInputFormatter()],
                    onChanged: changed,
                  ),
                ],
              ),
            ),
          ],
        ),
        if (info.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(
            info,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: _valid ? c.text : SpendleColors.danger,
              fontSize: 13,
              height: 1.5,
            ),
          ),
        ],
        DialogActions(
          onOk: _ok,
          okEnabled: _valid,
          okLabel: widget.current == null ? tr('Criar') : 'OK',
        ),
      ],
    );
  }
}

class _ContributionForm extends StatefulWidget {
  const _ContributionForm({
    required this.goal,
    required this.userId,
    this.current,
    this.withdrawal = false,
  });

  final Goal goal;
  final String userId;
  final GoalContribution? current;
  final bool withdrawal;

  @override
  State<_ContributionForm> createState() => _ContributionFormState();
}

class _ContributionFormState extends State<_ContributionForm> {
  late final GoalContribution? _c = widget.current;
  late bool _withdrawal = _c?.isWithdrawal ?? widget.withdrawal;
  late final _value = TextEditingController(
    text: formatCents(_c?.amountCents.abs() ?? 0),
  );
  late final _date = TextEditingController(
    text: formatBrDate(_c?.date ?? DateTime.now()),
  );
  late final _note = TextEditingController(text: _c?.note ?? '');

  int get _cents => parseCents(_value.text);
  DateTime? get _when => parseBrDate(_date.text);
  bool get _valid => _cents > 0 && _when != null;

  @override
  void dispose() {
    for (final c in [_value, _date, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  void _ok() {
    if (!_valid) {
      setState(() {});
      return;
    }
    final amount = _withdrawal ? -_cents : _cents;
    final base =
        _c ??
        GoalContribution(
          id: newId(),
          goalId: widget.goal.id,
          userId: widget.userId,
          amountCents: amount,
          date: _when!,
        );
    Navigator.of(context).pop(
      base.copyWith(amountCents: amount, date: _when, note: _note.text.trim()),
    );
  }

  @override
  Widget build(BuildContext context) {
    void changed(String _) => setState(() {});
    final name = widget.goal.name;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DialogLabel(
          _c != null
              ? tr('Editar valor')
              : (_withdrawal
                    ? tr('Retirar de {0}', [name])
                    : tr('Guardar em {0}', [name])),
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            Expanded(
              child: PillButton(
                label: tr('Guardei'),
                primary: !_withdrawal,
                height: 36,
                onPressed: () => setState(() => _withdrawal = false),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: PillButton(
                label: tr('Tirei'),
                primary: _withdrawal,
                height: 36,
                onPressed: () => setState(() => _withdrawal = true),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              flex: 3,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DialogLabel(tr('Valor:'), size: 14),
                  PillTextField(
                    controller: _value,
                    autofocus: _c == null,
                    error: _cents <= 0,
                    keyboardType: TextInputType.number,
                    inputFormatters: [MoneyInputFormatter()],
                    onChanged: changed,
                    onSubmitted: (_) => _ok(),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 3,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DialogLabel(tr('Data:'), size: 14),
                  PillTextField(
                    controller: _date,
                    hint: 'dd/mm/aaaa',
                    error: _when == null,
                    keyboardType: TextInputType.number,
                    inputFormatters: [DateInputFormatter()],
                    onChanged: changed,
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        DialogLabel(tr('Observação (opcional):'), size: 14),
        PillTextField(
          controller: _note,
          hint: tr('Ex.: 13º salário'),
          onChanged: changed,
        ),
        DialogActions(onOk: _ok, okEnabled: _valid),
      ],
    );
  }
}
