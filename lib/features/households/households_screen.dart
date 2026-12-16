import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/household_split.dart';
import '../../core/money.dart';
import '../../data/models/models.dart';
import '../../state/providers.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/glass.dart';
import '../../ui/widgets/secondary_screen.dart';
import '../../ui/widgets/spendle_widgets.dart';
import '../auth/auth.dart';
import '../goals/goals_screen.dart';
import '../tutorial/tutorial.dart';
import '../../core/i18n.dart';
import '../../data/friendly_error.dart';

/// Casas compartilhadas: cada pessoa continua com as próprias finanças e,
/// além disso, participa de casas cujas despesas todos os membros veem e
/// editam. Entra-se numa casa com o código de convite.
class HouseholdsScreen extends ConsumerWidget {
  const HouseholdsScreen({super.key});

  String _defaultName(WidgetRef ref) {
    final email = ref.read(authServiceProvider)?.currentEmail ?? '';
    final name = email.split('@').first;
    return name.isEmpty ? tr('Eu') : name[0].toUpperCase() + name.substring(1);
  }

  Future<void> _create(BuildContext context, WidgetRef ref) async {
    final name = await showTextDialog(
      context,
      title: tr('Nome da casa:'),
      hint: tr('Ex.: Apê, Casa da praia'),
      okLabel: tr('Criar'),
    );
    if (name == null || name.isEmpty || !context.mounted) return;
    final repo = ref.read(repositoryProvider);
    await runGuarded(context, () async {
      final id = await repo.householdActions.create(name, _defaultName(ref));
      ref.read(selectedSpaceProvider.notifier).select(id);
    });
  }

