/// Mercados da lista de compras: o cartão do mercado aberto, a lista para
/// trocar de mercado e as ações de cadastrar, editar e excluir.
library;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/i18n.dart';
import '../../core/market_colors.dart';
import '../../core/money.dart';
import '../cards/card_carousel.dart' show Card3D;
import '../cards/card_editor.dart';
import '../../data/models/models.dart';
import '../../state/providers.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/spendle_widgets.dart';

/// Topo da lista de compras: o cartão do mercado aberto e, ao lado, os
/// atalhos ([shortcuts]: ler o código de barras e a nota fiscal).
///
/// Tocar no cartão abre a lista de mercados (trocar, cadastrar, editar e
/// excluir). Deslizar o cartão para o lado passa para o mercado vizinho.
class MarketBar extends ConsumerWidget {
  const MarketBar({super.key, this.shortcuts = const []});

  final List<Widget> shortcuts;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final side = [
      for (final s in shortcuts) ...[const SizedBox(width: 8), s],
    ];
    // Banco sem a tabela de mercados: a lista funciona como antes, só com
    // os atalhos.
    if (ref.watch(marketsUnavailableProvider)) {
      if (shortcuts.isEmpty) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: side.skip(1).toList(),
        ),
      );
    }
    final markets = ref.watch(spaceMarketsProvider);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        children: [
          Expanded(
            // Espaço sem mercados: só o convite para cadastrar o primeiro.
            child: markets.isEmpty
                ? _NewMarketCard(onTap: () => addMarket(context, ref))
                : const MarketCard(),
          ),
          ...side,
        ],
      ),
    );
  }
}

/// Atalho claro e quadrado ao lado do cartão do mercado ("Código", "Nota").
class MarketShortcut extends StatelessWidget {
  const MarketShortcut({
    super.key,
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.onPressed,
    this.iconSize = 18,
  });

