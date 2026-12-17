import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/card_brands.dart';
import '../../data/models/models.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/spendle_widgets.dart';
import 'card_carousel.dart';
import '../tutorial/tutorial.dart';
import '../../core/i18n.dart';

/// Formulário do cartão: prévia grande, bancos, apelido, fechamento e cor.
class CardEditorForm extends StatefulWidget {
  const CardEditorForm({
    super.key,
    required this.name,
    required this.closing,
    required this.color,
    required this.editing,
  });

  final TextEditingController name;
  final TextEditingController closing;

  /// Cor escolhida (ARGB). Quem abriu o formulário lê o valor no fim.
  final ValueNotifier<int> color;
  final bool editing;

  @override
  State<CardEditorForm> createState() => _CardEditorFormState();
}

class _CardEditorFormState extends State<CardEditorForm> {
  /// A pessoa escolheu uma cor com a mão: o apelido não troca mais a cor.
  late bool _colorPicked = widget.editing;

  /// Apelido que o app preencheu ao tocar num banco. Se a pessoa não mexeu
  /// nele, tocar em outro banco troca o apelido também.
  String? _autoName;
  bool _custom = false;

  /// Banco escolhido nas opções prontas (ou reconhecido no apelido). Fica
  /// marcado mesmo que a pessoa troque a cor do cartão.
  late CardBrand? _bank = brandForNickname(widget.name.text);

  int get _color => widget.color.value;
  set _color(int v) => setState(() => widget.color.value = v);

  int get _day => int.tryParse(widget.closing.text.trim()) ?? 0;
  bool get _validDay => _day >= 1 && _day <= 31;

  CardBrand? get _brand => brandForNickname(widget.name.text);

  void _pickBank(CardBrand brand) {
    HapticFeedback.selectionClick();
    final next = nicknameForBank(
      current: widget.name.text,
      bank: brand,
      previous: _bank,
      autoName: _autoName,
    );
    if (next != null) {
      widget.name.text = next;
      if (next == brand.name) _autoName = next;
    }
    _bank = brand;
    _colorPicked = false;
    _custom = false;
    _color = brand.color;
  }

  void _onName(String text) {
    final brand = brandForNickname(text);
    if (brand != null) _bank = brand;
    if (!_colorPicked && brand != null && brand.color != _color) {
      _color = brand.color;
    } else {
      setState(() {});
    }
  }

  void _pickColor(int value) {
    HapticFeedback.selectionClick();
    _colorPicked = true;
    _color = value;
  }

