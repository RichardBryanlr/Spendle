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
import '../settings/people_names.dart';
import '../tutorial/tutorial.dart';
import '../financing/financing_screen.dart'
    show MonthInputFormatter, formatMonthField, parseMonthField;

/// "Metas": guardar dinheiro aos poucos para um objetivo (apartamento,
/// viagem). Uma meta pode ser só sua ou conjunta: quem entra com o código de
/// convite guarda junto, e cada um vê quanto já foi juntado e quanto cada
/// pessoa colocou. A reserva de emergência tem a tela dela
/// (EmergencyFundScreen), fora daqui.
class GoalsScreen extends ConsumerWidget {
  const GoalsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = SpendleColors.of(context);
    final views = ref.watch(goalViewsProvider);
    final unavailable = ref.watch(goalsUnavailableProvider);
    final userId = ref.watch(userIdProvider);
    // Metas ligadas a umas férias: a reserva da volta.
    final releases =
        ref.watch(spendleDataProvider).value?.reserveReleases ??
        const <String, YearMonth>{};

    return SecondaryScreen(
      title: tr('Metas'),
      center: const SizedBox.shrink(),
      body: AsyncBody(
        value: views,
        builder: (items) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TipBubble.single(SpendleTip.goals),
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
                              'Crie uma meta, como um apartamento ou uma viagem, e registre cada valor que guardar. Para guardar com alguém, mesmo sem morar junto, mande o código da meta: a pessoa vê só a meta, não as suas despesas.',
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
                            reserveMonth: releases[v.goal.id],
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
      displayName: await myDefaultName(ref),
    );
    refreshGoals(ref);
  });
  if (id == null || !context.mounted) return;
  if (result.together) {
    // Já mostra o código para mandar à outra pessoa. Se a meta ainda não
    // chegou (internet lenta), o convite continua na tela da meta.
    final goal = await _findGoal(ref, id!);
    if (goal != null && context.mounted) await _invite(context, goal);
    if (!context.mounted) return;
  }
  await pushScreen(context, GoalDetailScreen(goalId: id!));
}

Future<Goal?> _findGoal(WidgetRef ref, String id) async {
  try {
    final list = await ref
        .read(repositoryProvider)
        .goals
        .watchAll()
        .firstWhere((l) => l.any((g) => g.id == id))
        .timeout(const Duration(seconds: 5));
    return list.firstWhere((g) => g.id == id);
  } catch (_) {
    return null;
  }
}

/// Entra na meta de outra pessoa pelo código de convite.
Future<void> joinGoal(BuildContext context, WidgetRef ref) async {
  final code = await showTextDialog(
    context,
    title: tr('Código da meta:'),
    details: tr(
      'Vocês passam a ver esta meta e o que cada um guarda nela. As despesas de cada um continuam separadas.',
    ),
    hint: tr('Ex.: K7MQ2XRP4D'),
    okLabel: tr('Entrar'),
    upperCase: true,
  );
  if (code == null || code.isEmpty || !context.mounted) return;
  final repo = ref.read(repositoryProvider);
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    final id = await repo.goalActions.join(code, await myDefaultName(ref));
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
  final result = await showSpendleDialog<_ContributionResult>(
    context,
    builder: (_) => _ContributionForm(
      goal: goal,
      userId: ref.read(userIdProvider),
      withdrawal: withdrawal,
    ),
  );
  final entry = result?.entry;
  if (entry == null || !context.mounted) return;
  await runGuarded(
    context,
    () => ref.read(repositoryProvider).goalContributions.upsert(entry),
  );
}

// ---------------------------------------------------------------------------
// Cartão da meta na lista: só o essencial. O resto fica na tela da meta.
// ---------------------------------------------------------------------------

class GoalCard extends StatelessWidget {
  const GoalCard({
    super.key,
    required this.view,
    required this.userId,
    required this.onOpen,
    this.reserveMonth,
  });

  final GoalView view;
  final String userId;
  final VoidCallback onOpen;

