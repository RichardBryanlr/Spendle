import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/card_brands.dart';
import '../../core/i18n.dart';
import '../../core/money.dart';
import '../../data/models/models.dart';
import '../../state/providers.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/glass.dart';
import '../../ui/widgets/spendle_widgets.dart';
import '../cards/card_carousel.dart';
import '../cards/card_editor.dart';
import 'voucher_form.dart';
import 'voucher_uses.dart';

/// Cor do cartão do vale: a que a pessoa escolheu ou uma padrão pela ordem
/// do vale na lista.
int voucherCardColor(Voucher v, int index) =>
    v.color ?? classicCardColors[index % classicCardColors.length];

/// Sombra do letreiro: só no branco, para destacar do fundo. No escuro ela
/// borraria a letra.
List<Shadow> _textShadow(Color text, Color shadowColor) => text == cardDarkText
    ? const <Shadow>[]
    : [
        Shadow(color: shadowColor.withValues(alpha: 0.6), blurRadius: 4),
        // Uma sombra curta, logo embaixo da letra, para o branco ficar
        // nítido também em cores vivas médias, como laranja.
        Shadow(
          color: Colors.black.withValues(alpha: 0.22),
          offset: const Offset(0, 0.8),
          blurRadius: 1.2,
        ),
      ];

/// Desenho do cartão de um vale, no mesmo jeito dos cartões de crédito
/// ([CardFace]): gradiente, brilho, chip e, quando o vale tem uma segunda
/// cor, uma faixa dela em diagonal. Sem logotipo nem marca: só o nome que a
/// pessoa deu, para que serve e quanto sobra no mês.
class VoucherCardFace extends StatelessWidget {
  const VoucherCardFace({
    super.key,
    required this.voucher,
    required this.index,
    required this.spentCents,
    this.color,
    this.accentColor,
    this.useAccent,
    this.plain = false,
    this.roomTopRight = false,
  });

  final Voucher voucher;
  final int index;

  /// Só as cores e o chip, sem textos (o cartão pequeno da lista).
  final bool plain;

  /// Deixa a quina de cima à direita livre para a bolinha do lápis.
  final bool roomTopRight;

  /// Quanto já saiu do vale no mês.
  final int spentCents;

  /// Cores para mostrar no lugar das do vale (a prévia da edição).
  final int? color;
  final int? accentColor;
  final bool? useAccent;

  static const width = CardFace.width;
  static const height = CardFace.height;

  @override
  Widget build(BuildContext context) {
    final base = Color(color ?? voucherCardColor(voucher, index));
    final accentValue = (useAccent ?? voucher.accentColor != null)
        ? (accentColor ?? voucher.accentColor)
        : null;
    final accent = accentValue == null ? null : Color(accentValue);
    final tones = cardTones(base);
    final darker = tones.darker;
    final fg = tones.text;
    final soft = fg.withValues(alpha: fg == cardDarkText ? 0.82 : 0.72);
    final left = voucher.amountCents - spentCents;
    // O letreiro branco ganha uma sombra para destacar; o escuro fica sem,
    // para ficar nítido.
    final shadow = _textShadow(fg, darker);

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
            if (accent != null)
              Positioned.fill(child: CustomPaint(painter: _AccentBand(accent))),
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
            if (!plain)
              Positioned(
                left: 14,
                // Com a faixa, o nome para antes dela.
                right: accent != null ? width * 0.27 : (roomTopRight ? 30 : 14),
                top: 12,
                child: _FittingName(
                  voucher.name.isEmpty ? tr('Vale') : voucher.name,
                  style: TextStyle(
                    color: fg,
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                    shadows: shadow,
                  ),
                ),
              ),
            const Positioned(left: 14, top: 38, child: CardChip()),
            // Embaixo, para que o vale serve à esquerda e o que sobra à
            // direita, numa linha só: o texto da esquerda ocupa só o que o
            // valor deixa, então um nunca passa por cima do outro. Com
            // segunda cor, o valor fica em cima da faixa, com a letra que
            // combina com ela.
            if (!plain)
              Positioned(
                left: 14,
                right: 14,
                bottom: 11,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Align(
                        alignment: Alignment.bottomLeft,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: accent == null
                                ? double.infinity
                                : width * 0.36,
                          ),
                          child: Text(
                            voucherUsesLabel(voucher),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: soft,
                              fontSize: 9,
                              height: 1.2,
                              shadows: shadow,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: width * 0.42),
                      child: _LeftAmount(
                        cents: left,
                        background: accent,
                        faceText: fg,
                        faceShadow: shadow,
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

/// Faixa da segunda cor: o lado direito do cartão, cortado em diagonal
/// (mais estreita em cima, onde fica o nome, e larga embaixo, onde fica o
/// que sobra).
class _AccentBand extends CustomPainter {
  _AccentBand(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final band = Path()
      ..moveTo(w * 0.84, 0)
      ..lineTo(w, 0)
      ..lineTo(w, h)
      ..lineTo(w * 0.40, h)
      ..close();
    final hsl = HSLColor.fromColor(color);
    final deeper = hsl
        .withLightness((hsl.lightness - 0.10).clamp(0.0, 1.0))
        .toColor();
    canvas.drawPath(
      band,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [color, deeper],
        ).createShader(Offset.zero & size),
    );
  }

  @override
  bool shouldRepaint(covariant _AccentBand old) => old.color != color;
}

/// Nome do vale numa linha: diminui um pouco a letra (até 11) para caber
/// inteiro e, se ainda não couber, termina com reticências.
class _FittingName extends StatelessWidget {
  const _FittingName(this.text, {required this.style});

  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        var size = style.fontSize ?? 13;
        while (size > 11) {
          final painter = TextPainter(
            text: TextSpan(
              text: text,
              style: style.copyWith(fontSize: size),
            ),
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context),
            maxLines: 1,
          )..layout();
          final fits = painter.width <= box.maxWidth;
          painter.dispose();
          if (fits) break;
          size -= 0.5;
        }
        return Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: style.copyWith(fontSize: size),
        );
      },
    );
  }
}

