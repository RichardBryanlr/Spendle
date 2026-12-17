/// Mercados da lista de compras: a barra para trocar de mercado e as ações
/// de cadastrar, renomear e excluir.
library;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/i18n.dart';
import '../../data/models/models.dart';
import '../../state/providers.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/spendle_widgets.dart';

/// Barra de mercados acima da lista: um botão por mercado e o "+ Mercado".
///
/// Tocar num mercado abre a lista dele. Tocar no mercado já aberto (ou
/// segurar qualquer um) mostra Renomear e Excluir.
class MarketBar extends ConsumerWidget {
  const MarketBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Banco sem a tabela de mercados: a lista funciona como antes.
    if (ref.watch(marketsUnavailableProvider)) return const SizedBox.shrink();
    final markets = ref.watch(spaceMarketsProvider);
    final active = ref.watch(activeMarketProvider);
    final space = marketSpaceKey(
      ref.watch(activeHouseholdProvider)?.id,
      ref.watch(shoppingCompanyIdProvider),
    );
    final inPersonal =
        ref.watch(activeHouseholdProvider) == null &&
        ref.watch(shoppingCompanyIdProvider) == null;

    // Espaço sem mercados: só o convite para cadastrar o primeiro.
    if (markets.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Align(
          alignment: Alignment.centerLeft,
          child: _MarketChip(
            label: tr('Cadastrar mercado'),
            icon: SpendleIcons.plus,
            tooltip: tr('Novo mercado'),
            onTap: () => addMarket(context, ref),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          // Os mercados rolam para o lado; o + fica sempre à vista.
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              // Espaço para a sombra do mercado aberto não ser cortada.
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  for (final m in markets) ...[
                    _MarketChip(
                      key: ValueKey(m.id),
                      label: m.name.isEmpty ? tr('Mercado') : m.name,
                      // Mercado de uma casa, na barra do pessoal: casinha.
                      icon: m.householdId != null && inPersonal
                          ? SpendleIcons.house
                          : null,
                      tooltip: m.householdId != null && inPersonal
                          ? tr('Lista da casa')
                          : null,
                      selected: m.id == active?.id,
                      onTap: () {
                        if (m.id == active?.id) {
                          _showMarketMenu(context, ref, m);
                        } else {
                          HapticFeedback.selectionClick();
                          ref
                              .read(selectedMarketsProvider.notifier)
                              .select(space, m.id);
                        }
                      },
                      onLongPress: () => _showMarketMenu(context, ref, m),
                    ),
                    const SizedBox(width: 8),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(width: 4),
          CircleIconButton(
            icon: SpendleIcons.plus,
            size: isPhoneLayout(context) ? 44 : 36,
            tooltip: tr('Novo mercado'),
            onPressed: () => addMarket(context, ref),
          ),
        ],
      ),
    );
  }
}

class _MarketChip extends StatelessWidget {
  const _MarketChip({
    super.key,
    required this.label,
    required this.onTap,
    this.onLongPress,
    this.selected = false,
    this.icon,
    this.tooltip,
  });

  final String label;
  final bool selected;
  final SpendleIcons? icon;
  final String? tooltip;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final h = isPhoneLayout(context) ? 44.0 : 36.0;
    final fg = selected ? c.icons1 : c.onField;
    Widget chip = Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        onLongPress: onLongPress,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          height: h,
          constraints: const BoxConstraints(maxWidth: 200),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: selected ? c.mainButtons : c.fieldFill,
            borderRadius: BorderRadius.circular(h / 2),
            border: Border.all(
              color: selected
                  ? (c.edgeFor(c.mainButtons) ?? c.mainButtons)
                  : c.fieldBorder,
              width: 1.2,
            ),
            boxShadow: [
              if (selected)
                BoxShadow(
                  color: c.mainButtons.withValues(alpha: 0.3),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                SpendleIcon(icon!, color: fg, size: 12),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: fg,
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              // O mercado aberto tem um menu: a setinha mostra isso.
              if (selected) ...[
                const SizedBox(width: 6),
                SpendleIcon(SpendleIcons.downArrow, color: fg, size: 10),
              ],
            ],
          ),
        ),
      ),
    );
    if (tooltip != null) chip = Tooltip(message: tooltip, child: chip);
    return chip;
  }
}