  void _stepDay(int delta) {
    HapticFeedback.selectionClick();
    final day = _validDay ? _day : 1;
    final next = ((day - 1 + delta) % 31 + 31) % 31 + 1;
    setState(() => widget.closing.text = '$next');
  }

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final nick = widget.name.text.trim();
    final preview = SpendleCard(
      id: '',
      name: nick.isEmpty ? tr('Meu cartão') : nick,
      color: _color,
      closingDay: _validDay ? _day : 1,
    );
    final brand = _brand;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!widget.editing) TipBubble.single(SpendleTip.cards),
        Center(
          child: SizedBox(
            width: CardFace.width * 1.3,
            height: CardFace.height * 1.3,
            child: FittedBox(
              child: TweenAnimationBuilder<Color?>(
                tween: ColorTween(end: Color(_color)),
                duration: const Duration(milliseconds: 260),
                builder: (context, color, _) => CardFace(
                  card: preview.copyWith(color: color?.toARGB32()),
                  amountCents: 0,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 18),
        FieldLabel(tr('Banco'), icon: SpendleIcons.card),
        SizedBox(
          height: 44,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: cardBrands.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, i) {
              final b = cardBrands[i];
              return _BankChip(
                brand: b,
                selected: _bank?.name == b.name,
                onTap: () => _pickBank(b),
              );
            },
          ),
        ),
        const SizedBox(height: 14),
        FieldLabel(
          tr('Apelido'),
          icon: SpendleIcons.pencil,
          trailing: brand != null ? tr('Banco: {0}', [brand.name]) : null,
        ),
        PillTextField(
          controller: widget.name,
          hint: tr('Ex.: Nubank, Inter, Itaú'),
          autofocus: false,
          onChanged: _onName,
        ),
        const SizedBox(height: 14),
        FieldLabel(tr('Fechamento da fatura'), icon: SpendleIcons.receipt),
        _DayStepper(day: _validDay ? _day : null, onStep: _stepDay),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
          child: Text(
            tr(
              'Compras feitas a partir desse dia entram na fatura do mês seguinte.',
            ),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: c.text.withValues(alpha: 0.7),
              fontSize: 11,
            ),
          ),
        ),
        const SizedBox(height: 14),
        FieldLabel(tr('Cor'), icon: SpendleIcons.brush),
        ColorGroup(
          title: tr('Escolha uma cor ou toque no arco-íris para criar a sua'),
          colors: classicCardColors,
          selected: _color,
          onPick: _pickColor,
          trailing: CustomColorDot(
            open: _custom,
            onTap: () => setState(() => _custom = !_custom),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          child: _custom
              ? Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: CustomColorPicker(
                    color: Color(_color),
                    onChanged: (col) {
                      _colorPicked = true;
                      _color = col.toARGB32();
                    },
                  ),
                )
              : const SizedBox(width: double.infinity),
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.lock_outline, size: 13, color: c.muted),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                tr(
                  'Nenhum número de cartão é guardado: só o apelido, a cor e o fechamento.',
                ),
                textAlign: TextAlign.center,
                style: TextStyle(color: c.muted, fontSize: 11),
              ),
            ),
          ],
        ),
        if (widget.editing) ...[
          const SizedBox(height: 12),
          PillButton(
            label: tr('Excluir cartão'),
            primary: false,
            icon: SpendleIcons.trash,
            onPressed: () => Navigator.of(context).pop('delete'),
          ),
        ],
        DialogActions(
          okLabel: tr('Salvar'),
          okEnabled: _validDay,
          onOk: () {
            if (_validDay) Navigator.of(context).pop('save');
          },
        ),
      ],
    );
  }
}

/// Apelido depois de tocar num banco pronto, ou `null` para manter o atual.
///
/// Troca quando o apelido está vazio, é o que o app preencheu ou é só o nome
/// de um banco. Num apelido que leva o nome do banco anterior ("Nubank
/// Black"), troca só o nome do banco ("Itaú Black"). Um apelido próprio
/// ("Cartão da Ana") fica como está.
String? nicknameForBank({
  required String current,
  required CardBrand bank,
  CardBrand? previous,
  String? autoName,
}) {
  final text = current.trim();
  String plain(String v) => v.trim().toLowerCase();
  if (text.isEmpty ||
      text == autoName ||
      cardBrands.any((b) => plain(b.name) == plain(text))) {
    return bank.name;
  }
  if (previous != null && previous.name != bank.name) {
    final at = text.toLowerCase().indexOf(previous.name.toLowerCase());
    if (at >= 0) {
      return text.replaceRange(at, at + previous.name.length, bank.name);
    }
  }
  return null;
}

/// O texto escuro dos cartões.
const cardDarkText = Color(0xFF1B1B1B);

/// Contraste entre duas cores, de 1 (iguais) a 21 (preto e branco).
double colorContrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  return (la > lb ? la + 0.05 : lb + 0.05) / (la > lb ? lb + 0.05 : la + 0.05);
}

/// Texto escuro ou branco, o que tiver mais contraste com [bg].
Color textOn(Color bg) =>
    colorContrast(cardDarkText, bg) > colorContrast(Colors.white, bg)
    ? cardDarkText
    : Colors.white;

/// O fim do gradiente de um cartão de cor [base] e a cor do texto dele.
/// O texto (escuro ou branco) é o que fica mais nítido no cartão todo, do
/// canto claro ao escuro. Com texto escuro o gradiente escurece menos, para
/// o valor, que fica no canto escuro, continuar nítido em cores vivas como
/// laranja e amarelo.
({Color darker, Color text}) cardTones(Color base) {
  final hsl = HSLColor.fromColor(base);
  Color darken(double by) =>
      hsl.withLightness((hsl.lightness - by).clamp(0.0, 1.0)).toColor();
  final deep = darken(0.14);
  final gentle = darken(0.07);
  final white = colorContrast(Colors.white, base);
  final dark = [
    colorContrast(cardDarkText, base),
    colorContrast(cardDarkText, gentle),
  ].reduce((a, b) => a < b ? a : b);
  return dark > white
      ? (darker: gentle, text: cardDarkText)
      : (darker: deep, text: Colors.white);
}

