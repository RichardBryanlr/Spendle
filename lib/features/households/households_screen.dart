import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/household_split.dart';
import '../../core/money.dart';
import '../../core/year_month.dart';
import '../../data/models/models.dart';
import '../../data/repositories/household_actions.dart';
import '../../state/providers.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/glass.dart';
import '../../ui/widgets/secondary_screen.dart';
import '../../ui/widgets/spendle_widgets.dart';
import '../settings/people_names.dart';
import '../goals/goals_screen.dart';
import '../tutorial/tutorial.dart';
import 'house_sharing_screen.dart';
import '../../core/i18n.dart';
import '../../data/friendly_error.dart';

/// Casas compartilhadas: cada pessoa continua com as próprias finanças e,
/// além disso, participa de casas cujas despesas todos os membros veem e
/// editam. Entra-se numa casa com o código de convite.
class HouseholdsScreen extends ConsumerWidget {
  const HouseholdsScreen({super.key});

  Future<void> _create(BuildContext context, WidgetRef ref) async {
    final name = await showTextDialog(
      context,
      title: tr('Nome da casa:'),
      hint: tr('Ex.: Apê, Casa da praia'),
      okLabel: tr('Criar'),
    );
    if (name == null || name.isEmpty || !context.mounted) return;
    final repo = ref.read(repositoryProvider);
    // A casa não vira um perfil: o que for para ela aparece como bolha nas
    // listas pessoais.
    await runGuarded(context, () async {
      await repo.householdActions.create(name, await myDefaultName(ref));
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
      await repo.householdActions.join(code, await myDefaultName(ref));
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
    final nicknames = ref.watch(nicknamesProvider);
    // O apelido que você deu, senão o nome que a pessoa escolheu.
    String nameOf(HouseholdMember m) {
      final name = shownPersonName(nicknames, m.userId, m.displayName);
      return name.isEmpty ? tr('Sem nome') : name;
    }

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
                            : nameOf(m),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: c.text, fontSize: 14),
                      ),
                    ),
                    if (house.splitMode.usesIncome)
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
                                    // Ainda sem renda: sugere o salário
                                    // líquido de Ajustes.
                                    cents: m.incomeCents > 0
                                        ? m.incomeCents
                                        : ref
                                                  .read(settingsProvider)
                                                  .value
                                                  ?.salaryCents ??
                                              0,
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
                          final who = nameOf(m);
                          final ok = await confirmAction(
                            context,
                            title: tr('Tirar {0} da casa?', [who]),
                            details: tr(
                              'A pessoa deixa de ver as despesas da casa e leva uma cópia das parcelas e contas com fim que lançou e que ainda estão rolando. Se ela tiver o código, consegue entrar de novo; troque o código se não quiser isso.',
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
                    if (m.userId != userId)
                      GhostIconButton(
                        icon: SpendleIcons.pencil,
                        tooltip: tr('Dar um apelido'),
                        size: 28,
                        onPressed: () => editNickname(
                          context,
                          ref,
                          contactId: m.userId,
                          ownName: m.displayName,
                        ),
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
              if (house.splitMode.usesIncome &&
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
              PillButton(
                label: tr('Compartilhar com a casa'),
                icon: SpendleIcons.people,
                primary: false,
                height: 36,
                onPressed: () => pushScreen(
                  context,
                  HouseSharingScreen(householdId: house.id),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: PillButton(
                      label: tr('Sair da casa'),
                      primary: false,
                      height: 36,
                      onPressed: () async {
                        final data = ref.read(spendleDataProvider).value;
                        if (data == null) return;
                        final choices = await chooseLeaveHouse(
                          context,
                          house: house,
                          data: data,
                        );
                        if (choices == null || !context.mounted) return;
                        if (ref.read(selectedSpaceProvider) == house.id) {
                          ref.read(selectedSpaceProvider.notifier).select(null);
                        }
                        await runGuarded(context, () async {
                          await repo.householdActions.leave(
                            house.id,
                            choices: choices,
                          );
                          // As contas que a pessoa levou chegam como
                          // pessoais; as da casa ela não vê mais.
                          ref.invalidate(expensesProvider);
                          ref.invalidate(oneOffsProvider);
                        });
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
    SplitMode.none => tr(
      'Ninguém divide nada: cada um paga as contas que lançou na casa. A casa serve para ver e usar juntos os vales, as listas e as contas ligadas.',
    ),
    SplitMode.equal => tr('Cada um paga a mesma parte das despesas da casa.'),
    SplitMode.proportional => tr(
      'Quem ganha mais paga mais: a parte de cada um segue a proporção da renda informada.',
    ),
    SplitMode.pooled => tr(
      'Todos juntam a renda, pagam a casa e as faturas, e a sobra é dividida igualmente para o lazer.',
    ),
  };
}

/// Uma conta da casa na escolha de quem sai.
class _LeaveRow {
  _LeaveRow({
    required this.id,
    required this.name,
    required this.details,
    required this.mine,
    required this.choice,
  });

  final String id;
  final String name;
  final String details;
  final bool mine;
  LeaveChoice choice;
}

/// Pergunta se a pessoa quer mesmo sair e o que acontece com cada conta da
/// casa que ainda vai cair. Devolve as escolhas (pelo id da conta), ou null
/// se a pessoa desistiu.
///
/// Cada um fica com as próprias contas: as que a pessoa lançou ela pode
/// levar só para ela, levar uma cópia ou deixar na casa; as dos outros ela
/// só pode copiar, nunca tirar da casa.
Future<Map<String, LeaveChoice>?> chooseLeaveHouse(
  BuildContext context, {
  required Household house,
  required SpendleData data,
  YearMonth? now,
}) {
  final month = now ?? YearMonth.now();
  final myCards = {for (final c in data.cards) c.id};
  bool isMine(String? author) => author == null || author == data.userId;
  String who(String? author) =>
      data.memberName(house.id, author) ?? tr('outra pessoa');

  final rows = <_LeaveRow>[
    for (final e in data.expenses)
      if (e.householdId == house.id && householdExpenseStillRunning(e, month))
        _LeaveRow(
          id: e.id,
          name: e.name.isEmpty ? tr('Sem nome') : e.name,
          details: [
            e.lastMonth == null
                ? tr('{0} por mês, sem fim', [formatCents(e.amountCents)])
                : tr('{0} por mês, até {1}', [
                    formatCents(e.amountCents),
                    e.lastMonth!.longLabel(),
                  ]),
            if (!isMine(e.createdBy)) tr('lançada por {0}', [who(e.createdBy)]),
          ].join(' · '),
          mine: isMine(e.createdBy),
          choice: defaultLeaveChoice(
            mine: isMine(e.createdBy),
            onMyCard: e.cardId != null && myCards.contains(e.cardId),
            hasEnd: e.lastMonth != null,
          ),
        ),
    for (final o in data.oneOffs)
      if (o.householdId == house.id && !o.month.isBefore(month))
        _LeaveRow(
          id: o.id,
          name: o.name.isEmpty ? tr('Sem nome') : o.name,
          details: [
            tr('{0} em {1}', [formatCents(o.amountCents), o.month.longLabel()]),
            if (!isMine(o.createdBy)) tr('lançada por {0}', [who(o.createdBy)]),
          ].join(' · '),
          mine: isMine(o.createdBy),
          choice: defaultLeaveChoice(
            mine: isMine(o.createdBy),
            onMyCard: o.cardId != null && myCards.contains(o.cardId),
            hasEnd: true,
          ),
        ),
  ];
  final mine = rows.where((r) => r.mine).toList();
  final others = rows.where((r) => !r.mine).toList();

  return showSpendleDialog<Map<String, LeaveChoice>>(
    context,
    width: 460,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final c = SpendleColors.of(ctx);
        final small = TextStyle(color: c.muted, fontSize: 12, height: 1.4);

        Widget section(String title, List<_LeaveRow> list) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 12),
            FieldLabel(title),
            for (final r in list)
              Padding(
                key: ValueKey('leave-${r.id}'),
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            r.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: c.text, fontSize: 14),
                          ),
                          Text(r.details, style: small),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    PillDropdown<LeaveChoice>(
                      label: _choiceLabel(r.choice, mine: r.mine),
                      items: [
                        for (final choice
                            in r.mine
                                ? LeaveChoice.values
                                : const [LeaveChoice.both, LeaveChoice.house])
                          (choice, _choiceLabel(choice, mine: r.mine)),
                      ],
                      isSelected: (v) => v == r.choice,
                      onSelected: (v) => setState(() => r.choice = v),
                    ),
                  ],
                ),
              ),
          ],
        );

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DialogLabel(tr('Sair da casa "{0}"?', [house.name])),
            Text(
              rows.isEmpty
                  ? tr(
                      'Nenhuma conta da casa está rolando. O histórico fica com a casa. Para voltar, você vai precisar do código de convite.',
                    )
                  : tr(
                      'Escolha o que acontece com cada conta que ainda vai cair. O que você levar fica nas suas finanças pessoais; o que ficar na casa continua com quem fica.',
                    ),
              textAlign: TextAlign.center,
              style: small,
            ),
            if (mine.isNotEmpty) section(tr('Contas que você lançou'), mine),
            if (others.isNotEmpty) section(tr('Contas dos outros'), others),
            if (rows.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  tr(
                    '"Nós dois": você leva uma cópia e a casa continua com a conta. Ninguém consegue tirar da casa a conta de outra pessoa. Contas que já terminaram ficam no histórico da casa.',
                  ),
                  textAlign: TextAlign.center,
                  style: small,
                ),
              ),
            DialogActions(
              okLabel: tr('Sair'),
              danger: true,
              onOk: () =>
                  Navigator.of(ctx).pop({for (final r in rows) r.id: r.choice}),
            ),
          ],
        );
      },
    ),
  );
}

String _choiceLabel(LeaveChoice choice, {required bool mine}) =>
    switch (choice) {
      LeaveChoice.mine => tr('Só comigo'),
      LeaveChoice.both => mine ? tr('Nós dois') : tr('Copiar para mim'),
      LeaveChoice.house => tr('Fica na casa'),
    };