/// "Sobra" (ou "Passou") e o valor, na cor de letra que dá para ler em cima
/// de [background].
class _LeftAmount extends StatelessWidget {
  const _LeftAmount({
    required this.cents,
    required this.background,
    required this.faceText,
    required this.faceShadow,
  });

  final int cents;

  /// A segunda cor, quando o valor fica em cima da faixa; null quando fica
  /// no próprio cartão.
  final Color? background;
  final Color faceText;
  final List<Shadow> faceShadow;

  @override
  Widget build(BuildContext context) {
    final band = background;
    final fg = band == null ? faceText : textOn(band);
    final soft = fg.withValues(alpha: fg == cardDarkText ? 0.82 : 0.72);
    final shadow = band == null
        ? faceShadow
        : _textShadow(
            fg,
            HSLColor.fromColor(band)
                .withLightness(
                  (HSLColor.fromColor(band).lightness - 0.2).clamp(0.0, 1.0),
                )
                .toColor(),
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          cents < 0 ? tr('Passou') : tr('Sobra'),
          style: TextStyle(color: soft, fontSize: 9, shadows: shadow),
        ),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerRight,
          child: Text(
            formatCents(cents.abs()),
            maxLines: 1,
            style: TextStyle(
              color: fg,
              fontWeight: FontWeight.bold,
              fontSize: 14,
              shadows: shadow,
            ),
          ),
        ),
      ],
    );
  }
}

/// Fileira de cartões 3D dos vales, no alto da tela dos gastos com vales.
/// Cada cartão inclina para onde o dedo ou o mouse está, como os cartões de
/// crédito da tela inicial. Tocar num cartão abre as cores dele.
class VoucherCardRow extends StatelessWidget {
  const VoucherCardRow({
    super.key,
    required this.vouchers,
    required this.spentByVoucher,
    this.onAdd,
  });

  final List<Voucher> vouchers;

  /// Mostra o cartão "Novo vale" no fim da fila, que chama isto.
  final VoidCallback? onAdd;

  /// Quanto já saiu de cada vale no mês, pelo id do vale.
  final Map<String, int> spentByVoucher;