class _BankChip extends StatelessWidget {
  const _BankChip({
    required this.brand,
    required this.selected,
    required this.onTap,
  });

  final CardBrand brand;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final color = Color(brand.color);
    final fg = textOn(color);
    return Semantics(
      button: true,
      selected: selected,
      label: brand.name,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: selected ? color : c.fieldFill,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: selected ? c.strong : c.fieldBorder,
              width: selected ? 2.4 : 1.2,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Escolhido: a bolinha vira um visto.
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  color: selected ? fg : color,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: selected ? fg : Colors.white,
                    width: 1.5,
                  ),
                ),
                child: selected
                    ? Icon(Icons.check_rounded, size: 13, color: color)
                    : null,
              ),
              const SizedBox(width: 8),
              Text(
                brand.name,
                style: TextStyle(
                  color: selected ? fg : c.onField,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "−  dia 10  +": muda o dia de fechamento sem precisar do teclado.
class _DayStepper extends StatelessWidget {
  const _DayStepper({required this.day, required this.onStep});

  final int? day;
  final ValueChanged<int> onStep;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final h = pillHeight(context, 40);
    Widget button(IconData icon, int delta, String label) => Semantics(
      button: true,
      label: label,
      child: Material(
        color: c.mainButtons,
        shape: CircleBorder(side: c.edgeSide(c.mainButtons)),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: () => onStep(delta),
          child: SizedBox(
            width: h - 8,
            height: h - 8,
            child: Icon(icon, color: c.icons1, size: 20),
          ),
        ),
      ),
    );
    return Container(
      height: h,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      decoration: BoxDecoration(
        color: c.fieldFill,
        borderRadius: BorderRadius.circular(h / 2),
        border: Border.all(color: c.fieldBorder, width: 1.2),
      ),
      child: Row(
        children: [
          button(Icons.remove, -1, tr('Dia anterior')),
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 150),
              child: Text(
                day == null ? tr('Escolha o dia') : tr('Todo dia {0}', [day]),
                key: ValueKey(day),
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: c.onField,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          button(Icons.add, 1, tr('Próximo dia')),
        ],
      ),
    );
  }
}

class ColorGroup extends StatelessWidget {
  const ColorGroup({
    super.key,
    required this.title,
    required this.colors,
    required this.selected,
    required this.onPick,
    this.trailing,
  });

  final String title;
  final List<int> colors;
  final int selected;
  final ValueChanged<int> onPick;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 6, bottom: 6),
          child: Text(
            tr(title),
            style: TextStyle(
              color: c.text.withValues(alpha: 0.75),
              fontSize: 12,
            ),
          ),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final value in colors)
              ColorDot(
                color: Color(value),
                selected: value == selected,
                onTap: () => onPick(value),
              ),
            ?trailing,
          ],
        ),
      ],
    );
  }
}

class ColorDot extends StatelessWidget {
  const ColorDot({
    super.key,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final dot = GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(
            color: selected ? c.strong : Colors.white.withValues(alpha: 0.8),
            width: selected ? 3 : 1.5,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.12),
              blurRadius: 4,
              offset: const Offset(0, 1),
            ),
          ],
        ),
        child: selected
            ? Icon(Icons.check, size: 18, color: textOn(color))
            : null,
      ),
    );
    return Semantics(
      button: true,
      selected: selected,
      label: tr('Cor'),
      child: dot,
    );
  }
}