  final SpendleIcons icon;
  final String label;
  final String tooltip;
  final VoidCallback onPressed;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final phone = isPhoneLayout(context);
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        excludeSemantics: true,
        child: Material(
          color: c.fieldFill,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(color: c.fieldBorder, width: 1.2),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onPressed,
            child: SizedBox(
              width: phone ? 62 : 58,
              height: MarketCard.height(context),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SpendleIcon(icon, color: c.mainButtons, size: iconSize),
                  const SizedBox(height: 6),
                  Text(
                    label,
                    maxLines: 1,
                    style: TextStyle(color: c.onField, fontSize: 11),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Cartão de um espaço ainda sem mercados: "+ Cadastrar mercado".
class _NewMarketCard extends StatelessWidget {
  const _NewMarketCard({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return Tooltip(
      message: tr('Novo mercado'),
      child: Material(
        color: c.fieldFill,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: c.fieldBorder, width: 1.2),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: MarketCard.height(context),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const SizedBox(width: 10),
                SpendleIcon(SpendleIcons.plus, color: c.text, size: 14),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    tr('Cadastrar mercado'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: c.text,
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Cartão em 3D do mercado aberto, nas duas cores dele, com quantos itens
/// a lista tem e quanto soma. Inclina com o dedo, como os cartões de
/// crédito, e gira ao trocar de mercado.
class MarketCard extends ConsumerStatefulWidget {
  const MarketCard({super.key});

  static double height(BuildContext context) =>
      isPhoneLayout(context) ? 76 : 68;

  @override
  ConsumerState<MarketCard> createState() => _MarketCardState();
}

class _MarketCardState extends ConsumerState<MarketCard> {
  Offset? _pointer;

  /// Sentido da última troca (1 = para a direita), para o giro do cartão.
  double _direction = 1;

  void _step(int delta) {
    final markets = ref.read(spaceMarketsProvider);
    final active = ref.read(activeMarketProvider);
    final i = markets.indexWhere((m) => m.id == active?.id);
    final next = i + delta;
    if (i < 0 || next < 0 || next >= markets.length) return;
    HapticFeedback.selectionClick();
    setState(() => _direction = delta.toDouble());
    _select(ref, markets[next]);
  }

  @override
  Widget build(BuildContext context) {
    final active = ref.watch(activeMarketProvider);
    final markets = ref.watch(spaceMarketsProvider);
    if (active == null) return const SizedBox.shrink();
    final items = ref.watch(monthShoppingItemsProvider).value ?? const [];
    final total = items.fold<int>(0, (s, i) => s + i.totalCents);
    final h = MarketCard.height(context);
    return Semantics(
      button: true,
      label: tr('Mercado {0}. Toque para trocar de mercado', [
        active.name.isEmpty ? tr('Mercado') : active.name,
      ]),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => showMarketPicker(context, ref),
        onLongPress: () => showMarketPicker(context, ref),
        onHorizontalDragEnd: (d) {
          final v = d.primaryVelocity ?? 0;
          if (v.abs() < 200) return;
          // Arrastar para a esquerda mostra o próximo mercado.
          _step(v < 0 ? 1 : -1);
        },
        child: TweenAnimationBuilder<double>(
          key: ValueKey(active.id),
          tween: Tween(begin: 0.55 * _direction, end: 0),
          duration: const Duration(milliseconds: 420),
          curve: Curves.easeOutBack,
          builder: (context, spin, child) => Card3D(
            // Parado, o cartão fica um pouco virado e inclinado para trás.
            turn: -0.2 + spin,
            tilt: 0.1,
            radius: 18,
            pointer: _pointer,
            onPointer: (p) {
              if (p != _pointer) setState(() => _pointer = p);
            },
            child: child!,
          ),
          child: MarketCardFace(
            market: active,
            count: items.length,
            totalCents: total,
            height: h,
            canSwitch: markets.length > 1,
            fromHouse: _houseMarketInPersonal(ref, active),
          ),
        ),
      ),
    );
  }
}

/// Mercado de uma casa visto na barra do pessoal: ganha a casinha.
bool _houseMarketInPersonal(WidgetRef ref, Market m) =>
    m.householdId != null &&
    ref.read(activeHouseholdProvider) == null &&
    ref.read(shoppingCompanyIdProvider) == null;

/// Desenho do cartão de um mercado: gradiente da cor principal, faixa na
/// cor de destaque, nome, itens e total.
class MarketCardFace extends StatelessWidget {
  const MarketCardFace({
    super.key,
    required this.market,
    required this.count,
    required this.totalCents,
    this.height = 76,
    this.canSwitch = true,
    this.colors,
    this.fromHouse = false,
  });

  final Market market;
  final int count;
  final int totalCents;
  final double height;

  /// Há outros mercados: o selo diz "Trocar"; senão, "Mercados".
  final bool canSwitch;

  /// Cores da prévia do editor; sem elas, as do mercado.
  final MarketColorPair? colors;

  /// Mercado de uma casa na barra do pessoal: casinha ao lado do nome.
  final bool fromHouse;

  @override
  Widget build(BuildContext context) {
    final pair = colors ?? marketColorsOf(market);
    final base = Color(pair.color);
    final accent = Color(pair.accent);
    final hsl = HSLColor.fromColor(base);
    final darker = hsl
        .withLightness((hsl.lightness - 0.14).clamp(0.0, 1.0))
        .toColor();
    final fg = _isLight(base) ? const Color(0xFF1B1B1B) : Colors.white;
    final onAccent = _isLight(accent) ? const Color(0xFF1B1B1B) : Colors.white;
    // A cor de destaque só pinta texto se tiver contraste com o fundo.
    final detail = _contrast(accent, base) >= 2.2 ? accent : fg;
    final name = market.name.isEmpty ? tr('Mercado') : market.name;
    return Container(
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [base, darker],
        ),
        boxShadow: [
          BoxShadow(
            color: darker.withValues(alpha: 0.35),
            blurRadius: 16,
            offset: const Offset(0, 7),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Stack(
          children: [
            // Brilho diagonal, como nos cartões de crédito.
            Positioned(
              left: -30,
              top: -60,
              child: Container(
                width: 180,
                height: 130,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      Colors.white.withValues(alpha: 0.22),
                      Colors.white.withValues(alpha: 0),
                    ],
                  ),
                ),
              ),
            ),
            // Faixa na cor de destaque.
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              child: Container(width: 8, color: accent),
            ),
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.18),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 12, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            if (fromHouse) ...[
                              Tooltip(
                                message: tr('Lista da casa'),
                                child: SpendleIcon(
                                  SpendleIcons.house,
                                  color: fg,
                                  size: 14,
                                ),
                              ),
                              const SizedBox(width: 6),
                            ],
                            Flexible(
                              child: Text(
                                name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: fg,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 17,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            '${count == 1 ? tr('1 item') : tr('{0} itens', [count])} · ${formatCents(totalCents)}',
                            maxLines: 1,
                            style: TextStyle(
                              color: detail,
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: accent,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          canSwitch ? tr('Trocar') : tr('Mercados'),
                          style: TextStyle(
                            color: onAccent,
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(width: 4),
                        SpendleIcon(
                          SpendleIcons.downArrow,
                          color: onAccent,
                          size: 9,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

bool _isLight(Color c) => c.computeLuminance() > lightCardThreshold;

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  return (la > lb ? la + 0.05 : lb + 0.05) / (la > lb ? lb + 0.05 : la + 0.05);
}

void _select(WidgetRef ref, Market market) {
  final space = marketSpaceKey(
    ref.read(activeHouseholdProvider)?.id,
    ref.read(shoppingCompanyIdProvider),
  );
  ref.read(selectedMarketsProvider.notifier).select(space, market.id);
}

/// As duas cores de um mercado, lado a lado numa bolinha.
class MarketColorsDot extends StatelessWidget {
  const MarketColorsDot({super.key, required this.colors, this.size = 28});

  final MarketColorPair colors;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      gradient: LinearGradient(
        colors: [
          Color(colors.color),
          Color(colors.color),
          Color(colors.accent),
          Color(colors.accent),
        ],
        stops: const [0, 0.5, 0.5, 1],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
      border: Border.all(
        color: Colors.white.withValues(alpha: 0.8),
        width: 1.5,
      ),
    ),
  );
}

/// Lista de mercados do espaço aberto: tocar num troca a lista; embaixo,
/// cadastrar um novo e editar ou excluir o aberto.
Future<void> showMarketPicker(BuildContext context, WidgetRef ref) {
  final markets = ref.read(spaceMarketsProvider);
  final active = ref.read(activeMarketProvider);
  final month = ref.read(selectedMonthProvider);
  final all = ref.read(shoppingItemsProvider).value ?? const <ShoppingItem>[];
  int countOf(Market m) => all
      .where(
        (i) =>
            i.month == month &&
            i.householdId == m.householdId &&
            i.companyId == m.companyId &&
            effectiveMarketId(i, markets) == m.id,
      )
      .length;
  return showSpendleDialog<void>(
    context,
    width: 380,
    builder: (ctx) {
      final c = SpendleColors.of(ctx);
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DialogLabel(tr('Mercados')),
          const SizedBox(height: 4),
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                children: [
                  for (final m in markets)
                    _MarketRow(
                      market: m,
                      count: countOf(m),
                      selected: m.id == active?.id,
                      fromHouse: _houseMarketInPersonal(ref, m),
                      onTap: () {
                        Navigator.of(ctx).pop();
                        if (m.id != active?.id) {
                          HapticFeedback.selectionClick();
                          _select(ref, m);
                        }
                      },
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          PillButton(
            label: tr('Novo mercado'),
            icon: SpendleIcons.plus,
            onPressed: () {
              Navigator.of(ctx).pop();
              addMarket(context, ref);
            },
          ),
          if (active != null) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: PillButton(
                    label: tr('Editar mercado'),
                    primary: false,
                    icon: SpendleIcons.pencil,
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      editMarket(context, ref, active);
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: PillButton(
                    label: tr('Excluir mercado'),
                    primary: false,
                    icon: SpendleIcons.trash,
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      deleteMarket(context, ref, active);
                    },
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          PillButton(
            label: tr('Fechar'),
            primary: false,
            background: c.window,
            onPressed: () => Navigator.of(ctx).pop(),
          ),
        ],
      );
    },
  );
}

class _MarketRow extends StatelessWidget {
  const _MarketRow({
    required this.market,
    required this.count,
    required this.selected,
    required this.onTap,
    this.fromHouse = false,
  });

  final Market market;
  final int count;
  final bool selected;
  final VoidCallback onTap;
  final bool fromHouse;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          child: Row(
            children: [
              MarketColorsDot(colors: marketColorsOf(market)),
              const SizedBox(width: 12),
              if (fromHouse) ...[
                Tooltip(
                  message: tr('Lista da casa'),
                  child: SpendleIcon(
                    SpendleIcons.house,
                    color: c.muted,
                    size: 14,
                  ),
                ),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: Text(
                  market.name.isEmpty ? tr('Mercado') : market.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: c.text,
                    fontSize: 15,
                    fontWeight: selected ? FontWeight.bold : FontWeight.normal,
                  ),
                ),
              ),
              Text(
                count == 1 ? tr('1 item') : tr('{0} itens', [count]),
                style: TextStyle(color: c.muted, fontSize: 12),
              ),
              const SizedBox(width: 10),
              SizedBox(
                width: 16,
                child: selected
                    ? SpendleIcon(SpendleIcons.check, color: c.strong, size: 14)
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Edita o nome e as duas cores do mercado.
Future<void> editMarket(
  BuildContext context,
  WidgetRef ref,
  Market market,
) async {
  final form = await _showMarketEditor(
    context,
    market: market,
    position: market.position,
  );
  if (form == null || !context.mounted) return;
  await runGuarded(
    context,
    () => ref
        .read(repositoryProvider)
        .markets
        .upsert(
          market.copyWith(
            name: form.name,
            color: form.color,
            accentColor: form.accent,
          ),
        ),
  );
}

typedef _MarketForm = ({String name, int color, int accent});

Future<_MarketForm?> _showMarketEditor(
  BuildContext context, {
  Market? market,
  required int position,
}) async {
  final name = TextEditingController(text: market?.name ?? '');
  final start = market == null
      ? suggestedMarketColors('', position)
      : marketColorsOf(market);
  final colors = ValueNotifier(start);
  final ok = await showSpendleDialog<bool>(
    context,
    width: 440,
    builder: (ctx) => _MarketEditorForm(
      name: name,
      colors: colors,
      position: position,
      editing: market != null,
      // Mercado sem cores escolhidas: o nome ainda pode trazer as da rede.
      colorsPicked: market?.color != null,
    ),
  );
  final text = name.text.trim();
  final pair = colors.value;
  name.dispose();
  colors.dispose();
  if (ok != true || text.isEmpty) return null;
  return (name: text, color: pair.color, accent: pair.accent);
}

class _MarketEditorForm extends StatefulWidget {
  const _MarketEditorForm({
    required this.name,
    required this.colors,
    required this.position,
    required this.editing,
    required this.colorsPicked,
  });

  final TextEditingController name;
  final ValueNotifier<MarketColorPair> colors;
  final int position;
  final bool editing;
  final bool colorsPicked;

  @override
  State<_MarketEditorForm> createState() => _MarketEditorFormState();
}

class _MarketEditorFormState extends State<_MarketEditorForm> {
  /// A pessoa escolheu uma cor com a mão: o nome não troca mais as cores.
  late bool _picked = widget.colorsPicked;

  /// Qual cor a cor personalizada está mudando: 1 = principal, 2 = destaque.
  int _custom = 0;

  MarketColorPair get _pair => widget.colors.value;

  void _set(MarketColorPair p) => setState(() => widget.colors.value = p);

  void _onName(String text) {
    if (_picked) return setState(() {});
    _set(suggestedMarketColors(text, widget.position));
  }

  void _pickMain(int v) {
    HapticFeedback.selectionClick();
    _picked = true;
    _set(MarketColorPair(v, _pair.accent));
  }

  void _pickAccent(int v) {
    HapticFeedback.selectionClick();
    _picked = true;
    _set(MarketColorPair(_pair.color, v));
  }

  @override
  Widget build(BuildContext context) {
    final text = widget.name.text.trim();
    final valid = text.isNotEmpty;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DialogLabel(widget.editing ? tr('Editar mercado') : tr('Novo mercado')),
        const SizedBox(height: 12),
        MarketCardFace(
          market: Market(id: '', name: text.isEmpty ? tr('Mercado') : text),
          count: 0,
          totalCents: 0,
          colors: _pair,
        ),
        const SizedBox(height: 18),
        FieldLabel(tr('Nome'), icon: SpendleIcons.pencil),
        PillTextField(
          controller: widget.name,
          hint: tr('Ex.: Atacadão'),
          autofocus: !widget.editing,
          onChanged: _onName,
          onSubmitted: (_) {
            if (valid) Navigator.of(context).pop(true);
          },
        ),
        const SizedBox(height: 14),
        FieldLabel(tr('Cor principal'), icon: SpendleIcons.brush),
        ColorGroup(
          title: tr('O fundo do cartão do mercado'),
          colors: marketColorChoices,
          selected: _pair.color,
          onPick: _pickMain,
          trailing: CustomColorDot(
            open: _custom == 1,
            onTap: () => setState(() => _custom = _custom == 1 ? 0 : 1),
          ),
        ),
        const SizedBox(height: 14),
        FieldLabel(tr('Cor de destaque'), icon: SpendleIcons.sparkle),
        ColorGroup(
          title: tr('A faixa e os detalhes do cartão'),
          colors: marketAccentChoices,
          selected: _pair.accent,
          onPick: _pickAccent,
          trailing: CustomColorDot(
            open: _custom == 2,
            onTap: () => setState(() => _custom = _custom == 2 ? 0 : 2),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          child: _custom == 0
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: CustomColorPicker(
                    color: Color(_custom == 1 ? _pair.color : _pair.accent),
                    onChanged: (col) {
                      _picked = true;
                      _set(
                        _custom == 1
                            ? MarketColorPair(col.toARGB32(), _pair.accent)
                            : MarketColorPair(_pair.color, col.toARGB32()),
                      );
                    },
                  ),
                ),
        ),
        DialogActions(
          okLabel: widget.editing ? tr('Salvar') : tr('Adicionar'),
          okEnabled: valid,
          onOk: () {
            if (valid) Navigator.of(context).pop(true);
          },
        ),
      ],
    );
  }
}

/// Cadastra um mercado no espaço aberto e abre a lista dele.
///
/// O primeiro mercado de um espaço fica com os itens que já estavam na lista
/// (de todos os meses), para nada sumir.
Future<void> addMarket(BuildContext context, WidgetRef ref) async {
  final space = ref.read(activeHouseholdProvider)?.id;
  final company = ref.read(shoppingCompanyIdProvider);
  // Só os mercados deste espaço (no pessoal a barra mostra também os das
  // casas, mas um mercado novo é pessoal).
  final markets = marketsOfSpace(
    ref.read(marketsProvider).value ?? const <Market>[],
    space,
    companyId: company,
  );
  final position = markets.isEmpty
      ? 0
      : markets.map((m) => m.position).reduce((a, b) => a > b ? a : b) + 1;
  final form = await _showMarketEditor(context, position: position);
  if (form == null || !context.mounted) return;
  final repo = ref.read(repositoryProvider);
  final market = Market(
    id: newId(),
    name: form.name,
    householdId: space,
    companyId: company,
    position: position,
    color: form.color,
    accentColor: form.accent,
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