  Future<void> _join(BuildContext context, WidgetRef ref) async {
    final code = await showTextDialog(
      context,
      title: tr('Código de convite:'),
      hint: tr('Ex.: K7MQ2XRP4D'),
      okLabel: tr('Entrar'),
      upperCase: true,
    );
    if (code == null || code.isEmpty || !context.mounted) return;
    final repo = ref.read(repositoryProvider);
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final id = await repo.householdActions.join(code, _defaultName(ref));
      ref.read(selectedSpaceProvider.notifier).select(id);
      messenger?.showSnackBar(
        SnackBar(content: Text(tr('Você entrou na casa!'))),
      );
    } catch (e) {
      messenger?.showSnackBar(SnackBar(content: Text(friendlyError(e))));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(spendleDataProvider);
    final month = ref.watch(selectedMonthProvider);
    return SecondaryScreen(
      title: tr('Casas compartilhadas'),
      body: AsyncBody(
        value: data,
        builder: (d) {
          final mine = d.households
              .where((h) => d.membersOf(h.id).any((m) => m.userId == d.userId))
              .toList();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TipBubble.single(SpendleTip.households),
              Expanded(
                child: mine.isEmpty
                    ? const _EmptyHouses()
                    : ListView(
                        padding: const EdgeInsets.only(bottom: 12),
                        children: [
                          for (final h in mine)
                            _HouseCard(
                              key: ValueKey(h.id),
                              house: h,
                              members: d.membersOf(h.id),
                              split: d.splitOf(h, month),
                              userId: d.userId,
                              monthLabel: month.longLabel(),
                            ),
                        ],
                      ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: PillButton(
                      label: tr('Criar casa'),
                      icon: SpendleIcons.house,
                      onPressed: () => _create(context, ref),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: PillButton(
                      label: tr('Entrar com código'),
                      primary: false,
                      onPressed: () => _join(context, ref),
                    ),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _EmptyHouses extends StatelessWidget {
  const _EmptyHouses();

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SpendleIllustration(SpendleArt.houses, height: 120),
            const SizedBox(height: 14),
            Text(
              tr('Divida as despesas da casa'),
              style: TextStyle(
                color: c.text,
                fontWeight: FontWeight.bold,
                fontSize: 16,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              tr(
                'Crie uma casa e mande o código para quem mora com você. Todos veem e editam as mesmas despesas, e o Spendle calcula a parte de cada um. Suas finanças pessoais continuam só suas.',
              ),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: c.text.withValues(alpha: 0.75),
                fontSize: 13,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 14),
            // Casal que não mora junto não precisa de casa para guardar
            // junto: a meta conjunta não mostra as despesas de ninguém.
            Text(
              tr(
                'Não moram juntos? Para guardar para uma viagem ou um carro, crie uma meta conjunta. Cada um continua com as próprias despesas.',
              ),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: c.text.withValues(alpha: 0.75),
                fontSize: 13,
                height: 1.45,
              ),
            ),
            TextButton(
              onPressed: () => pushScreen(context, const GoalsScreen()),
              child: Text(
                tr('Abrir metas'),
                style: TextStyle(color: c.strong, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HouseCard extends ConsumerWidget {
  const _HouseCard({
    super.key,
    required this.house,
    required this.members,
    required this.split,
    required this.userId,
    required this.monthLabel,
  });

  final Household house;
  final List<HouseholdMember> members;
  final HouseholdSplit split;
  final String userId;
  final String monthLabel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = SpendleColors.of(context);
    final repo = ref.read(repositoryProvider);
    final me = members.where((m) => m.userId == userId).firstOrNull;
    // Só quem criou a casa troca o código e tira alguém (o banco confere).
    final isOwner = house.createdBy != null && house.createdBy == userId;
    final sorted = [...members]
      ..sort((a, b) => a.userId == userId ? -1 : (b.userId == userId ? 1 : 0));

    Future<void> saveHouse(Household h) =>
        runGuarded(context, () => repo.households.update(h));
    Future<void> saveMe(HouseholdMember m) =>
        runGuarded(context, () => repo.members.update(m));

    final small = TextStyle(color: c.text.withValues(alpha: 0.7), fontSize: 12);

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Glass(
        radius: 22,
        color: c.area,
        opacity: 0.55,
        blur: 14,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  SpendleIcon(SpendleIcons.house, color: c.strong, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Builder(
                      builder: (nameContext) => InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () async {
                          final name = await showRenameFocus(
                            nameContext,
                            title: tr('Nome da casa'),
                            initial: house.name,
                            details: tr('Código {0}', [house.inviteCode]),
                            from: itemRectOf(nameContext),
                          );
                          if (name != null && name != house.name) {
                            await saveHouse(house.copyWith(name: name));
                          }
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Text(
                            house.name,
                            style: TextStyle(
                              color: c.text,
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Tooltip(
                    message: tr('Copiar código de convite'),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () {
                        Clipboard.setData(
                          ClipboardData(text: house.inviteCode),
                        );
                        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                          SnackBar(
                            content: Text(
                              tr(
                                'Código {0} copiado. Envie para quem vai entrar.',
                                [house.inviteCode],
                              ),
                            ),
                          ),
                        );
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: c.accent,
                          borderRadius: BorderRadius.circular(14),
                          border: c.edgeBorder(c.accent),
                        ),
                        child: Text(
                          tr('Código {0}', [house.inviteCode]),
                          style: TextStyle(
                            color: c.onAccent,
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                            letterSpacing: 0.6,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (isOwner)
                    GhostIconButton(
                      icon: SpendleIcons.key,
                      tooltip: tr('Trocar código de convite'),
                      size: 28,
                      onPressed: () async {
                        final ok = await confirmAction(
                          context,
                          title: tr('Trocar o código de "{0}"?', [house.name]),
                          details: tr(
                            'O código atual deixa de valer. Quem já está na casa continua; para entrar alguém novo, mande o código novo.',
                          ),
                          okLabel: tr('Trocar código'),
                        );
                        if (!ok || !context.mounted) return;
                        final messenger = ScaffoldMessenger.maybeOf(context);
                        await runGuarded(context, () async {
                          final code = await repo.householdActions.rotateCode(
                            house.id,
                          );
                          messenger?.showSnackBar(
                            SnackBar(
                              content: Text(tr('Código novo: {0}', [code])),
                            ),
                          );
                        });
                      },
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Text(tr('Como dividir:'), style: small),
              const SizedBox(height: 6),
              PillDropdown<SplitMode>(
                label: house.splitMode.label,
                items: [for (final m in SplitMode.values) (m, m.label)],
                onSelected: (m) => saveHouse(house.copyWith(splitMode: m)),
                isSelected: (m) => m == house.splitMode,
              ),
              const SizedBox(height: 6),
              Text(_modeHelp(house.splitMode), style: small),
              const SizedBox(height: 12),
              for (final m in sorted)
                RowCard(
                  children: [
                    Expanded(
                      child: Text(
                        m.userId == userId
                            ? tr('{0} (você)', [
                                m.displayName.isEmpty
                                    ? tr('Você')
                                    : m.displayName,
                              ])
                            : m.displayName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: c.text, fontSize: 14),
                      ),
                    ),
                    if (house.splitMode != SplitMode.equal)
                      Tooltip(
                        message: m.userId == userId
                            ? tr('Editar sua renda')
                            : tr('Renda informada'),
                        child: InkWell(
                          onTap: m.userId != userId
                              ? null
                              : () async {
                                  final v = await showMoneyDialog(
                                    context,
                                    title: tr('Sua renda para a divisão:'),
                                    cents: m.incomeCents,
                                  );
                                  if (v != null) {
                                    await saveMe(m.copyWith(incomeCents: v));
                                  }
                                },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            child: Text(
                              formatCents(m.incomeCents),
                              style: small,
                            ),
                          ),
                        ),
                      ),
                    const SizedBox(width: 6),
                    Text(
                      formatCents(split.shareOf(m.userId)),
                      style: TextStyle(
                        color: c.text,
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    ),
                    if (isOwner && m.userId != userId)
                      GhostIconButton(
                        icon: SpendleIcons.x,
                        tooltip: tr('Tirar da casa'),
                        size: 28,
                        onPressed: () async {
                          final who = m.displayName.isEmpty
                              ? tr('Sem nome')
                              : m.displayName;
                          final ok = await confirmAction(
                            context,
                            title: tr('Tirar {0} da casa?', [who]),
                            details: tr(
                              'A pessoa deixa de ver as despesas da casa. Se ela tiver o código, consegue entrar de novo; troque o código se não quiser isso.',
                            ),
                            okLabel: tr('Tirar'),
                          );
                          if (!ok || !context.mounted) return;
                          await runGuarded(
                            context,
                            () => repo.householdActions.removeMember(
                              house.id,
                              m.userId,
                            ),
                          );
                        },
                      ),
                    if (m.userId == userId)
                      Builder(
                        // O contexto de dentro da linha, para o item em foco
                        // sair dela.
                        builder: (rowContext) => GhostIconButton(
                          icon: SpendleIcons.pencil,
                          tooltip: tr('Seu nome na casa'),
                          size: 28,
                          onPressed: () async {
                            final name = await showRenameFocus(
                              rowContext,
                              title: tr('Seu nome na casa'),
                              initial: m.displayName,
                              details: house.name,
                              from: itemRectOf(rowContext),
                            );
                            if (name != null && name != m.displayName) {
                              await saveMe(m.copyWith(displayName: name));
                            }
                          },
                        ),
                      ),
                  ],
                ),
              const SizedBox(height: 4),
              Text(
                tr('Total da casa em {0}: {1}{2}', [
                  monthLabel,
                  formatCents(split.totalCents),
                  split.leisurePerPersonCents != null
                      ? tr('\nSobra para cada um (lazer): {0}', [
                          formatCents(split.leisurePerPersonCents!),
                        ])
                      : '',
                ]),
                style: small,
              ),
              if (house.splitMode != SplitMode.equal &&
                  me != null &&
                  me.incomeCents == 0)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    tr(
                      'Toque no valor ao lado do seu nome para informar sua renda.',
                    ),
                    style: TextStyle(
                      color: SpendleColors.warning,
                      fontSize: 12,
                    ),
                  ),
                ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: PillButton(
                      label: tr('Abrir'),
                      height: 36,
                      onPressed: () {
                        ref
                            .read(selectedSpaceProvider.notifier)
                            .select(house.id);
                        Navigator.of(context).pop();
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: PillButton(
                      label: tr('Sair da casa'),
                      primary: false,
                      height: 36,
                      onPressed: () async {
                        if (!await confirmLeave(context, house.name) ||
                            !context.mounted) {
                          return;
                        }
                        if (ref.read(selectedSpaceProvider) == house.id) {
                          ref.read(selectedSpaceProvider.notifier).select(null);
                        }
                        await runGuarded(
                          context,
                          () => repo.householdActions.leave(house.id),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _modeHelp(SplitMode mode) => switch (mode) {
    SplitMode.equal => tr('Cada um paga a mesma parte das despesas da casa.'),
    SplitMode.proportional => tr(
      'Quem ganha mais paga mais: a parte de cada um segue a proporção da renda informada.',
    ),
    SplitMode.pooled => tr(
      'Todos juntam a renda, pagam a casa e as faturas, e a sobra é dividida igualmente para o lazer.',
    ),
  };
}

Future<bool> confirmLeave(BuildContext context, String name) async {
  final result = await showSpendleDialog<bool>(
    context,
    builder: (ctx) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DialogLabel(tr('Sair da casa "{0}"?', [name])),
        Text(
          tr(
            'As despesas da casa continuam para os outros membros. Para voltar, você vai precisar do código de convite.',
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
