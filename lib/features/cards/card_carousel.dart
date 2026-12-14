import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/money.dart';
import '../../data/models/models.dart';
import '../../state/providers.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/glass.dart';
import '../../ui/widgets/spendle_widgets.dart';

/// Cores oferecidas para desenhar o cartão.
const cardColors = <int>[
  0xFF4A6B32, // musgo
  0xFF2E4420, // musgo escuro
  0xFFC6F432, // lima
  0xFF1C1C1E, // preto
  0xFF3A3F44, // grafite
  0xFF9AA3AD, // prata
  0xFF1F3A5F, // marinho
  0xFF1E6F8C, // oceano
  0xFF1F7A6D, // petróleo
  0xFF7A1F3D, // vinho
  0xFFB5532E, // terracota
  0xFFB8924A, // dourado
  0xFF5B3FA0, // roxo
  0xFFC2577A, // rosé
];

bool _isLight(Color c) => c.computeLuminance() > 0.45;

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

  int _initialPage() {
    final cards = ref.read(cardsProvider).value ?? const [];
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
    final cards = data?.cards ?? const <SpendleCard>[];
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
            final opacity = 1 - distance * 0.45;
            final Widget face;
            if (i == 0) {
              face = CardFace.all(
                amountCents: data?.personalSummary(month).billTotal ?? 0,
                count: cards.length,
              );
            } else if (i <= cards.length) {
              final card = cards[i - 1];
              face = CardFace(
                card: card,
                amountCents: data?.cardSummary(month, card.id).billTotal ?? 0,
              );
            } else {
              face = const _NewCardTile();
            }
            return Center(
              child: Opacity(
                opacity: opacity,
                child: Transform.scale(
                  scale: scale,
                  child: GestureDetector(
                    onTap: () {
                      if ((_page - i).abs() > 0.5) return _go(i);
                      if (i > 0 && i <= cards.length) {
                        showCardEditor(context, ref, card: cards[i - 1]);
                      } else if (i == count - 1) {
                        showCardEditor(context, ref, position: cards.length);
                      }
                    },
                    child: face,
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
                decoration: BoxDecoration(image: noiseImage(opacity: 0.08)),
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
                          ? 'Todos'
                          : (card!.name.isEmpty ? 'Cartão' : card!.name),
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
                  ? const _Chip()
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
                                ? 'Deslize para criar'
                                : '$count ${count == 1 ? 'cartão' : 'cartões'}')
                          : 'Fecha dia ${card!.closingDay}',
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

class _Chip extends StatelessWidget {
  const _Chip();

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
                'Novo cartão',
                style: TextStyle(color: c.text, fontSize: 13),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Criar ou editar um cartão (apelido, cor e fechamento).
Future<void> showCardEditor(
  BuildContext context,
  WidgetRef ref, {
  SpendleCard? card,
  int position = 0,
}) async {
  final repo = ref.read(repositoryProvider);
  final defaultClosing = ref.read(settingsProvider).value?.closingDay ?? 1;
  final name = TextEditingController(text: card?.name ?? '');
  final closing = TextEditingController(
    text: '${card?.closingDay ?? defaultClosing}',
  );
  var color = card?.color ?? cardColors[position % cardColors.length];

  final result = await showSpendleDialog<String>(
    context,
    width: 420,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final day = int.tryParse(closing.text.trim());
        final valid = day != null && day >= 1 && day <= 31;
        final preview = SpendleCard(
          id: card?.id ?? '',
          name: name.text.trim().isEmpty ? 'Meu cartão' : name.text.trim(),
          color: color,
          closingDay: valid ? day : 1,
        );
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(child: CardFace(card: preview, amountCents: 0)),
            const SizedBox(height: 18),
            const DialogLabel('Apelido do cartão:'),
            PillTextField(
              controller: name,
              hint: 'Ex.: Nubank, Inter, Itaú',
              autofocus: card == null,
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 14),
            const DialogLabel('Dia de fechamento da fatura:'),
            PillTextField(
              controller: closing,
              error: !valid,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 14),
            const DialogLabel('Cor:'),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final option in cardColors)
                  GestureDetector(
                    onTap: () => setState(() => color = option),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 150),
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: Color(option),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: option == color
                              ? SpendleColors.of(ctx).text
                              : Colors.white.withValues(alpha: 0.7),
                          width: option == color ? 3 : 1.5,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Nenhum número de cartão é guardado: só o apelido, a cor e o fechamento.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: SpendleColors.of(ctx).muted,
                fontSize: 11,
              ),
            ),
            if (card != null) ...[
              const SizedBox(height: 12),
              PillButton(
                label: 'Excluir cartão',
                primary: false,
                icon: SpendleIcons.trash,
                onPressed: () => Navigator.of(ctx).pop('delete'),
              ),
            ],
            DialogActions(
              okLabel: 'Salvar',
              okEnabled: valid,
              onOk: () {
                if (valid) Navigator.of(ctx).pop('save');
              },
            ),
          ],
        );
      },
    ),
  );

  final text = name.text.trim();
  final day = int.tryParse(closing.text.trim()) ?? 1;
  name.dispose();
  closing.dispose();
  if (!context.mounted || result == null) return;

  if (result == 'delete' && card != null) {
    if (!await confirmDelete(
          context,
          card.name.isEmpty ? 'Cartão' : card.name,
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

  final saved = (card ?? SpendleCard(id: newId(), name: '', position: position))
      .copyWith(
        name: text.isEmpty ? 'Meu cartão' : text,
        color: color,
        closingDay: day.clamp(1, 31),
      );
  await runGuarded(context, () => repo.cards.upsert(saved));
}
