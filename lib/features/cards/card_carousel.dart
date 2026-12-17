import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/gestures.dart'
    show GestureBinding, PointerScrollEvent, PointerSignalEvent;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/card_brands.dart';
import '../../core/money.dart';
import '../../data/models/models.dart';
import '../../state/providers.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/glass.dart';
import '../../ui/widgets/spendle_widgets.dart';
import 'card_editor.dart';
import '../../core/i18n.dart';

/// Cor inicial de um cartão novo, pela posição (uma das cores clássicas).
int defaultCardColor(int position) =>
    classicCardColors[position % classicCardColors.length];

bool _isLight(Color c) => c.computeLuminance() > lightCardThreshold;

/// Carrossel de cartões no topo da tela inicial. Deslizar escolhe o cartão
/// e filtra a lista e a fatura; o primeiro item ("Todos") mostra tudo.
class CardCarousel extends ConsumerStatefulWidget {
  const CardCarousel({super.key, this.height = 112});

  final double height;

  @override
  ConsumerState<CardCarousel> createState() => _CardCarouselState();
}

class _CardCarouselState extends ConsumerState<CardCarousel> {
  late final PageController _controller = PageController(
    viewportFraction: 0.58,
    initialPage: _initialPage(),
  );
  double _page = 0;

  /// Onde o dedo ou o mouse está no cartão do meio (-1 a 1), ou null.
  Offset? _pointer;

  int _initialPage() {
    final company = ref.read(activeCompanyProvider)?.id;
    final cards = (ref.read(cardsProvider).value ?? const <SpendleCard>[])
        .where((c) => c.companyId == company)
        .toList();
    final selected = ref.read(selectedCardProvider);
    final i = cards.indexWhere((c) => c.id == selected);
    return i < 0 ? 0 : i + 1;
  }