/// Bolinha com o arco-íris que abre a cor personalizada.
class CustomColorDot extends StatelessWidget {
  const CustomColorDot({super.key, required this.open, required this.onTap});

  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return Semantics(
      button: true,
      label: tr('Cor personalizada'),
      child: Tooltip(
        message: tr('Cor personalizada'),
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const SweepGradient(
                colors: [
                  Color(0xFFFF0040),
                  Color(0xFFFFD000),
                  Color(0xFF00D060),
                  Color(0xFF00A0FF),
                  Color(0xFF8000FF),
                  Color(0xFFFF0040),
                ],
              ),
              border: Border.all(
                color: open ? c.strong : Colors.white.withValues(alpha: 0.8),
                width: open ? 3 : 1.5,
              ),
            ),
            child: const Icon(Icons.colorize, size: 16, color: Colors.white),
          ),
        ),
      ),
    );
  }
}

/// Cor personalizada: uma barra com todas as cores (matiz), outra de apagada
/// a viva (saturação) e outra do claro ao escuro. Arrastar ou tocar nas
/// barras muda a cor.
class CustomColorPicker extends StatelessWidget {
  const CustomColorPicker({
    super.key,
    required this.color,
    required this.onChanged,
  });

  final Color color;
  final ValueChanged<Color> onChanged;

  @override
  Widget build(BuildContext context) {
    final hsl = HSLColor.fromColor(color);
    final saturation = hsl.saturation;
    // Ao escolher a cor partindo de um cinza, ela já vem viva.
    final hueSaturation = saturation < 0.15 ? 0.85 : saturation;
    final mid = hsl.lightness.clamp(0.3, 0.7);
    return Column(
      children: [
        _GradientSlider(
          label: tr('Cor'),
          value: hsl.hue / 360,
          colors: [
            for (var h = 0; h <= 360; h += 30)
              HSLColor.fromAHSL(1, h.toDouble(), 1, 0.5).toColor(),
          ],
          onChanged: (v) => onChanged(
            HSLColor.fromAHSL(
              1,
              (v * 360).clamp(0, 359.9),
              hueSaturation,
              hsl.lightness.clamp(0.12, 0.88),
            ).toColor(),
          ),
        ),
        const SizedBox(height: 10),
        _GradientSlider(
          label: tr('Apagada ou viva'),
          value: saturation,
          colors: [
            HSLColor.fromAHSL(1, hsl.hue, 0, mid).toColor(),
            HSLColor.fromAHSL(1, hsl.hue, 1, mid).toColor(),
          ],
          onChanged: (v) => onChanged(
            HSLColor.fromAHSL(1, hsl.hue, v, hsl.lightness).toColor(),
          ),
        ),
        const SizedBox(height: 10),
        _GradientSlider(
          label: tr('Claro ou escuro'),
          value: 1 - hsl.lightness,
          colors: [
            HSLColor.fromAHSL(1, hsl.hue, saturation, 0.92).toColor(),
            HSLColor.fromAHSL(1, hsl.hue, saturation, 0.5).toColor(),
            HSLColor.fromAHSL(1, hsl.hue, saturation, 0.08).toColor(),
          ],
          onChanged: (v) => onChanged(
            HSLColor.fromAHSL(
              1,
              hsl.hue,
              saturation,
              (1 - v).clamp(0.06, 0.94),
            ).toColor(),
          ),
        ),
      ],
    );
  }
}

class _GradientSlider extends StatelessWidget {
  const _GradientSlider({
    required this.label,
    required this.value,
    required this.colors,
    required this.onChanged,
  });

  final String label;
  final double value;
  final List<Color> colors;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return Semantics(
      slider: true,
      label: label,
      value: '${(value * 100).round()}%',
      child: LayoutBuilder(
        builder: (context, box) {
          void update(Offset p) =>
              onChanged((p.dx / box.maxWidth).clamp(0.0, 1.0));
          const h = 30.0;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) => update(d.localPosition),
            onHorizontalDragUpdate: (d) => update(d.localPosition),
            child: SizedBox(
              height: h,
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.centerLeft,
                children: [
                  Container(
                    height: 18,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(9),
                      gradient: LinearGradient(colors: colors),
                      border: Border.all(color: c.fieldBorder),
                    ),
                  ),
                  Positioned(
                    left: (value.clamp(0.0, 1.0) * box.maxWidth) - h / 2,
                    child: Container(
                      width: h,
                      height: h,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white,
                        border: Border.all(color: c.strong, width: 2.5),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.2),
                            blurRadius: 6,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
