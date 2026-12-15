import 'dart:ui' show PointerDeviceKind;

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
            final opacity = 1 - distance * 0.45;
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