  /// Mês da volta das férias, quando a meta é a reserva delas.
  final YearMonth? reserveMonth;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final g = view.goal;
    final p = view.progress;
    final muted = TextStyle(color: c.text.withValues(alpha: 0.7), fontSize: 13);

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Material(
        color: c.window.withValues(
          alpha: c.brightness == Brightness.dark ? 0.45 : 0.6,
        ),
        borderRadius: BorderRadius.circular(22),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onOpen,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            g.name.isEmpty ? tr('Meta') : g.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: c.text,
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(_whoText(view, userId), style: muted),
                          if (reserveMonth case final m?)
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Text(
                                tr(
                                  'Reserva da volta das férias · entra em {0}',
                                  [m.longLabel()],
                                ),
                                key: const ValueKey('meta-reserva-ferias'),
                                style: muted.copyWith(
                                  color: c.labelColor,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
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
                const SizedBox(height: 14),
                GoalProgressBar(progress: p, height: 10),
                const SizedBox(height: 10),
                _SavedOfTarget(view: view, size: 15),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "Com Ana" ou "Só sua".
String _whoText(GoalView view, String userId) {
  final others = view.members.where((m) => m.userId != userId).toList();
  if (others.isEmpty) return tr('Só sua');
  return tr('Com {0}', [
    others
        .map((m) {
          final name = view.nameOf(m.userId);
          return name.isEmpty ? tr('Sem nome') : name;
        })
        .join(', '),
  ]);
}

/// "R$ 49.500,00 de R$ 300.000,00"
class _SavedOfTarget extends StatelessWidget {
  const _SavedOfTarget({required this.view, this.size = 15});

  final GoalView view;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: formatCents(view.progress.savedCents),
            style: TextStyle(
              color: c.text,
              fontWeight: FontWeight.bold,
              fontSize: size,
            ),
          ),
          TextSpan(
            text: tr(' de {0}', [formatCents(view.goal.targetCents)]),
            style: TextStyle(
              color: c.text.withValues(alpha: 0.7),
              fontSize: size - 2,
            ),
          ),
        ],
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

// ---------------------------------------------------------------------------
// Tela de uma meta: o total em destaque, quem guardou quanto e os últimos
// valores. Retirar, convidar, editar, sair e excluir ficam no menu.
// ---------------------------------------------------------------------------

class GoalDetailScreen extends ConsumerWidget {
  const GoalDetailScreen({super.key, required this.goalId});

  final String goalId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final views = ref.watch(goalViewsProvider);
    final userId = ref.watch(userIdProvider);
    final view = views.value?.where((v) => v.goal.id == goalId).firstOrNull;

    return SecondaryScreen(
      title: view?.goal.name ?? tr('Meta'),
      center: const SizedBox.shrink(),
      trailing: [
        if (view != null)
          GhostIconButton(
            icon: SpendleIcons.gear,
            tooltip: tr('Mais opções'),
            onPressed: () => _showGoalMenu(context, ref, view, userId),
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

Future<void> _showGoalMenu(
  BuildContext context,
  WidgetRef ref,
  GoalView view,
  String userId,
) {
  final g = view.goal;
  final repo = ref.read(repositoryProvider);
  final nav = Navigator.of(context);
  return showPillMenu(
    context,
    items: [
      (
        tr('Retirar dinheiro'),
        null,
        () => addContribution(context, ref, g, withdrawal: true),
      ),
      (tr('Convidar alguém'), SpendleIcons.people, () => _invite(context, g)),
      // Só quem criou a meta troca o código e tira alguém (o banco confere).
      if (g.createdBy == userId)
        (
          tr('Trocar código de convite'),
          SpendleIcons.key,
          () async {
            final ok = await confirmAction(
              context,
              title: tr('Trocar o código de "{0}"?', [g.name]),
              details: tr(
                'O código atual deixa de valer. Quem já participa continua; para entrar alguém novo, mande o código novo.',
              ),
              okLabel: tr('Trocar código'),
            );
            if (!ok || !context.mounted) return;
            final messenger = ScaffoldMessenger.maybeOf(context);
            await runGuarded(context, () async {
              final code = await repo.goalActions.rotateCode(g.id);
              refreshGoals(ref);
              messenger?.showSnackBar(
                SnackBar(content: Text(tr('Código novo: {0}', [code]))),
              );
            });
          },
        ),
      if (g.createdBy == userId && view.members.any((m) => m.userId != userId))
        (
          tr('Tirar alguém da meta'),
          SpendleIcons.x,
          () => showPillMenu(
            context,
            items: [
              for (final m in view.members.where((m) => m.userId != userId))
                (
                  view.nameOf(m.userId).isEmpty
                      ? tr('Sem nome')
                      : view.nameOf(m.userId),
                  SpendleIcons.user,
                  () async {
                    final who = view.nameOf(m.userId).isEmpty
                        ? tr('Sem nome')
                        : view.nameOf(m.userId);
                    final ok = await confirmAction(
                      context,
                      title: tr('Tirar {0} da meta?', [who]),
                      details: tr(
                        'O que a pessoa guardou continua na meta. Se ela tiver o código, consegue entrar de novo; troque o código se não quiser isso.',
                      ),
                      okLabel: tr('Tirar'),
                    );
                    if (!ok || !context.mounted) return;
                    await runGuarded(context, () async {
                      await repo.goalActions.removeMember(g.id, m.userId);
                      refreshGoals(ref);
                    });
                  },
                ),
            ],
          ),
        ),
      (
        tr('Editar meta'),
        SpendleIcons.pencil,
        () async {
          final r = await showSpendleDialog<_GoalFormResult>(
            context,
            width: 440,
            builder: (_) => _GoalForm(current: g),
          );
          if (r == null || !context.mounted) return;
          await runGuarded(
            context,
            () => repo.goals.update(
              g.copyWith(
                name: r.name,
                targetCents: r.targetCents,
                targetMonth: r.targetMonth,
                clearTargetMonth: r.targetMonth == null,
              ),
            ),
          );
        },
      ),
      if (view.hasMember(userId))
        (
          tr('Sair da meta'),
          SpendleIcons.logout,
          () async {
            if (!await _confirmLeaveGoal(context, view) || !context.mounted) {
              return;
            }
            await runGuarded(context, () async {
              await repo.goalActions.leave(g.id);
              refreshGoals(ref);
              nav.pop();
            });
          },
        ),
      if (g.createdBy == userId)
        (
          tr('Excluir meta'),
          SpendleIcons.trash,
          () async {
            if (!await _confirmDeleteGoal(context, view) || !context.mounted) {
              return;
            }
            await runGuarded(context, () async {
              await repo.goals.delete(g.id);
              refreshGoals(ref);
              nav.pop();
            });
          },
        ),
    ],
  );
}

/// O que quem guarda junto vê (e o que não vê). Não precisa de casa: a meta
/// é separada das despesas.
String goalPrivacyText() => tr(
  'A pessoa vê só esta meta e quanto cada um guardou. Suas despesas, cartões e casas continuam só seus, e não precisa criar uma casa.',
);

/// Mostra o código da meta para mandar a quem vai guardar junto.
Future<void> _invite(BuildContext context, Goal goal) {
  return showSpendleDialog<void>(
    context,
    builder: (ctx) {
      final c = SpendleColors.of(ctx);
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DialogLabel(tr('Convidar alguém')),
          Text(
            goal.inviteCode,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: c.text,
              fontWeight: FontWeight.bold,
              fontSize: 30,
              letterSpacing: 4,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            tr(
              'Mande este código para a pessoa. Ela entra em Ajustes > Metas > Entrar com código e passa a guardar junto com você.',
            ),
            textAlign: TextAlign.center,
            style: TextStyle(color: c.muted, fontSize: 13, height: 1.45),
          ),
          const SizedBox(height: 8),
          Text(
            goalPrivacyText(),
            textAlign: TextAlign.center,
            style: TextStyle(color: c.muted, fontSize: 13, height: 1.45),
          ),
          const SizedBox(height: 16),
          PillButton(
            label: tr('Copiar código'),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: goal.inviteCode));
              Navigator.of(ctx).pop();
              ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                SnackBar(
                  content: Text(
                    tr(
                      'Código {0} copiado. Envie para quem vai guardar junto.',
                      [goal.inviteCode],
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 10),
          PillButton(
            label: tr('Fechar'),
            primary: false,
            onPressed: () => Navigator.of(ctx).pop(),
          ),
        ],
      );
    },
  );
}

class _GoalDetailBody extends ConsumerStatefulWidget {
  const _GoalDetailBody({required this.view, required this.userId});

  final GoalView view;
  final String userId;

  @override
  ConsumerState<_GoalDetailBody> createState() => _GoalDetailBodyState();
}

class _GoalDetailBodyState extends ConsumerState<_GoalDetailBody> {
  /// Quantos valores aparecem antes de "Ver todos".
  static const _recent = 3;
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final view = widget.view;
    final userId = widget.userId;
    final g = view.goal;
    final p = view.progress;
    final muted = TextStyle(
      color: c.text.withValues(alpha: 0.7),
      fontSize: 13,
      height: 1.4,
    );
    final section = TextStyle(
      color: c.text,
      fontWeight: FontWeight.bold,
      fontSize: 14,
    );
    final entries = _all
        ? view.contributions
        : view.contributions.take(_recent).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.only(bottom: 12),
            children: [
              const SizedBox(height: 4),
              Text(
                _whoText(view, userId),
                textAlign: TextAlign.center,
                style: muted,
              ),
              const SizedBox(height: 6),
              Text(
                formatCents(p.savedCents),
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: c.text,
                  fontWeight: FontWeight.bold,
                  fontSize: 30,
                ),
              ),
              Text(
                p.reached
                    ? tr('de {0} · alcançada', [formatCents(g.targetCents)])
                    : tr('de {0} · {1}%', [
                        formatCents(g.targetCents),
                        p.percent,
                      ]),
                textAlign: TextAlign.center,
                style: muted.copyWith(fontSize: 14),
              ),
              const SizedBox(height: 14),
              GoalProgressBar(progress: p),
              const SizedBox(height: 10),
              Text(
                goalPlanText(view),
                textAlign: TextAlign.center,
                style: muted,
              ),
              if (ref.watch(spendleDataProvider).value?.reserveReleases[g.id]
                  case final m?) ...[
                const SizedBox(height: 10),
                Text(
                  tr(
                    'Esta é a reserva da volta das férias. O que você guardar aqui antes de {0} entra sozinho no Saldo de {0}. Retirar daqui a partir de {0} não muda o Saldo.',
                    [m.longLabel()],
                  ),
                  key: const ValueKey('detalhe-reserva-ferias'),
                  textAlign: TextAlign.center,
                  style: muted.copyWith(color: c.labelColor),
                ),
              ],
              const SizedBox(height: 28),
              if (view.isJoint) ...[
                Text(tr('Quanto cada um guardou'), style: section),
                const SizedBox(height: 4),
                for (final s in p.shares)
                  _PlainRow(
                    left: _personName(view, s.userId, userId),
                    right: formatCents(s.savedCents),
                    onTap: s.userId == userId
                        ? () => _rename(context, view, s.userId)
                        : view.hasMember(s.userId)
                        ? () => editNickname(
                            context,
                            ref,
                            contactId: s.userId,
                            ownName: view.ownNameOf(s.userId),
                          )
                        : null,
                  ),
                const SizedBox(height: 8),
                Text(
                  tr(
                    'Toque no nome de alguém para dar um apelido que só você vê.',
                  ),
                  style: muted.copyWith(fontSize: 12),
                ),
                const SizedBox(height: 24),
              ] else ...[
                Center(
                  child: TextButton(
                    onPressed: () => _invite(context, g),
                    child: Text(
                      tr('Guardar junto com alguém'),
                      style: TextStyle(
                        color: c.strong,
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
              ],
              Text(tr('Últimos valores'), style: section),
              const SizedBox(height: 4),
              if (view.contributions.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(tr('Nenhum valor guardado ainda.'), style: muted),
                ),
              for (final e in entries)
                _PlainRow(
                  key: ValueKey(e.id),
                  left: [
                    if (view.isJoint)
                      e.userId == userId
                          ? tr('Você')
                          : _personName(view, e.userId, userId),
                    if (e.note.trim().isNotEmpty) e.note.trim(),
                  ].join(' · '),
                  sub: formatBrDate(e.date),
                  right: e.isWithdrawal
                      ? '− ${formatCents(-e.amountCents)}'
                      : '+ ${formatCents(e.amountCents)}',
                  rightColor: e.isWithdrawal ? SpendleColors.danger : null,
                  onTap: e.userId != userId
                      ? null
                      : () => _editEntry(context, ref, g, e),
                ),
              if (view.contributions.length > _recent)
                Center(
                  child: TextButton(
                    onPressed: () => setState(() => _all = !_all),
                    child: Text(
                      _all
                          ? tr('Mostrar menos')
                          : tr('Ver todos ({0})', [view.contributions.length]),
                      style: TextStyle(color: c.strong, fontSize: 13),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        PillButton(
          label: tr('Guardar dinheiro'),
          icon: SpendleIcons.addMoney,
          onPressed: () => addContribution(context, ref, g),
        ),
      ],
    );
  }

  Future<void> _rename(BuildContext context, GoalView view, String me) async {
    final m = view.members.where((m) => m.userId == me).firstOrNull;
    if (m == null) return;
    final name = await showTextDialog(
      context,
      title: tr('Seu nome na meta'),
      initial: m.displayName,
    );
    if (name == null || name.isEmpty || name == m.displayName) return;
    if (!context.mounted) return;
    await runGuarded(
      context,
      () => ref
          .read(repositoryProvider)
          .goalMembers
          .update(m.copyWith(displayName: name)),
    );
  }
}

Future<void> _editEntry(
  BuildContext context,
  WidgetRef ref,
  Goal goal,
  GoalContribution entry,
) async {
  final repo = ref.read(repositoryProvider);
  final result = await showSpendleDialog<_ContributionResult>(
    context,
    builder: (_) =>
        _ContributionForm(goal: goal, userId: entry.userId, current: entry),
  );
  if (result == null || !context.mounted) return;
  if (result.delete) {
    await runGuarded(context, () => repo.goalContributions.delete(entry.id));
  } else if (result.entry != null) {
    await runGuarded(
      context,
      () => repo.goalContributions.upsert(result.entry!),
    );
  }
}

/// Linha simples, sem moldura: texto à esquerda e valor à direita.
class _PlainRow extends StatelessWidget {
  const _PlainRow({
    super.key,
    required this.left,
    required this.right,
    this.sub,
    this.rightColor,
    this.onTap,
  });

  final String left;
  final String? sub;
  final String right;
  final Color? rightColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 2),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: c.text.withValues(alpha: 0.08)),
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (sub != null)
                    Text(
                      sub!,
                      style: TextStyle(
                        color: c.text.withValues(alpha: 0.6),
                        fontSize: 12,
                      ),
                    ),
                  if (left.isNotEmpty)
                    Text(
                      left,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: c.text, fontSize: 14),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Text(
              right,
              style: TextStyle(
                color: rightColor ?? c.text,
                fontWeight: FontWeight.bold,
                fontSize: 14,
              ),
            ),
          ],
        ),
      ),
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

  /// Na meta nova: "Com outra pessoa" (mostra o código logo depois).
  bool together,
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

  /// 0 = só minha, 1 = com outra pessoa.
  int _who = 0;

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
      together: widget.current == null && _who == 1,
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
        if (widget.current == null) ...[
          const SizedBox(height: 14),
          DialogLabel(tr('Quem vai guardar:'), size: 14),
          PillTabs(
            labels: [tr('Só eu'), tr('Com outra pessoa')],
            index: _who,
            onChanged: (i) => setState(() => _who = i),
          ),
          if (_who == 1) ...[
            const SizedBox(height: 8),
            Text(
              tr(
                'Depois de criar, você recebe um código para mandar à pessoa. Ela vê só esta meta, não as suas despesas.',
              ),
              textAlign: TextAlign.center,
              style: TextStyle(color: c.muted, fontSize: 12, height: 1.45),
            ),
          ],
        ],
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

/// O que o formulário de valor devolve: o valor salvo ou o pedido de apagar.
typedef _ContributionResult = ({GoalContribution? entry, bool delete});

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
  late final bool _withdrawal = _c?.isWithdrawal ?? widget.withdrawal;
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
    final _ContributionResult result = (
      entry: base.copyWith(
        amountCents: amount,
        date: _when,
        note: _note.text.trim(),
      ),
      delete: false,
    );
    Navigator.of(context).pop(result);
  }

  Future<void> _delete() async {
    final ok = await confirmDelete(context, formatCents(_c!.amountCents.abs()));
    if (!ok || !mounted) return;
    final _ContributionResult result = (entry: null, delete: true);
    Navigator.of(context).pop(result);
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
        if (_c != null) ...[
          const SizedBox(height: 10),
          Center(
            child: TextButton(
              onPressed: _delete,
              child: Text(
                tr('Apagar este valor'),
                style: const TextStyle(
                  color: SpendleColors.danger,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
        ],
        DialogActions(onOk: _ok, okEnabled: _valid),
      ],
    );
  }
}