Future<void> _showMarketMenu(
  BuildContext context,
  WidgetRef ref,
  Market market,
) => showPillMenu(
  context,
  items: [
    (
      tr('Renomear mercado'),
      SpendleIcons.pencil,
      () => renameMarket(context, ref, market),
    ),
    (
      tr('Excluir mercado'),
      SpendleIcons.trash,
      () => deleteMarket(context, ref, market),
    ),
  ],
);

/// Cadastra um mercado no espaço aberto e abre a lista dele.
///
/// O primeiro mercado de um espaço fica com os itens que já estavam na lista
/// (de todos os meses), para nada sumir.
Future<void> addMarket(BuildContext context, WidgetRef ref) async {
  final name = await showTextDialog(
    context,
    title: tr('Novo mercado'),
    hint: tr('Ex.: Atacadão'),
    okLabel: tr('Adicionar'),
  );
  if (name == null || name.trim().isEmpty || !context.mounted) return;
  final repo = ref.read(repositoryProvider);
  final space = ref.read(activeHouseholdProvider)?.id;
  final company = ref.read(shoppingCompanyIdProvider);
  // Só os mercados deste espaço (no pessoal a barra mostra também os das
  // casas, mas um mercado novo é pessoal).
  final markets = marketsOfSpace(
    ref.read(marketsProvider).value ?? const <Market>[],
    space,
    companyId: company,
  );
  final market = Market(
    id: newId(),
    name: name.trim(),
    householdId: space,
    companyId: company,
    position: markets.isEmpty
        ? 0
        : markets.map((m) => m.position).reduce((a, b) => a > b ? a : b) + 1,
  );
  await runGuarded(context, () async {
    await repo.markets.upsert(market);
    if (markets.isEmpty) {
      final loose = (ref.read(shoppingItemsProvider).value ?? const []).where(
        (i) =>
            i.householdId == space &&
            i.companyId == company &&
            i.marketId == null,
      );
      for (final item in loose) {
        await repo.shoppingItems.upsert(item.copyWith(marketId: market.id));
      }
    }
  });
  ref
      .read(selectedMarketsProvider.notifier)
      .select(marketSpaceKey(space, company), market.id);
}

Future<void> renameMarket(
  BuildContext context,
  WidgetRef ref,
  Market market,
) async {
  final name = await showTextDialog(
    context,
    title: tr('Renomear mercado'),
    initial: market.name,
    okLabel: tr('Salvar'),
  );
  if (name == null || name.trim().isEmpty || !context.mounted) return;
  await runGuarded(
    context,
    () => ref
        .read(repositoryProvider)
        .markets
        .upsert(market.copyWith(name: name.trim())),
  );
}

/// Exclui o mercado e a lista dele em todos os meses (depois de confirmar).
Future<void> deleteMarket(
  BuildContext context,
  WidgetRef ref,
  Market market,
) async {
  final ok = await showSpendleDialog<bool>(
    context,
    builder: (ctx) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DialogLabel(
          tr('Excluir o mercado "{0}" e a lista dele em todos os meses?', [
            market.name,
          ]),
        ),
        DialogActions(
          okLabel: tr('Excluir'),
          danger: true,
          onOk: () => Navigator.of(ctx).pop(true),
        ),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;
  final repo = ref.read(repositoryProvider);
  final markets = ref.read(spaceMarketsProvider);
  final items = (ref.read(shoppingItemsProvider).value ?? const [])
      .where(
        (i) =>
            i.householdId == market.householdId &&
            i.companyId == market.companyId &&
            effectiveMarketId(i, markets) == market.id,
      )
      .toList();
  await runGuarded(context, () async {
    for (final item in items) {
      await repo.shoppingItems.delete(item.id);
    }
    await repo.markets.delete(market.id);
  });
}