  @override
  void initState() {
    super.initState();
    _page = _initialPage().toDouble();
    _controller.addListener(() {
      if (_controller.hasClients) setState(() => _page = _controller.page ?? 0);
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _go(int index) => _controller.animateToPage(
    index,
    duration: const Duration(milliseconds: 320),
    curve: Curves.easeOutCubic,
  );

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(spendleDataProvider).value;
    final month = ref.watch(selectedMonthProvider);
    // Na empresa aberta aparecem só os cartões dela; no pessoal, só os
    // pessoais.
    final company = ref.watch(activeCompanyProvider);
    final cards = data?.cardsFor(company?.id) ?? const <SpendleCard>[];
    final selected = ref.watch(selectedCardProvider);

    // Cartão apagado em outro aparelho: volta para "Todos".
    if (selected != null &&
        data != null &&
        !cards.any((c) => c.id == selected)) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => ref.read(selectedCardProvider.notifier).select(null),
      );
    }

    final count = cards.length + 2; // Todos + cartões + "novo"
    return SizedBox(
      height: widget.height,
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(
          dragDevices: {
            PointerDeviceKind.touch,
            PointerDeviceKind.mouse,
            PointerDeviceKind.trackpad,
            PointerDeviceKind.stylus,
          },
        ),
        child: PageView.builder(
          controller: _controller,
          itemCount: count,
          clipBehavior: Clip.none,
          onPageChanged: (i) {
            HapticFeedback.selectionClick();
            final id = i >= 1 && i <= cards.length ? cards[i - 1].id : null;
            ref.read(selectedCardProvider.notifier).select(id);
          },
          itemBuilder: (context, i) {
            final distance = (_page - i).abs().clamp(0.0, 1.0);
            final scale = 1 - distance * 0.12;
            final opacity = 1 - distance * 0.3;
            final Widget face;
            if (i == 0) {
              face = CardFace.all(
                amountCents:
                    (company != null
                            ? data?.companySummary(company, month)
                            : data?.personalSummary(month))
                        ?.billTotal ??
                    0,
                count: cards.length,
              );
            } else if (i <= cards.length) {
              final card = cards[i - 1];
              face = CardFace(
                card: card,
                amountCents:
                    data
                        ?.cardSummary(month, card.id, company: company)
                        .billTotal ??
                    0,
              );
            } else {
              face = const _NewCardTile();
            }
            final centered = i == _page.round();
            return Center(
              child: Opacity(
                opacity: opacity,
                child: Transform.scale(
                  scale: scale,
                  child: Card3D(
                    turn: (i - _page).clamp(-1.5, 1.5),
                    pointer: centered ? _pointer : null,
                    onPointer: (p) {
                      // Só o cartão do meio inclina com o dedo ou o mouse.
                      if (p != null && !centered) return;
                      if (p != _pointer) setState(() => _pointer = p);
                    },
                    child: GestureDetector(
                      onTap: () {
                        if ((_page - i).abs() > 0.5) return _go(i);
                        if (i > 0 && i <= cards.length) {
                          showCardEditor(context, ref, card: cards[i - 1]);
                        } else if (i == count - 1) {
                          showCardEditor(
                            context,
                            ref,
                            position: cards.length,
                            companyId: company?.id,
                          );
                        }
                      },
                      child: face,
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Desenho de um cartão: gradiente, brilho, granulado e chip.
class CardFace extends StatelessWidget {
  const CardFace({
    super.key,
    required SpendleCard this.card,
    required this.amountCents,
  }) : count = 0;

  const CardFace.all({
    super.key,
    required this.amountCents,
    required this.count,
  }) : card = null;

  final SpendleCard? card;
  final int amountCents;
  final int count;

  static const width = 180.0;
  static const height = 108.0;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final base = card == null ? c.mainButtons : Color(card!.color);
    final hsl = HSLColor.fromColor(base);
    final darker = hsl
        .withLightness((hsl.lightness - 0.14).clamp(0.0, 1.0))
        .toColor();
    final light = _isLight(base);
    final fg = card == null
        ? c.icons1
        : (light ? const Color(0xFF1B1B1B) : Colors.white);
    final soft = fg.withValues(alpha: 0.72);

    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [base, darker],
        ),
        boxShadow: [
          BoxShadow(
            color: darker.withValues(alpha: 0.35),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Stack(
          children: [
            // Brilho diagonal.
            Positioned(
              left: -40,
              top: -60,
              child: Container(
                width: 170,
                height: 140,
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
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.18),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 14,
              right: 14,
              top: 12,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      card == null
                          ? tr('Todos')
                          : (card!.name.isEmpty ? tr('Cartão') : card!.name),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: fg,
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  Text(
                    'spendle',
                    style: TextStyle(
                      color: soft,
                      fontSize: 10,
                      letterSpacing: 1.2,
                    ),
                  ),
                ],
              ),
            ),
            Positioned(
              left: 14,
              top: 38,
              child: card != null
                  ? const CardChip()
                  : SpendleIcon(SpendleIcons.card, color: soft, size: 20),
            ),
            Positioned(
              left: 14,
              right: 14,
              bottom: 11,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Text(
                      card == null
                          ? (count == 0
                                ? tr('Deslize para criar')
                                : count == 1
                                ? tr('1 cartão')
                                : tr('{0} cartões', [count]))
                          : tr('Fecha dia {0}', [card!.closingDay]),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: soft, fontSize: 10),
                    ),
                  ),
                  // Valor alto diminui um pouco em vez de vazar do cartão.
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 110),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text(
                        formatCents(amountCents),
                        maxLines: 1,
                        style: TextStyle(
                          color: fg,
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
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

class CardChip extends StatelessWidget {
  const CardChip({super.key});

  @override
  Widget build(BuildContext context) => Container(
    width: 28,
    height: 21,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(5),
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFFF1D58C), Color(0xFFB8924A)],
      ),
      border: Border.all(color: Colors.black.withValues(alpha: 0.12)),
    ),
    child: CustomPaint(painter: _ChipLines()),
  );
}

class _ChipLines extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = Colors.black.withValues(alpha: 0.18)
      ..strokeWidth = 0.8;
    canvas.drawLine(
      Offset(size.width / 3, 0),
      Offset(size.width / 3, size.height),
      p,
    );
    canvas.drawLine(
      Offset(size.width * 2 / 3, 0),
      Offset(size.width * 2 / 3, size.height),
      p,
    );
    canvas.drawLine(
      Offset(0, size.height / 2),
      Offset(size.width, size.height / 2),
      p,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _NewCardTile extends StatelessWidget {
  const _NewCardTile();

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return SizedBox(
      width: CardFace.width,
      height: CardFace.height,
      child: Glass(
        radius: 16,
        opacity: 0.35,
        blur: 10,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SpendleIcon(SpendleIcons.plus, color: c.text, size: 22),
              const SizedBox(height: 4),
              Text(
                tr('Novo cartão'),
                style: TextStyle(color: c.text, fontSize: 13),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Criar ou editar um cartão: banco, apelido, fechamento e cor.
///
/// Tocar num banco (ou escrever o nome dele no apelido) já pinta o cartão
/// com a cor do banco. Dá para trocar a cor depois, numa das cores prontas
/// ou numa cor personalizada.
Future<void> showCardEditor(
  BuildContext context,
  WidgetRef ref, {
  SpendleCard? card,
  int position = 0,
  String? companyId,
}) async {
  final repo = ref.read(repositoryProvider);
  // Cartão novo de uma empresa começa com o fechamento dela.
  final defaultClosing =
      ref.read(spendleDataProvider).value?.companyById(companyId)?.closingDay ??
      ref.read(settingsProvider).value?.closingDay ??
      1;
  final name = TextEditingController(text: card?.name ?? '');
  final closing = TextEditingController(
    text: '${card?.closingDay ?? defaultClosing}',
  );

  final colorChoice = ValueNotifier<int>(
    card?.color ?? defaultCardColor(position),
  );

  final result = await showSpendleDialog<String>(
    context,
    width: 460,
    builder: (ctx) => CardEditorForm(
      name: name,
      closing: closing,
      color: colorChoice,
      editing: card != null,
    ),
  );

  final color = colorChoice.value;
  colorChoice.dispose();
  final text = name.text.trim();
  final day = int.tryParse(closing.text.trim()) ?? 1;
  name.dispose();
  closing.dispose();
  if (!context.mounted || result == null) return;

  if (result == 'delete' && card != null) {
    if (!await confirmDelete(
          context,
          card.name.isEmpty ? tr('Cartão') : card.name,
        ) ||
        !context.mounted) {
      return;
    }
    // As despesas do cartão continuam, só ficam sem cartão.
    final data = ref.read(spendleDataProvider).value;
    await runGuarded(context, () async {
      for (final e
          in data?.expenses.where((e) => e.cardId == card.id) ??
              const <Expense>[]) {
        await repo.expenses.upsert(e.copyWith(clearCard: true));
      }
      for (final o
          in data?.oneOffs.where((o) => o.cardId == card.id) ??
              const <OneOffExpense>[]) {
        await repo.oneOffs.upsert(o.copyWith(clearCard: true));
      }
      await repo.cards.delete(card.id);
    });
    ref.read(selectedCardProvider.notifier).select(null);
    return;
  }

  final saved =
      (card ??
              SpendleCard(
                id: newId(),
                name: '',
                position: position,
                companyId: companyId,
              ))
          .copyWith(
            name: text.isEmpty ? tr('Meu cartão') : text,
            color: color,
            closingDay: day.clamp(1, 31),
          );
  await runGuarded(context, () => repo.cards.upsert(saved));
}

/// Cartão em 3D: vira de lado ao deslizar o carrossel, inclina para onde o
/// dedo (ou o mouse) está e tem um brilho que corre conforme o ângulo.
class Card3D extends StatelessWidget {
  const Card3D({
    super.key,
    required this.turn,
    required this.pointer,
    required this.onPointer,
    required this.child,
    this.tilt = 0,
    this.radius = 16,
  });

  /// Distância até o meio do carrossel (negativo = à esquerda).
  final double turn;

  /// Posição do dedo ou mouse no cartão, de -1 a 1, ou null.
  final Offset? pointer;
  final ValueChanged<Offset?> onPointer;
  final Widget child;

  /// Inclinação para trás que o cartão tem parado (eixo X, em radianos).
  final double tilt;

  /// Cantos do cartão, para o brilho não passar da borda.
  final double radius;

  static const _maxTurn = 0.75; // ~43 graus nas laterais
  static const _maxTilt = 0.32; // ~18 graus com o dedo

  Offset _local(BuildContext context, Offset global) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return Offset.zero;
    final p = box.globalToLocal(global);
    return Offset(
      (p.dx / box.size.width * 2 - 1).clamp(-1.0, 1.0),
      (p.dy / box.size.height * 2 - 1).clamp(-1.0, 1.0),
    );
  }

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<Offset>(
      tween: Tween(end: pointer ?? Offset.zero),
      duration: Duration(milliseconds: pointer == null ? 420 : 90),
      curve: pointer == null ? Curves.easeOutBack : Curves.easeOut,
      builder: (context, tilt, _) {
        // Ângulos: virar (eixo Y) pelo carrossel e pelo dedo; o dedo também
        // inclina para cima e para baixo (eixo X).
        final ry = turn * _maxTurn + tilt.dx * _maxTilt;
        final rx = this.tilt - tilt.dy * _maxTilt;
        final matrix = Matrix4.identity()
          ..setEntry(3, 2, 0.0032)
          ..rotateX(rx)
          ..rotateY(ry);

        // O brilho anda no sentido contrário da inclinação, como luz
        // refletindo num cartão de plástico.
        final strength = (ry.abs() + rx.abs()).clamp(0.0, 0.7) / 0.7;
        final glare = Alignment(
          (-ry / _maxTurn * 1.4).clamp(-1.6, 1.6),
          (rx / _maxTilt * 1.2).clamp(-1.6, 1.6),
        );

        return Transform(
          alignment: Alignment.center,
          transform: matrix,
          child: MouseRegion(
            onHover: (e) => onPointer(_local(context, e.position)),
            onExit: (_) => onPointer(null),
            child: Listener(
              onPointerDown: (e) {
                if (e.kind == PointerDeviceKind.mouse) return;
                onPointer(_local(context, e.position));
              },
              onPointerUp: (e) {
                if (e.kind != PointerDeviceKind.mouse) onPointer(null);
              },
              onPointerCancel: (_) => onPointer(null),
              child: Stack(
                children: [
                  child,
                  Positioned.fill(
                    child: IgnorePointer(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(radius),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: RadialGradient(
                              center: glare,
                              radius: 1.1,
                              colors: [
                                Colors.white.withValues(
                                  alpha: 0.08 + 0.34 * strength,
                                ),
                                Colors.white.withValues(alpha: 0),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: IgnorePointer(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(radius),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment(-1 - glare.x, -1),
                              end: Alignment(1 - glare.x, 1),
                              colors: [
                                Colors.white.withValues(alpha: 0),
                                Colors.white.withValues(
                                  alpha: 0.04 + 0.26 * strength,
                                ),
                                Colors.white.withValues(alpha: 0),
                              ],
                              stops: const [0.35, 0.5, 0.65],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Fileira de cartões da tela larga do computador: todos lado a lado, sem
/// girar. Clicar escolhe o cartão (e filtra a lista e a fatura); clicar no
/// escolhido abre a edição. A roda do mouse rola a fileira para os lados, e
/// as pontas esmaecem quando há cartões escondidos além delas.
class CardRow extends CardCarousel {
  const CardRow({super.key, super.height = 132});

  @override
  ConsumerState<CardCarousel> createState() => _CardRowState();
}

class _CardRowState extends ConsumerState<CardCarousel> {
  final _scroll = ScrollController();

  /// Há cartões escondidos à esquerda e à direita.
  bool _moreLeft = false;
  bool _moreRight = false;

  int? _hovered;
  Offset? _pointer;

  static const _gap = 18.0;
  static const _fade = 140.0;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  bool _onMetrics(ScrollMetrics m) {
    final left = m.pixels > 1;
    final right = m.pixels < m.maxScrollExtent - 1;
    if (left != _moreLeft || right != _moreRight) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          setState(() {
            _moreLeft = left;
            _moreRight = right;
          });
        }
      });
    }
    return false;
  }

  /// Roda do mouse para cima e para baixo rola a fileira para os lados.
  void _wheel(PointerSignalEvent e) {
    if (e is! PointerScrollEvent || !_scroll.hasClients) return;
    final delta = e.scrollDelta.dx != 0 ? e.scrollDelta.dx : e.scrollDelta.dy;
    final p = _scroll.position;
    if (delta == 0 || p.maxScrollExtent <= 0) return;
    GestureBinding.instance.pointerSignalResolver.register(e, (_) {
      _scroll.jumpTo(
        (p.pixels + delta).clamp(p.minScrollExtent, p.maxScrollExtent),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(spendleDataProvider).value;
    final month = ref.watch(selectedMonthProvider);
    final company = ref.watch(activeCompanyProvider);
    final cards = data?.cardsFor(company?.id) ?? const <SpendleCard>[];
    final selected = ref.watch(selectedCardProvider);
    final selectedIndex = selected == null
        ? 0
        : cards.indexWhere((c) => c.id == selected) + 1;

    if (selected != null &&
        data != null &&
        !cards.any((c) => c.id == selected)) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => ref.read(selectedCardProvider.notifier).select(null),
      );
    }

    final count = cards.length + 2; // Todos + cartões + "novo"
    Widget face(int i) {
      if (i == 0) {
        return CardFace.all(
          amountCents:
              (company != null
                      ? data?.companySummary(company, month)
                      : data?.personalSummary(month))
                  ?.billTotal ??
              0,
          count: cards.length,
        );
      }
      if (i <= cards.length) {
        final card = cards[i - 1];
        return CardFace(
          card: card,
          amountCents:
              data?.cardSummary(month, card.id, company: company).billTotal ??
              0,
        );
      }
      return const _NewCardTile();
    }

    void tap(int i) {
      if (i == count - 1) {
        showCardEditor(
          context,
          ref,
          position: cards.length,
          companyId: company?.id,
        );
      } else if (i == selectedIndex && i > 0) {
        showCardEditor(context, ref, card: cards[i - 1]);
      } else {
        HapticFeedback.selectionClick();
        ref
            .read(selectedCardProvider.notifier)
            .select(i == 0 ? null : cards[i - 1].id);
      }
    }

    return SizedBox(
      height: widget.height,
      child: LayoutBuilder(
        builder: (context, box) {
          final w = box.maxWidth;
          final fade = (_fade / w).clamp(0.0, 0.3);
          return ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (rect) => LinearGradient(
              colors: [
                _moreLeft ? Colors.transparent : Colors.white,
                Colors.white,
                Colors.white,
                _moreRight ? Colors.transparent : Colors.white,
              ],
              stops: [0, fade, 1 - fade, 1],
            ).createShader(rect),
            child: NotificationListener<ScrollMetricsNotification>(
              onNotification: (n) => _onMetrics(n.metrics),
              child: NotificationListener<ScrollNotification>(
                onNotification: (n) => _onMetrics(n.metrics),
                child: Listener(
                  onPointerSignal: _wheel,
                  child: ScrollConfiguration(
                    behavior: ScrollConfiguration.of(context).copyWith(
                      scrollbars: false,
                      dragDevices: {
                        PointerDeviceKind.touch,
                        PointerDeviceKind.mouse,
                        PointerDeviceKind.trackpad,
                      },
                    ),
                    child: ListView.separated(
                      controller: _scroll,
                      scrollDirection: Axis.horizontal,
                      clipBehavior: Clip.hardEdge,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      itemCount: count,
                      separatorBuilder: (_, _) => const SizedBox(width: _gap),
                      itemBuilder: (context, i) {
                        final isSelected = i == selectedIndex;
                        final hovered = _hovered == i;
                        final lift = isSelected || hovered;
                        return Center(
                          child: MouseRegion(
                            cursor: SystemMouseCursors.click,
                            onEnter: (_) => setState(() => _hovered = i),
                            onExit: (_) => setState(() {
                              if (_hovered == i) _hovered = null;
                            }),
                            child: AnimatedOpacity(
                              duration: Motion.fast,
                              opacity: lift ? 1 : 0.72,
                              child: AnimatedScale(
                                duration: Motion.fast,
                                scale: isSelected ? 1 : (hovered ? 0.97 : 0.92),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Card3D(
                                      turn: 0,
                                      pointer: hovered ? _pointer : null,
                                      onPointer: (p) {
                                        if (p != null && !hovered) return;
                                        if (p != _pointer) {
                                          setState(() => _pointer = p);
                                        }
                                      },
                                      child: GestureDetector(
                                        onTap: () => tap(i),
                                        child: face(i),
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    // Tracinho embaixo do cartão escolhido.
                                    AnimatedContainer(
                                      duration: Motion.fast,
                                      width: isSelected ? 28 : 0,
                                      height: 4,
                                      decoration: BoxDecoration(
                                        color: SpendleColors.of(context)
                                            .mainButtons,
                                        borderRadius: BorderRadius.circular(2),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