  @override
  Widget build(BuildContext context) {
    if (vouchers.isEmpty && onAdd == null) return const SizedBox.shrink();
    // Em cima fica o espaço da bolinha do lápis, que passa da quina, e
    // embaixo o da sombra dos cartões, para nada cair sobre o que vem abaixo.
    return SizedBox(
      height: _bubbleRoom + VoucherCardFace.height + _shadowRoom,
      child: LayoutBuilder(
        builder: (context, box) => SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: box.maxWidth),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // O Novo vale vem primeiro, para estar sempre à vista mesmo
                // quando os cartões passam da largura da tela.
                if (onAdd case final add?)
                  Padding(
                    // Desce junto com os cartões, que têm o espaço da
                    // bolinha em cima, para ficarem na mesma linha.
                    padding: const EdgeInsets.only(
                      left: 6,
                      right: 6,
                      top: _bubbleRoom,
                    ),
                    child: _NewVoucherTile(
                      onTap: add,
                      compact: vouchers.isNotEmpty,
                    ),
                  ),
                for (final (i, v) in vouchers.indexed)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: _VoucherCard3D(
                      key: ValueKey('vale-cartao-${v.id}'),
                      voucher: v,
                      index: i,
                      spentCents: spentByVoucher[v.id] ?? 0,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// O cartão "Novo vale", com a altura dos vales e o jeito do "Novo cartão"
/// da tela de cartões. Com vales na fila ele fica estreito ([compact]).
class _NewVoucherTile extends StatelessWidget {
  const _NewVoucherTile({required this.onTap, this.compact = false});

  final VoidCallback onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return Semantics(
      button: true,
      label: tr('Novo vale'),
      excludeSemantics: true,
      child: GestureDetector(
        key: const ValueKey('novo-vale'),
        onTap: onTap,
        child: SizedBox(
          width: compact ? 84 : VoucherCardFace.width,
          height: VoucherCardFace.height,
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
                    tr('Novo vale'),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: c.text, fontSize: 13),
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

class _VoucherCard3D extends ConsumerStatefulWidget {
  const _VoucherCard3D({
    super.key,
    required this.voucher,
    required this.index,
    required this.spentCents,
  });

  final Voucher voucher;
  final int index;
  final int spentCents;

  @override
  ConsumerState<_VoucherCard3D> createState() => _VoucherCard3DState();
}

class _VoucherCard3DState extends ConsumerState<_VoucherCard3D> {
  Offset? _pointer;

  @override
  Widget build(BuildContext context) {
    void edit() => showEditVoucherDialog(
      context,
      ref,
      widget.voucher,
      widget.index,
      spentCents: widget.spentCents,
    );
    final card = Card3D(
      turn: 0,
      pointer: _pointer,
      onPointer: (p) {
        if (p != _pointer) setState(() => _pointer = p);
      },
      child: GestureDetector(
        onTap: edit,
        child: VoucherCardFace(
          voucher: widget.voucher,
          index: widget.index,
          spentCents: widget.spentCents,
          roomTopRight: true,
        ),
      ),
    );
    // A bolinha do lápis fica na quina de cima à direita, um pouco para fora
    // do cartão (por isso o espaço em cima e à direita). Ela fica fora do
    // cartão 3D para o brilho não passar por cima dela.
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: _bubbleRoom, right: _bubbleRoom),
          child: Tooltip(
            message: tr('Editar o {0}', [widget.voucher.name]),
            child: card,
          ),
        ),
        Positioned(
          top: _bubbleRoom + 5 - phoneTapTarget / 2,
          right: _bubbleRoom + 5 - phoneTapTarget / 2,
          child: VoucherEditBubble(
            key: ValueKey('editar-cartao-${widget.voucher.id}'),
            tooltip: tr('Editar o {0}', [widget.voucher.name]),
            onTap: edit,
          ),
        ),
      ],
    );
  }
}

/// Espaço em volta do cartão 3D para a bolinha do lápis passar da quina.
const _bubbleRoom = 12.0;

/// Espaço embaixo dos cartões para a sombra deles (18 de borrão, 8 para
/// baixo) não passar por cima do que vem depois.
const _shadowRoom = 28.0;

/// Bolinha com um lápis, na quina de cada vale em Gerenciar Vales e de cada
/// cartão na tela de vales. O
/// círculo tem 32 px, mas a área de toque tem 44 px, para acertar fácil com
/// o dedo.
class VoucherEditBubble extends StatelessWidget {
  const VoucherEditBubble({
    super.key,
    required this.tooltip,
    required this.onTap,
  });

  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return Semantics(
      button: true,
      label: tooltip,
      excludeSemantics: true,
      child: Tooltip(
        message: tooltip,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: SizedBox(
            width: phoneTapTarget,
            height: phoneTapTarget,
            child: Center(
              child: Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: c.mainButtons,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.7),
                    width: 1.5,
                  ),
                  boxShadow: const [
                    BoxShadow(color: Color(0x33000000), blurRadius: 4),
                  ],
                ),
                alignment: Alignment.center,
                child: SpendleIcon(
                  SpendleIcons.pencil,
                  color: c.icons1,
                  size: 14,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Cartão pequeno do vale, no lugar do número em "Gerenciar Vales". Tocar
/// abre as cores.
class VoucherCardSwatch extends ConsumerWidget {
  const VoucherCardSwatch({
    super.key,
    required this.voucher,
    required this.index,
  });

  final Voucher voucher;
  final int index;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Tooltip(
      message: tr('Escolher as cores do {0}', [voucher.name]),
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: () => showVoucherColorEditor(context, ref, voucher, index),
        child: SizedBox(
          width: 36,
          height: 24,
          child: FittedBox(
            child: VoucherCardFace(
              voucher: voucher,
              index: index,
              spentCents: 0,
              plain: true,
            ),
          ),
        ),
      ),
    );
  }
}

/// Escolher as cores do cartão do vale: a cor do cartão e, se quiser, uma
/// segunda cor numa faixa (como um cartão preto com verde).
Future<void> showVoucherColorEditor(
  BuildContext context,
  WidgetRef ref,
  Voucher voucher,
  int index, {
  int spentCents = 0,
}) async {
  final picked = await showSpendleDialog<(int, int?)>(
    context,
    width: 460,
    builder: (_) => VoucherColorEditor(
      voucher: voucher,
      index: index,
      spentCents: spentCents,
    ),
  );
  if (picked == null || !context.mounted) return;
  final (color, accent) = picked;
  if (color == voucher.color && accent == voucher.accentColor) return;
  await runGuarded(
    context,
    () => ref
        .read(repositoryProvider)
        .vouchers
        .upsert(voucher.withColors(color, accent)),
  );
}

class VoucherColorEditor extends StatefulWidget {
  const VoucherColorEditor({
    super.key,
    required this.voucher,
    required this.index,
    this.spentCents = 0,
  });

  final Voucher voucher;
  final int index;
  final int spentCents;

  @override
  State<VoucherColorEditor> createState() => _VoucherColorEditorState();
}

class _VoucherColorEditorState extends State<VoucherColorEditor> {
  late int _color = voucherCardColor(widget.voucher, widget.index);
  late int _accent =
      widget.voucher.accentColor ??
      classicCardColors[(widget.index + 1) % classicCardColors.length];
  late bool _useAccent = widget.voucher.accentColor != null;

  /// Qual arco-íris está aberto: 0 = nenhum, 1 = cor do cartão, 2 = faixa.
  int _custom = 0;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          tr('Cores do {0}', [widget.voucher.name]),
          textAlign: TextAlign.center,
          style: TextStyle(
            color: c.text,
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 14),
        Center(
          child: SizedBox(
            width: VoucherCardFace.width * 1.3,
            height: VoucherCardFace.height * 1.3,
            child: FittedBox(
              child: VoucherCardFace(
                voucher: widget.voucher,
                index: widget.index,
                spentCents: widget.spentCents,
                color: _color,
                accentColor: _accent,
                useAccent: _useAccent,
              ),
            ),
          ),
        ),
        const SizedBox(height: 18),
        FieldLabel(tr('Cor do cartão'), icon: SpendleIcons.brush),
        ColorGroup(
          key: const ValueKey('vale-cor'),
          title: tr('Escolha uma cor ou toque no arco-íris para criar a sua'),
          colors: classicCardColors,
          selected: _color,
          onPick: (v) => setState(() => _color = v),
          trailing: CustomColorDot(
            open: _custom == 1,
            onTap: () => setState(() => _custom = _custom == 1 ? 0 : 1),
          ),
        ),
        if (_custom == 1)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: CustomColorPicker(
              color: Color(_color),
              onChanged: (col) => setState(() => _color = col.toARGB32()),
            ),
          ),
        const SizedBox(height: 16),
        FieldLabel(tr('Segunda cor'), icon: SpendleIcons.brush),
        ColorGroup(
          key: const ValueKey('vale-segunda-cor'),
          title: tr('Uma faixa em diagonal no cartão. É opcional.'),
          colors: classicCardColors,
          selected: _useAccent ? _accent : -1,
          onPick: (v) => setState(() {
            _accent = v;
            _useAccent = true;
          }),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              CustomColorDot(
                open: _custom == 2,
                onTap: () => setState(() {
                  _custom = _custom == 2 ? 0 : 2;
                  _useAccent = true;
                }),
              ),
              const SizedBox(width: 8),
              _NoAccentDot(
                selected: !_useAccent,
                onTap: () => setState(() {
                  _useAccent = false;
                  if (_custom == 2) _custom = 0;
                }),
              ),
            ],
          ),
        ),
        if (_custom == 2)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: CustomColorPicker(
              color: Color(_accent),
              onChanged: (col) => setState(() {
                _accent = col.toARGB32();
                _useAccent = true;
              }),
            ),
          ),
        DialogActions(
          okLabel: tr('Salvar'),
          onOk: () =>
              Navigator.of(context).pop((_color, _useAccent ? _accent : null)),
        ),
      ],
    );
  }
}

/// Bolinha "sem segunda cor".
class _NoAccentDot extends StatelessWidget {
  const _NoAccentDot({required this.selected, required this.onTap});

  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return Semantics(
      button: true,
      selected: selected,
      label: tr('Sem segunda cor'),
      child: Tooltip(
        message: tr('Sem segunda cor'),
        child: GestureDetector(
          key: const ValueKey('vale-sem-segunda-cor'),
          onTap: onTap,
          child: Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: c.fieldFill,
              border: Border.all(
                color: selected ? c.strong : c.fieldBorder,
                width: selected ? 3 : 1.5,
              ),
            ),
            child: Icon(Icons.block, size: 16, color: c.muted),
          ),
        ),
      ),
    );
  }
}
