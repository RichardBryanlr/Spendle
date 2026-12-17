/// Peças visuais do Spendle, copiadas do protótipo PySide6:
/// botões redondos de 36 px, "pílulas" de valor, campos cinza arredondados,
/// diálogos brancos com fundo desfocado e os ícones SVG originais.
library;

export 'illustrations.dart';

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/money.dart';
import '../../core/month_summary.dart';
import '../../core/year_month.dart';
import '../../state/providers.dart';
import '../platform/desktop_window.dart';
import '../platform/device_kind.dart';
import '../theme/spendle_theme.dart';
import 'desktop_scope.dart';
import 'desktop_title_bar.dart';
import 'glass.dart';
import 'illustrations.dart';
import 'month_swipe.dart';
import 'motion.dart';
import 'rename_focus.dart';
import 'sheet.dart';
import '../../core/i18n.dart';
import '../../data/friendly_error.dart';

export 'rename_focus.dart';
export 'motion.dart';
export 'month_swipe.dart';
export 'sheet.dart' show SheetHost;

// ---------------------------------------------------------------------------
// Ícones
// ---------------------------------------------------------------------------

enum SpendleIcons {
  addMoney('add_money'),
  barcode('barcode'),
  book('book'),
  briefcase('briefcase'),
  brush('brush'),
  card('card'),
  check('check'),
  copy('copy'),
  downArrow('down_arrow'),
  gear('gear'),
  globe('globe'),
  heart('heart'),
  house('house'),
  key('key'),
  leftArrow('left_arrow'),
  logout('logout'),
  minimize('minimize'),
  openDownArrow('open_down_arrow'),
  openRightArrow('open_right_arrow'),
  pencil('pencil'),
  people('people'),
  pix('pix'),
  plus('plus'),
  receipt('receipt'),
  rightArrow('right_arrow'),
  shield('shield'),
  shopcart('shopcart'),
  shoppingBasket('shopping_basket'),
  sparkle('sparkle'),
  trash('trash'),
  user('user'),
  wishList('wish_list'),
  x('x');

  const SpendleIcons(this.file);
  final String file;
  String get asset => 'assets/icons/$file.svg';
}

/// Ícone SVG original, recolorido (equivalente ao `recolor_svg` do protótipo).
class SpendleIcon extends StatelessWidget {
  const SpendleIcon(
    this.icon, {
    super.key,
    required this.color,
    this.size = 16,
  });

  final SpendleIcons icon;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => SvgPicture.asset(
    icon.asset,
    width: size,
    height: size,
    colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
  );
}

// ---------------------------------------------------------------------------
// Botões
// ---------------------------------------------------------------------------

/// Celular: o app ocupa a tela toda (sem a moldura do desktop). Aqui os
/// botões ficam maiores, para o dedo acertar sem esforço, e as linhas das
/// listas usam duas linhas para o nome caber inteiro.
bool isPhoneLayout(BuildContext context) =>
    !SpendleFrame.isFramed(MediaQuery.sizeOf(context));

/// App de celular de verdade: Android ou iOS com a tela toda (sem a moldura
/// de desktop). Aqui o Spendle usa a barra de navegação embaixo, painéis que
/// sobem de baixo e linhas que abrem ao toque. O computador (mesmo numa
/// janela estreita) e o tablet continuam com o layout de janela flutuante.
bool isMobileApp(BuildContext context) =>
    isMobileDevice && isPhoneLayout(context);

/// Abre uma tela por cima da atual. No celular ela entra deslizando e dá
/// para voltar com o gesto do sistema; no computador aparece com um fade,
/// como antes.
Future<T?> pushScreen<T>(BuildContext context, Widget screen) {
  if (isMobileApp(context)) {
    return Navigator.of(context)
        .push<T>(MaterialPageRoute(builder: (_) => screen));
  }
  // Tela larga do computador: a tela nova abre à direita do menu lateral,
  // que continua à mostra (também quando ela é aberta pelo próprio menu).
  final desktop = DesktopScope.maybeOf(context)?.navigator.currentState;
  return (desktop ?? Navigator.of(context)).push<T>(
    PageRouteBuilder(
      pageBuilder: (_, _, _) => screen,
      transitionsBuilder: (_, anim, _, child) =>
          FadeTransition(opacity: anim, child: child),
    ),
  );
}

/// Menor área de toque no celular. A Apple recomenda 44 pt e o Google 48 dp;
/// 44 cabe nas linhas sem apertar o nome.
const phoneTapTarget = 44.0;

/// Botão redondo roxo com ícone branco (engrenagem, carrinho, +, X...).
class CircleIconButton extends StatelessWidget {
  const CircleIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.size = 36,
    this.iconSize = 16,
  });

  final SpendleIcons icon;
  final VoidCallback? onPressed;
  final String? tooltip;
  final double size;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final phone = isPhoneLayout(context);
    final side = phone ? math.max(size, phoneTapTarget) : size;
    final button = Material(
      color: c.mainButtons,
      shape: CircleBorder(side: c.edgeSide(c.mainButtons)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPressed,
        hoverColor: c.mainButtonsHover,
        child: SizedBox(
          width: side,
          height: side,
          child: Center(
            child: SpendleIcon(
              icon,
              color: c.icons1,
              size: phone ? iconSize + 2 : iconSize,
            ),
          ),
        ),
      ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip!, child: button);
  }
}

/// Ícone sem fundo, usado nas linhas (engrenagem da linha, lixeira).
/// Telas de celular estreitas (≤ 400 px): linhas usam colunas mais justas
/// para sobrar espaço para o nome.
bool isCompactWidth(BuildContext context) =>
    MediaQuery.sizeOf(context).width <= 400;

class GhostIconButton extends StatelessWidget {
  const GhostIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.color,
    this.size = 30,
  });

  final SpendleIcons icon;
  final VoidCallback? onPressed;
  final String? tooltip;
  final Color? color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final phone = isPhoneLayout(context);
    final side = phone ? math.max(size, phoneTapTarget) : size;
    final button = InkResponse(
      onTap: onPressed,
      radius: side / 2,
      child: SizedBox(
        width: side,
        height: side,
        child: Center(
          child: SpendleIcon(
            icon,
            color: color ?? c.icons2,
            size: phone ? 18 : 16,
          ),
        ),
      ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip!, child: button);
  }
}

/// Botão em pílula. [primary] = roxo com texto branco; senão cinza com texto
/// roxo (como "Cancelar").
class PillButton extends StatelessWidget {
  const PillButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.primary = true,
    this.icon,
    this.height = 40,
    this.background,
    this.bold = false,
    this.fontSize = 14,
    this.foreground,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool primary;
  final SpendleIcons? icon;
  final double height;
  final Color? background;
  final bool bold;
  final double fontSize;

  /// Cor do texto e do ícone. Sem ela, segue [primary]. Botões de excluir
  /// (fundo vermelho) usam branco, porque a cor dos ícones de alguns temas
  /// (o lima do "Musgo e lima") quase some no vermelho.
  final Color? foreground;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final bg = background ?? (primary ? c.mainButtons : c.fieldFill);
    final fg = foreground ?? (primary ? c.icons1 : c.onField);
    // No celular o botão fica 8 px mais alto. Texto que não cabe numa linha
    // quebra para a segunda e o botão cresce, em vez de cortar o texto.
    final h = isPhoneLayout(context) ? height + 8 : height;
    // O botão secundário ganha uma borda fina, para não sumir no vidro.
    final outlined = !primary && background == null;
    return Material(
      color: bg,
      shape: StadiumBorder(
        side: outlined
            ? BorderSide(color: c.fieldBorder, width: 1.2)
            : (background == null ? c.edgeSide(bg) : BorderSide.none),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPressed,
        hoverColor: primary ? c.mainButtonsHover : null,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: h),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[
                    SpendleIcon(icon!, color: fg, size: 14),
                    const SizedBox(width: 6),
                  ],
                  Flexible(
                    child: Text(
                      tr(label),
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: fg,
                        fontSize: fontSize,
                        height: 1.2,
                        fontWeight: bold ? FontWeight.bold : FontWeight.w500,
                      ),
                    ),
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

// ---------------------------------------------------------------------------
// Pílulas de valor
// ---------------------------------------------------------------------------

/// Pílula de valor (Fatura, Saldo, Salário...). Fica vermelha quando
/// negativa, como o campo de reserva do protótipo.
class ValuePill extends StatelessWidget {
  const ValuePill({
    super.key,
    required this.cents,
    this.primary = true,
    this.accent = false,
    this.dotColor,
    this.trailing,
    this.width = 150,
    this.height = 32,
    this.onTap,
  });

  final int cents;
  final bool primary;

  /// Usa a cor de destaque do tema (pílula de Saldo).
  final bool accent;
  final Color? dotColor;
  final Widget? trailing;
  final double width;
  final double height;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final negative = cents < 0;
    final bg = negative
        ? SpendleColors.dangerBg
        : (accent ? c.accent : (primary ? c.salaryBg : c.fieldFill));
    final fg = negative
        ? SpendleColors.dangerText
        : (accent ? c.onAccent : (primary ? c.salaryText : c.onField));
    final h = pillHeight(context, height);
    // A pílula de Saldo tem cor clara, perto da do fundo: uma borda fina,
    // num tom mais escuro da própria cor, dá o contraste sem pesar. As
    // secundárias (Reserva Livre, No carrinho) levam uma borda fina na cor
    // do tema, pelo mesmo motivo.
    final side = negative
        // Contorno no vermelho do status, para a pílula se destacar do fundo.
        ? BorderSide(
            color: SpendleColors.danger.withValues(alpha: 0.7),
            width: 1.4,
          )
        : accent
        ? BorderSide(
            color: c.brightness == Brightness.dark
                ? c.mainButtons
                : SpendleColors.edgeTone(c.accent),
            width: 1.2,
          )
        : primary
        ? c.edgeSide(bg)
        : BorderSide(color: c.fieldBorder, width: 1.2);
    return Material(
      color: bg,
      shape: StadiumBorder(side: side),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: width,
            minHeight: h,
            maxHeight: h,
          ),
          child: SizedBox(
            width: double.infinity,
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (dotColor != null)
                  Positioned(
                    left: 9,
                    child: Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: dotColor,
                        shape: BoxShape.circle,
                        // Um brilho suave na própria cor destaca a bolinha
                        // do fundo em qualquer tema, sem trazer outra cor.
                        boxShadow: [
                          BoxShadow(
                            color: dotColor!.withValues(alpha: 0.6),
                            blurRadius: 5,
                            spreadRadius: 1.5,
                          ),
                        ],
                      ),
                    ),
                  ),
                // O valor nunca passa por baixo da bolinha nem do botão do
                // lado: se a pílula ficar estreita, ele diminui um pouco em
                // vez de ser cortado.
                Padding(
                  padding: EdgeInsets.only(
                    left: dotColor == null ? 10 : 24,
                    right: trailing == null ? 10 : h - 2,
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: CountingCents(
                      cents: cents,
                      format: formatCents,
                      builder: (context, text) => Text(
                        tr(text),
                        maxLines: 1,
                        style: TextStyle(color: fg, fontSize: 15),
                      ),
                    ),
                  ),
                ),
                if (trailing != null) Positioned(right: 3, child: trailing!),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Altura das pílulas de valor: 8 px a mais no celular.
double pillHeight(BuildContext context, [double base = 32]) =>
    isPhoneLayout(context) ? base + 8 : base;

/// Título em negrito em cima de um widget (ex.: "Fatura" sobre a pílula).
class Labeled extends StatelessWidget {
  const Labeled({
    super.key,
    required this.label,
    required this.child,
    this.info,
  });

  final String label;
  final Widget child;

  /// Botão (i) ao lado do rótulo. Ocupa só a altura do texto, para a pílula
  /// não descer em relação à do outro lado.
  final Widget? info;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final text = Text(
      tr(label),
      style: TextStyle(
        color: c.text,
        fontWeight: FontWeight.bold,
        fontSize: 14,
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (info == null)
          text
        else
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(child: text),
              SizedBox(
                width: 22,
                height: 18,
                child: OverflowBox(maxWidth: 36, maxHeight: 36, child: info),
              ),
            ],
          ),
        const SizedBox(height: 4),
        child,
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Campos
// ---------------------------------------------------------------------------

/// Formata enquanto digita, como o campo do protótipo: cada dígito entra
/// pela direita (R$ 0,01 → R$ 0,12 → R$ 1,23), não importa onde o cursor
/// esteja; apagar remove o último dígito.
class MoneyInputFormatter extends TextInputFormatter {
  static String _digits(String s) => s.replaceAll(RegExp(r'\D'), '');

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final oldDigits = _digits(oldValue.text);
    final sel = oldValue.selection;
    final allSelected =
        sel.isValid &&
        sel.start == 0 &&
        sel.end == oldValue.text.length &&
        sel.end > 0;
    String digits;
    if (newValue.text.length >= oldValue.text.length || allSelected) {
      // Inserção (ou colagem): pega só o que foi digitado agora.
      final start = sel.isValid
          ? sel.start.clamp(0, newValue.text.length)
          : oldValue.text.length;
      final insertedLen =
          newValue.text.length -
          oldValue.text.length +
          (sel.isValid ? sel.end - sel.start : 0);
      final end = (start + insertedLen).clamp(start, newValue.text.length);
      final inserted = _digits(newValue.text.substring(start, end));
      digits = allSelected ? inserted : oldDigits + inserted;
    } else {
      // Apagou algo: remove o último dígito.
      digits = oldDigits.isEmpty
          ? ''
          : oldDigits.substring(0, oldDigits.length - 1);
    }
    digits = digits.replaceFirst(RegExp(r'^0+'), '');
    if (digits.length > 13) digits = digits.substring(0, 13);
    final text = formatCents(digits.isEmpty ? 0 : int.parse(digits));
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}

/// Formata datas como dd/MM/aaaa enquanto digita.
class DateInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final digits = newValue.text.replaceAll(RegExp(r'\D'), '');
    final d = digits.length > 8 ? digits.substring(0, 8) : digits;
    final b = StringBuffer();
    for (var i = 0; i < d.length; i++) {
      if (i == 2 || i == 4) b.write('/');
      b.write(d[i]);
    }
    final text = b.toString();
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}

/// Lê "dd/MM/aaaa"; null se inválida.
DateTime? parseBrDate(String text) {
  final m = RegExp(r'^(\d{2})/(\d{2})/(\d{4})$').firstMatch(text.trim());
  if (m == null) return null;
  final day = int.parse(m[1]!),
      month = int.parse(m[2]!),
      year = int.parse(m[3]!);
  final date = DateTime(year, month, day);
  if (date.year != year || date.month != month || date.day != day) return null;
  return date;
}

String formatBrDate(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

/// Campo cinza em pílula, texto centralizado (diálogos e formulários).
class PillTextField extends StatelessWidget {
  const PillTextField({
    super.key,
    required this.controller,
    this.hint,
    this.keyboardType,
    this.inputFormatters,
    this.autofocus = false,
    this.error = false,
    this.onChanged,
    this.onSubmitted,
    this.height = 44,
    this.textAlign = TextAlign.center,
    this.obscureText = false,
  });

  final TextEditingController controller;
  final String? hint;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final bool autofocus;
  final bool error;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final double height;
  final TextAlign textAlign;
  final bool obscureText;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final height = isPhoneLayout(context) ? this.height + 4 : this.height;
    final radius = BorderRadius.circular(height / 2);
    final compact = isCompactWidth(context);
    final fontSize = compact ? 14.0 : 15.0;
    // Padding vertical calculado pela altura, para o texto ficar centrado
    // também nos campos baixos (36 px) sem ser cortado.
    final vPad = ((height - fontSize * 1.35) / 2).clamp(0.0, 14.0);
    // O espaço dos lados diminui em campos estreitos, para o texto (uma
    // data, um valor) caber inteiro em vez de ser cortado.
    return LayoutBuilder(
      builder: (context, box) {
        final narrow = box.maxWidth < 130;
        return SizedBox(
          height: height,
          child: _field(
            c,
            radius,
            fontSize,
            vPad,
            narrow ? 6 : (compact ? 8 : 16),
          ),
        );
      },
    );
  }

  Widget _field(
    SpendleColors c,
    BorderRadius radius,
    double fontSize,
    double vPad,
    double hPad,
  ) => TextField(
    controller: controller,
    autofocus: autofocus,
    keyboardType: keyboardType,
    inputFormatters: inputFormatters,
    textAlign: textAlign,
    textAlignVertical: TextAlignVertical.center,
    obscureText: obscureText,
    onChanged: onChanged,
    onSubmitted: onSubmitted,
    style: TextStyle(color: c.text, fontSize: fontSize),
    decoration: InputDecoration(
      hintText: trOrNull(hint),
      hintStyle: TextStyle(color: c.onField.withValues(alpha: 0.6)),
      filled: true,
      fillColor: c.fieldFill,
      isCollapsed: true,
      // A Comfortaa desenha as letras um pouco acima do meio da linha;
      // 2 px a mais em cima deixam o texto centralizado no campo.
      contentPadding: EdgeInsets.fromLTRB(
        hPad,
        vPad + 2,
        hPad,
        math.max(0, vPad - 2),
      ),
      border: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: error
            ? const BorderSide(color: SpendleColors.danger)
            : BorderSide(color: c.fieldBorder, width: 1.2),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: error
            ? const BorderSide(color: SpendleColors.danger, width: 1.5)
            : BorderSide(color: c.strong, width: 2),
      ),
    ),
  );
}

/// Campo sem borda editável direto na linha, como os QLineEdit do protótipo.
///
/// Salva depois de uma pausa na digitação (e ao sair do campo). Enquanto o
/// campo está em foco, atualizações vindas de outro aparelho não apagam o
/// que está sendo digitado; ao sair do foco ele passa a mostrar o valor
/// sincronizado.
class InlineField extends StatefulWidget {
  const InlineField({
    super.key,
    required this.value,
    required this.onCommit,
    this.money = false,
    this.readOnly = false,
    this.textAlign = TextAlign.start,
    this.hint,
    this.keyboardType,
    this.inputFormatters,
    this.padding = defaultPadding,
  });

  static const defaultPadding = EdgeInsets.symmetric(
    horizontal: 4,
    vertical: 8,
  );

  /// Texto vindo dos dados (para dinheiro, já formatado).
  final String value;
  final ValueChanged<String> onCommit;
  final bool money;
  final bool readOnly;
  final TextAlign textAlign;
  final String? hint;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final EdgeInsets padding;

  @override
  State<InlineField> createState() => _InlineFieldState();
}

class _InlineFieldState extends State<InlineField> with WidgetsBindingObserver {
  late final TextEditingController _controller = TextEditingController(
    text: widget.value,
  );
  final FocusNode _focus = FocusNode();
  Timer? _debounce;
  String? _lastCommitted;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (_focus.hasFocus) {
        _keyboardWasOpen = false;
        WidgetsBinding.instance.addObserver(this);
      } else {
        WidgetsBinding.instance.removeObserver(this);
        _flush();
        if (_controller.text != widget.value) _controller.text = widget.value;
      }
    });
  }

  /// O teclado já abriu desde que o campo ganhou o foco.
  bool _keyboardWasOpen = false;

  /// Android: fechar o teclado (botão Voltar ou a seta do teclado) não tira
  /// o foco do campo, e o cursor ficava piscando no meio do valor. Quando o
  /// teclado fecha com este campo em foco, a edição termina.
  @override
  void didChangeMetrics() {
    if (!mounted) return;
    final open = View.of(context).viewInsets.bottom > 0;
    if (_keyboardWasOpen && !open) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _done();
      });
    }
    _keyboardWasOpen = open;
  }

  @override
  void didUpdateWidget(InlineField old) {
    super.didUpdateWidget(old);
    if (!_focus.hasFocus && _controller.text != widget.value) {
      _controller.text = widget.value;
    }
  }

  void _changed(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 500), _flush);
  }

  void _flush() {
    _debounce?.cancel();
    final text = _controller.text;
    if (text == widget.value || text == _lastCommitted) return;
    _lastCommitted = text;
    widget.onCommit(text);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _flush();
    _debounce?.cancel();
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// Termina a edição: salva e tira o cursor do campo.
  void _done() {
    if (_focus.hasFocus) _focus.unfocus();
  }

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return TextField(
      controller: _controller,
      focusNode: _focus,
      readOnly: widget.readOnly,
      textAlign: widget.textAlign,
      keyboardType: widget.money ? TextInputType.number : widget.keyboardType,
      inputFormatters: widget.money
          ? [MoneyInputFormatter()]
          : widget.inputFormatters,
      // Valores: cada dígito entra pela direita, então o cursor fica sempre
      // no fim, e segurar o dedo não abre a seleção de texto.
      enableInteractiveSelection: !widget.money,
      onTap: widget.money
          ? () => _controller.selection = TextSelection.collapsed(
              offset: _controller.text.length,
            )
          : null,
      // No celular o Flutter só tira o foco ao tocar fora quando é mouse;
      // aqui qualquer toque fora do campo termina a edição.
      onTapOutside: (_) => _done(),
      onChanged: _changed,
      onSubmitted: (_) => _done(),
      mouseCursor: widget.readOnly ? SystemMouseCursors.basic : null,
      style: TextStyle(color: widget.readOnly ? c.muted : c.text, fontSize: 14),
      decoration: InputDecoration(
        isDense: true,
        border: InputBorder.none,
        hintText: trOrNull(widget.hint),
        hintStyle: TextStyle(color: c.text.withValues(alpha: 0.45)),
        contentPadding: widget.padding,
      ),
    );
  }
}

/// Espaçamento dos campos que ficam na segunda linha das linhas no celular.
const phoneDetailPadding = EdgeInsets.symmetric(vertical: 4);

/// Círculo de "pago" das linhas.
class RoundCheck extends StatelessWidget {
  const RoundCheck({
    super.key,
    required this.value,
    required this.onChanged,
    this.tooltip,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final color = onChanged == null ? c.muted : c.icons2;
    final phone = isPhoneLayout(context);
    final dot = phone ? 24.0 : 20.0;
    final circle = InkResponse(
      onTap: onChanged == null ? null : () => onChanged!(!value),
      radius: phone ? phoneTapTarget / 2 : 16,
      // No celular a área de toque é maior que o círculo desenhado.
      child: SizedBox.square(
        dimension: phone ? phoneTapTarget : dot,
        child: Center(child: _checkCircle(value, color, c, dot)),
      ),
    );
    return tooltip == null ? circle : Tooltip(message: tooltip!, child: circle);
  }

  Widget _checkCircle(bool value, Color color, SpendleColors c, double dot) =>
      AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
        width: dot,
        height: dot,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: value ? color : color.withValues(alpha: 0),
          border: Border.all(color: color, width: 1.6),
        ),
        child: Center(
          child: AnimatedScale(
            scale: value ? 1 : 0,
            duration: const Duration(milliseconds: 220),
            curve: value ? Curves.easeOutBack : Curves.easeIn,
            child: SpendleIcon(
              SpendleIcons.check,
              color: c.window,
              size: dot * 0.6,
            ),
          ),
        ),
      );
}

/// Linha branca arredondada dentro da área cinza.
///
/// A altura é a mínima: se o nome ocupar duas linhas, a linha cresce em vez
/// de cortar o texto. É também de onde sai o item quando ele é renomeado em
/// foco (ver [showRenameFocus]).
class RowCard extends StatefulWidget {
  const RowCard({
    super.key,
    required this.children,
    this.height = 40,
    this.dimmed = false,
    this.tint,
  });

  final List<Widget> children;
  final double height;

  /// Item já resolvido (ex.: despesa paga): fundo mais transparente.
  final bool dimmed;

  /// Bolha de outra cor, para linhas que não são uma despesa comum
  /// (parcela de financiamento, o que passou do vale): fundo levemente
  /// pintado e borda nessa cor.
  final Color? tint;

  @override
  State<RowCard> createState() => _RowCardState();
}

class _RowCardState extends State<RowCard> {
  final _box = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final phone = isPhoneLayout(context);
    final minHeight = phone ? math.max(widget.height, 56.0) : widget.height;
    final side = isCompactWidth(context) ? 8.0 : 12.0;
    final dark = c.brightness == Brightness.dark;
    final base = c.window.withValues(
      alpha: dark
          ? (widget.dimmed ? 0.25 : 0.55)
          : (widget.dimmed ? 0.35 : 0.78),
    );
    final tint = widget.tint;
    return Container(
      key: _box,
      constraints: BoxConstraints(minHeight: minHeight),
      margin: const EdgeInsets.only(bottom: 8),
      // No celular os botões da direita já têm 44 px de área de toque, que
      // funciona como margem; por isso o lado direito tem menos espaço.
      padding: EdgeInsets.fromLTRB(phone ? 16 : side, 2, phone ? 4 : side, 2),
      decoration: BoxDecoration(
        color: tint == null
            ? base
            : Color.alphaBlend(
                tint.withValues(
                  alpha: (dark ? 0.20 : 0.13) * (widget.dimmed ? 0.6 : 1),
                ),
                base,
              ),
        borderRadius: BorderRadius.circular(phone ? 24 : widget.height / 2),
        border: tint == null
            ? Border.all(
                color: dark
                    ? Colors.white.withValues(alpha: 0.06)
                    : Colors.white.withValues(alpha: 0.9),
              )
            : Border.all(
                color: rowTintEdge(
                  c,
                  tint,
                ).withValues(alpha: widget.dimmed ? 0.35 : (dark ? 0.6 : 0.75)),
                // Mesma espessura da borda das linhas comuns: uma borda mais
                // grossa empurraria o conteúdo e tiraria as colunas do lugar.
              ),
      ),
      child: _RowCardScope(
        box: _box,
        child: Row(children: widget.children),
      ),
    );
  }
}

/// Borda de uma linha pintada com [tint]: a própria cor, ou um tom mais
/// escuro dela quando ela quase some no fundo claro (âmbar, lima).
Color rowTintEdge(SpendleColors c, Color tint) => c.edgeFor(tint) ?? tint;

/// Etiqueta pequena numa linha pintada (ex.: "Financiamento", "Vale"),
/// na cor da bolha e com texto legível em todos os temas.
class RowBadge extends StatelessWidget {
  const RowBadge({super.key, required this.text, required this.tint});

  final String text;
  final Color tint;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final dark = c.brightness == Brightness.dark;
    final bg = Color.alphaBlend(
      tint.withValues(alpha: dark ? 0.28 : 0.22),
      dark ? Color.alphaBlend(c.area, c.window) : c.window,
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: rowTintEdge(c, tint), width: 1),
      ),
      child: Text(
        text,
        maxLines: 1,
        softWrap: false,
        style: TextStyle(
          color: SpendleColors.readableOn(dark ? tint : c.text, bg),
          fontSize: 11,
          height: 1.3,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// Deixa os itens de dentro de uma [RowCard] saberem onde ela está na tela.
class _RowCardScope extends InheritedWidget {
  const _RowCardScope({required this.box, required super.child});

  final GlobalKey box;

  @override
  bool updateShouldNotify(_RowCardScope oldWidget) => box != oldWidget.box;
}

/// Onde o item está na tela: a linha inteira, se [context] estiver dentro de
/// uma [RowCard]; senão, o próprio widget de [context].
Rect? itemRectOf(BuildContext context) {
  final scope = context.getInheritedWidgetOfExactType<_RowCardScope>();
  final box = (scope?.box.currentContext ?? context).findRenderObject();
  if (box is! RenderBox || !box.hasSize || !box.attached) return null;
  return box.localToGlobal(Offset.zero) & box.size;
}

/// Opacidade de um item resolvido (despesa paga).
const doneOpacity = 0.45;

/// Linha de item (despesa, gasto, compra, vale).
///
/// No desktop tudo fica numa linha só, como no protótipo. No celular o nome
/// vai em cima, com até duas linhas, e os detalhes (valor, parcela...) logo
/// abaixo; os botões ficam à direita, com área de toque de 44 px.
class ItemRow extends StatelessWidget {
  const ItemRow({
    super.key,
    required this.name,
    required this.details,
    required this.actions,
    this.leading,
    this.nameFlex = 1,
    this.done = false,
    this.onTap,
    this.tint,
  });

  /// Tocar na linha (fora dos botões). No celular abre o painel do item.
  final VoidCallback? onTap;

  /// Bolha de outra cor (ver [RowCard.tint]).
  final Color? tint;

  /// Item resolvido (pago): nome, detalhes e botões ficam apagados, como
  /// desativados. Só o primeiro botão de [actions] (o círculo de pago) fica
  /// com a cor normal, para dar para desmarcar.
  final bool done;

  final Widget name;

  /// Quanto do espaço livre o nome pega no desktop (os detalhes podem ter
  /// partes flexíveis também).
  final int nameFlex;

  /// Recebe `phone` para cada detalhe escolher a largura certa.
  final List<Widget> Function(bool phone) details;
  final List<Widget> actions;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final phone = isPhoneLayout(context);
    Widget dim(Widget w) => done ? Opacity(opacity: doneOpacity, child: w) : w;
    final card = RowCard(
      dimmed: done,
      tint: tint,
      children: [
        if (leading != null) ...[leading!, const SizedBox(width: 10)],
        if (phone)
          Expanded(
            child: dim(
              Padding(
                padding: const EdgeInsets.only(top: 10, bottom: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    name,
                    Row(children: details(true)),
                  ],
                ),
              ),
            ),
          )
        else ...[
          Expanded(flex: nameFlex, child: dim(name)),
          for (final d in details(false)) dim(d),
        ],
        for (var i = 0; i < actions.length; i++)
          i == 0 ? actions[i] : dim(actions[i]),
      ],
    );
    final tap = onTap;
    if (tap == null) return card;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: tap,
      child: card,
    );
  }
}

/// Nome de um item, mostrado inteiro (quebra em até [maxLines] linhas).
/// Tocar abre o item em foco, no meio da tela, para renomear.
class NameCell extends StatelessWidget {
  const NameCell({
    super.key,
    required this.value,
    required this.onRename,
    required this.focusTitle,
    this.readOnly = false,
    this.hint = 'Nome',
    this.details,
    this.maxLines = 2,
  });

  final String value;
  final ValueChanged<String> onRename;

  /// Título do item em foco, ex.: "Renomear despesa".
  final String focusTitle;
  final bool readOnly;
  final String hint;

  /// Informação extra mostrada no item em foco (ex.: o valor).
  final String? details;
  final int maxLines;

  Future<void> _rename(BuildContext context) async {
    final name = await showRenameFocus(
      context,
      title: focusTitle,
      initial: value,
      hint: hint,
      details: details,
      from: itemRectOf(context),
    );
    if (name != null && name != value) onRename(name);
  }

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final phone = isPhoneLayout(context);
    final empty = value.trim().isEmpty;
    final text = Padding(
      padding: phone
          ? EdgeInsets.zero
          : const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
      child: Text(
        empty ? hint : value,
        maxLines: maxLines,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: readOnly
              ? c.muted
              : (empty ? c.text.withValues(alpha: 0.45) : c.text),
          fontSize: phone ? 15 : 14,
          height: 1.25,
          fontWeight: phone ? FontWeight.w600 : FontWeight.normal,
        ),
      ),
    );
    if (readOnly) return text;
    return Semantics(
      button: true,
      hint: tr('Toque para renomear'),
      child: MouseRegion(
        cursor: SystemMouseCursors.text,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _rename(context),
          child: Align(alignment: Alignment.centerLeft, child: text),
        ),
      ),
    );
  }
}

/// Área cinza arredondada com lista rolável e rodapé (antiga SquareArea).
class SquareArea extends StatelessWidget {
  const SquareArea({
    super.key,
    required this.rows,
    required this.footer,
    this.empty,
    this.emptyArt,
    this.emptyHint,
    this.switchKey,
    this.direction = 0,
    this.instantSwitch = false,
    this.followMonthSwipe = false,
    this.glassOpacity,
  });

  final List<Widget> rows;
  final Widget footer;

  /// Quanto o fundo da área cobre o vidro; null = o padrão do tema. A aba
  /// Gastos Avulsos usa um fundo escuro quase sólido.
  final double? glassOpacity;
  final String? empty;

  /// Desenho e dica mostrados com [empty] quando a lista está vazia.
  final SpendleArt? emptyArt;
  final String? emptyHint;

  /// Quando muda (outro mês, outra aba), a lista nova entra deslizando para
  /// o lado de [direction] (ver [SlideSwitcher]).
  final Object? switchKey;
  final int direction;

  /// Troca sem animar (a troca de mês já anima pelo [MonthSlide]).
  final bool instantSwitch;

  /// As linhas andam junto com o dedo ao arrastar para trocar o mês, com o
  /// nome do mês de destino na beirada (ver [MonthSwipe]).
  final bool followMonthSwipe;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    Widget list = SlideSwitcher(
      direction: direction,
      instant: instantSwitch,
      child: KeyedSubtree(
        key: ValueKey((switchKey, rows.isEmpty && empty != null)),
        child: rows.isEmpty && empty != null
            ? (emptyArt != null
                  ? EmptyState(art: emptyArt!, title: empty!, hint: emptyHint)
                  : Center(
                      child: Text(
                        empty!,
                        style: TextStyle(color: c.text.withValues(alpha: 0.75)),
                      ),
                    ))
            : AnimatedRowList(
                padding: const EdgeInsets.only(top: 12, bottom: 40),
                children: rows,
              ),
      ),
    );
    if (followMonthSwipe) {
      // Recorta na borda da lista: o mês que sai não passa por cima do vidro.
      list = ClipRect(child: MonthSlide(peek: true, child: list));
    }
    return Glass(
      radius: 22,
      color: c.area,
      opacity: glassOpacity ?? (c.brightness == Brightness.dark ? 0.5 : 0.55),
      blur: 16,
      child: Padding(
        // No celular a borda é mais fina, para sobrar espaço para as linhas.
        padding: EdgeInsets.all(isPhoneLayout(context) ? 10 : 16),
        child: Column(
          children: [
            Expanded(
              child: ShaderMask(
                // Esmaecimento no fim da lista (bottom_fade do protótipo).
                shaderCallback: (rect) => const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.black, Colors.black, Colors.transparent],
                  stops: [0, 0.9, 1],
                ).createShader(rect),
                blendMode: BlendMode.dstIn,
                child: list,
              ),
            ),
            const SizedBox(height: 8),
            footer,
          ],
        ),
      ),
    );
  }
}

/// Botão de trilho ("Despesas mensais" / "Gastos Avulsos"): um trilho com
/// um marcador que corre até a opção escolhida. Dá para tocar numa opção ou
/// arrastar o marcador (ou deslizar o dedo no trilho) para o outro lado.
class PillTabs extends StatefulWidget {
  const PillTabs({
    super.key,
    required this.labels,
    required this.index,
    required this.onChanged,
  });

  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;

  @override
  State<PillTabs> createState() => _PillTabsState();
}

class _PillTabsState extends State<PillTabs>
    with SingleTickerProviderStateMixin {
  /// Posição do marcador: 0 = primeira opção, labels.length - 1 = última.
  late final AnimationController _pos = AnimationController.unbounded(
    vsync: this,
    value: widget.index.toDouble(),
  );
  bool _dragging = false;

  int get _last => widget.labels.length - 1;

  @override
  void didUpdateWidget(PillTabs old) {
    super.didUpdateWidget(old);
    if (!_dragging && old.index != widget.index) _animateTo(widget.index);
  }

  @override
  void dispose() {
    _pos.dispose();
    super.dispose();
  }

  void _animateTo(int i) => _pos.animateTo(
    i.toDouble(),
    duration: const Duration(milliseconds: 320),
    curve: Curves.easeOutBack,
  );

  void _select(int i) {
    i = i.clamp(0, _last);
    _animateTo(i);
    if (i != widget.index) {
      HapticFeedback.selectionClick();
      widget.onChanged(i);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final h = isPhoneLayout(context) ? 48.0 : 40.0;
    final fontSize = MediaQuery.sizeOf(context).width < 400 ? 13.0 : 14.0;
    const pad = 4.0;
    const borderWidth = 1.2;
    // A borda também ocupa espaço dentro do trilho; sem descontá-la, as
    // opções ficavam mais largas que o trilho e a última era cortada.
    const inset = pad + borderWidth;
    return LayoutBuilder(
      builder: (context, box) {
        final count = widget.labels.length;
        final slot = (box.maxWidth - inset * 2) / count;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) =>
              _select(((d.localPosition.dx - inset) / slot).floor()),
          onHorizontalDragStart: (_) {
            _dragging = true;
            _pos.stop();
          },
          onHorizontalDragUpdate: (d) => _pos.value =
              (_pos.value + d.delta.dx / slot).clamp(-0.08, _last + 0.08),
          onHorizontalDragEnd: (d) {
            _dragging = false;
            final v = d.primaryVelocity ?? 0;
            // Um peteleco rápido escolhe o lado para onde foi o dedo.
            final target = v.abs() > 300
                ? (v > 0 ? _pos.value.ceil() : _pos.value.floor())
                : _pos.value.round();
            _select(target);
          },
          child: Semantics(
            container: true,
            child: Container(
              height: h,
              padding: const EdgeInsets.all(pad),
              decoration: BoxDecoration(
                color: c.fieldFill,
                borderRadius: BorderRadius.circular(h / 2),
                border: Border.all(color: c.fieldBorder, width: borderWidth),
              ),
              child: AnimatedBuilder(
                animation: _pos,
                builder: (context, _) {
                  final p = _pos.value;
                  // Quando a animação passa um pouco do fim (o "quique") ou
                  // o dedo puxa além da ponta, o marcador não sai do trilho:
                  // ele encosta na ponta e se achata um pouco, em vez de ser
                  // cortado reto pela borda.
                  final last = _last.toDouble();
                  final over = p < 0 ? -p : (p > last ? p - last : 0.0);
                  final squash = (over * slot).clamp(0.0, slot * 0.12);
                  final base = p.clamp(0.0, last) * slot;
                  return Stack(
                    // A sombra do marcador passa um pouco da área interna.
                    clipBehavior: Clip.none,
                    children: [
                      Positioned(
                        left: p > last ? base + squash : base,
                        top: 0,
                        bottom: 0,
                        width: slot - squash,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: c.mainButtons,
                            borderRadius: BorderRadius.circular(h / 2),
                            border: c.edgeBorder(c.mainButtons),
                            boxShadow: [
                              BoxShadow(
                                color: c.mainButtons.withValues(alpha: 0.3),
                                blurRadius: 6,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                        ),
                      ),
                      Row(
                        children: [
                          for (var i = 0; i < count; i++)
                            Expanded(
                              child: Semantics(
                                button: true,
                                selected: i == widget.index,
                                child: Center(
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                    ),
                                    child: Text(
                                      widget.labels[i],
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        // A cor do texto acompanha o
                                        // marcador enquanto ele corre.
                                        color: Color.lerp(
                                          c.icons1,
                                          c.onField,
                                          (p - i).abs().clamp(0.0, 1.0),
                                        ),
                                        fontSize: fontSize,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Navegação de mês
// ---------------------------------------------------------------------------

/// "<  dezembro | 2026  >" com as setas cinza do protótipo.
///
/// O mês de hoje aparece em destaque (fundo, negrito e um pontinho). Ao
/// passar pelos meses, o celular vibra quando chega no mês de hoje. Fora
/// dele, tocar no nome do mês volta para hoje.
class MonthNavigator extends ConsumerStatefulWidget {
  const MonthNavigator({super.key, this.onOpenCalendar});

  /// Tocar no mês abre o calendário (tela inicial). Sem ele, tocar no mês
  /// volta para o mês atual.
  final VoidCallback? onOpenCalendar;

  @override
  ConsumerState<MonthNavigator> createState() => _MonthNavigatorState();
}

class _MonthNavigatorState extends ConsumerState<MonthNavigator> {
  /// +1 indo para frente, -1 voltando: de que lado o nome novo entra.
  int _direction = 1;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final month = ref.watch(selectedMonthProvider);
    ref.listen(selectedMonthProvider, (prev, next) {
      if (prev == null || prev == next) return;
      setState(() => _direction = next.isAfter(prev) ? 1 : -1);
    });
    final notifier = ref.read(selectedMonthProvider.notifier);
    final current = month == YearMonth.now();
    final phone = isPhoneLayout(context);
    final tap = phone ? phoneTapTarget : 32.0;
    // Celular estreito: "dez. | 2026", para o mês caber sem encolher.
    final short = phone && MediaQuery.sizeOf(context).width < 400;
    Widget arrow(SpendleIcons icon, VoidCallback onTap, String tip) => Tooltip(
      message: tr(tip),
      child: InkResponse(
        onTap: onTap,
        radius: tap / 2,
        hoverColor: c.monthArrowHover,
        child: SizedBox(
          width: tap,
          height: tap,
          child: Center(
            child: SpendleIcon(icon, color: const Color(0xFFA0A0A0), size: 16),
          ),
        ),
      ),
    );
    final label = Text(
      short ? month.shortLabel() : month.label(),
      key: ValueKey(month),
      style: TextStyle(
        color: c.text,
        fontSize: 14,
        fontWeight: current ? FontWeight.bold : FontWeight.normal,
      ),
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        arrow(SpendleIcons.leftArrow, notifier.previous, tr('Mês anterior')),
        SizedBox(width: phone ? 0 : 8),
        Tooltip(
          message: widget.onOpenCalendar != null
              ? tr('Abrir calendário')
              : current
              ? tr('Mês atual')
              : tr('Voltar para o mês atual'),
          child: Semantics(
            selected: current,
            button: true,
            child: InkWell(
              key: const ValueKey('mes-do-topo'),
              borderRadius: BorderRadius.circular(16),
              onTap: widget.onOpenCalendar ?? notifier.today,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: phone ? 8 : 3,
                ),
                decoration: BoxDecoration(
                  color: current
                      ? c.mainButtons.withValues(alpha: 0.14)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 180),
                      transitionBuilder: (child, anim) {
                        final incoming = child.key == ValueKey(month);
                        final dx = (incoming ? 0.35 : -0.35) * _direction;
                        return ClipRect(
                          child: SlideTransition(
                            position: Tween(
                              begin: Offset(dx, 0),
                              end: Offset.zero,
                            ).animate(anim),
                            child: FadeTransition(opacity: anim, child: child),
                          ),
                        );
                      },
                      child: label,
                    ),
                    const SizedBox(height: 2),
                    // Pontinho do mês de hoje (some nos outros meses).
                    AnimatedOpacity(
                      duration: const Duration(milliseconds: 200),
                      opacity: current ? 1 : 0,
                      child: Container(
                        width: 5,
                        height: 5,
                        decoration: BoxDecoration(
                          color: c.mainButtons,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        SizedBox(width: phone ? 0 : 8),
        arrow(SpendleIcons.rightArrow, notifier.next, tr('Próximo mês')),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Janela e diálogos
// ---------------------------------------------------------------------------

/// Moldura da janela: em telas largas (desktop/web) é o cartão branco
/// arredondado de ~480 px do protótipo, centralizado; no celular ocupa a tela.
class SpendleFrame extends StatelessWidget {
  const SpendleFrame({
    super.key,
    required this.child,
    this.fillDesktop = false,
  });

  final Widget child;

  /// Na tela larga do computador, ocupar toda a área ao lado do menu (a
  /// tela inicial, em duas colunas). As outras telas ficam numa coluna de
  /// largura confortável para ler, no meio da área.
  final bool fillDesktop;

  /// Largura das telas comuns na tela larga do computador.
  static const desktopColumnWidth = 760.0;

  static const width = 480.0;
  static const height = 720.0;

  /// Tela grande o bastante para mostrar a moldura de desktop.
  static bool isFramed(Size size) =>
      size.width > width + 40 && size.height > 560;

  @override
  Widget build(BuildContext context) {
    // Ao lado do menu lateral, o vidro e o fundo já estão em volta.
    if (isDesktopWide(context)) {
      if (fillDesktop) return child;
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: desktopColumnWidth),
          child: child,
        ),
      );
    }
    final c = SpendleColors.of(context);
    final size = MediaQuery.sizeOf(context);
    // No Windows a janela é o próprio app (com a barra de cima): sem o
    // cartão no meio da tela, mesmo maximizada numa tela pequena demais
    // para o menu lateral.
    final framed = isFramed(size) && !desktopWindowIsFrameless;
    final dark = c.brightness == Brightness.dark;
    // O vidro da moldura não desfoca (blur: 0): atrás dele só há o fundo
    // ambiente, que já é feito de manchas desfocadas, então desfocar de novo
    // não mudava nada na tela e custava caro a cada quadro.
    if (!framed) {
      // No Windows a própria janela tem os cantos arredondados; o vidro
      // acompanha esse recorte com uma borda fina, para a beira ficar lisa.
      // A barra de cima (arrastar, minimizar, maximizar e fechar) fica
      // dentro do vidro, no alto da janela.
      // Maximizada, a janela fica sem cantos.
      return Stack(
        fit: StackFit.expand,
        children: [
          const AmbientBackground(),
          ValueListenableBuilder<bool>(
            valueListenable: desktopWindowMaximized,
            builder: (context, _, inner) {
              final windowRadius = desktopWindowRadius;
              return Glass(
                radius: windowRadius,
                border: windowRadius > 0,
                opacity: dark ? 0.62 : 0.42,
                blur: 0,
                child: inner!,
              );
            },
            child: desktopWindowIsFrameless
                ? Column(
                    children: [
                      const DesktopTitleBar(),
                      Expanded(child: child),
                    ],
                  )
                : SafeArea(child: child),
          ),
        ],
      );
    }
    final frameHeight = size.height < height + 40 ? size.height - 40 : height;
    return Stack(
      fit: StackFit.expand,
      children: [
        const AmbientBackground(),
        Center(
          child: Container(
            width: width,
            height: frameHeight,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(40),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: dark ? 0.4 : 0.12),
                  blurRadius: 40,
                  offset: const Offset(0, 16),
                ),
              ],
            ),
            child: Glass(
              radius: 40,
              opacity: dark ? 0.62 : 0.48,
              blur: 0,
              child: child,
            ),
          ),
        ),
      ],
    );
  }
}

/// Abre um diálogo branco com o fundo escurecido e desfocado
/// (película escura + blur do protótipo).
///
/// No celular o mesmo conteúdo vira um painel que sobe de baixo e acompanha
/// o teclado, como nos apps de celular.
Future<T?> showSpendleDialog<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  double width = 400,
}) {
  if (isMobileApp(context)) return showSpendleSheet<T>(context, builder);
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: tr('Fechar'),
    barrierColor: Colors.black.withValues(alpha: 0.25),
    transitionDuration: const Duration(milliseconds: 160),
    pageBuilder: (ctx, _, _) {
      // O diálogo fica no espaço acima do teclado (e abaixo da barra de
      // status). Se não couber, o conteúdo rola dentro dele, em vez de ficar
      // escondido atrás do teclado.
      final media = MediaQuery.of(ctx);
      final bottom = math.max(media.viewInsets.bottom, media.padding.bottom);
      return BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 6, sigmaY: 6),
        child: AnimatedPadding(
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOut,
          padding: EdgeInsets.only(
            top: media.padding.top + 12,
            bottom: bottom + 12,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: width),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Glass(
                  radius: 28,
                  opacity: SpendleColors.of(ctx).brightness == Brightness.dark
                      ? 0.8
                      : 0.72,
                  blur: 30,
                  child: Material(
                    type: MaterialType.transparency,
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
                      child: builder(ctx),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
    transitionBuilder: (ctx, anim, _, child) => FadeTransition(
      opacity: anim,
      child: ScaleTransition(
        scale: Tween(begin: 0.96, end: 1.0).animate(anim),
        child: child,
      ),
    ),
  );
}

/// Título roxo centralizado usado nos diálogos ("Número de parcelas:").
class DialogLabel extends StatelessWidget {
  const DialogLabel(this.text, {super.key, this.size = 16});

  final String text;
  final double size;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      tr(text),
      textAlign: TextAlign.center,
      style: TextStyle(color: SpendleColors.of(context).text, fontSize: size),
    ),
  );
}

/// Rótulo de um campo de formulário, em destaque: ícone e texto na cor
/// principal do tema, alinhados à esquerda, acima do campo.
class FieldLabel extends StatelessWidget {
  const FieldLabel(this.text, {super.key, this.icon, this.trailing});

  final String text;
  final SpendleIcons? icon;

  /// Texto pequeno à direita (um aviso, um total).
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(left: 6, right: 6, bottom: 6),
      child: Row(
        children: [
          if (icon != null) ...[
            SpendleIcon(icon!, color: c.labelColor, size: 13),
            const SizedBox(width: 6),
          ],
          Expanded(
            child: Text(
              tr(text),
              style: TextStyle(
                color: c.labelColor,
                fontSize: 13,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.2,
              ),
            ),
          ),
          if (trailing != null)
            Text(
              trailing!,
              style: TextStyle(
                color: c.text.withValues(alpha: 0.65),
                fontSize: 12,
              ),
            ),
        ],
      ),
    );
  }
}

/// Linha "Cancelar | OK" dos diálogos. OK fica cinza escuro até ser válido.
class DialogActions extends StatelessWidget {
  const DialogActions({
    super.key,
    required this.onOk,
    this.okLabel = 'OK',
    this.cancelLabel = 'Cancelar',
    this.okEnabled = true,
    this.danger = false,
  });

  final VoidCallback onOk;
  final String okLabel;
  final String cancelLabel;
  final bool okEnabled;

  /// Ação que apaga algo: botão vermelho com texto branco.
  final bool danger;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 16),
    child: Row(
      children: [
        Expanded(
          child: PillButton(
            label: cancelLabel,
            primary: false,
            onPressed: () => Navigator.of(context).pop(),
          ),
        ),
        const SizedBox(width: 20),
        Expanded(
          child: PillButton(
            label: okLabel,
            onPressed: onOk,
            background: !okEnabled
                ? SpendleColors.okButtonDisabled
                : (danger ? SpendleColors.danger : null),
            foreground: danger ? Colors.white : null,
          ),
        ),
      ],
    ),
  );
}

/// Diálogo de um único valor em dinheiro (Salário, Reserva, Receita extra).
Future<int?> showMoneyDialog(
  BuildContext context, {
  required String title,
  required int cents,
}) {
  final controller = TextEditingController(text: formatCents(cents));
  return showSpendleDialog<int>(
    context,
    builder: (ctx) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DialogLabel(title),
        PillTextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [MoneyInputFormatter()],
          onSubmitted: (t) => Navigator.of(ctx).pop(parseCents(t)),
        ),
        DialogActions(
          onOk: () => Navigator.of(ctx).pop(parseCents(controller.text)),
        ),
      ],
    ),
  ).whenComplete(controller.dispose);
}

/// Diálogo de um texto curto (nome da casa, código de convite...).
Future<String?> showTextDialog(
  BuildContext context, {
  required String title,
  String initial = '',
  String? hint,
  String okLabel = 'OK',
  bool upperCase = false,
  String? details,
}) => showSpendleDialog<String>(
  context,
  builder: (ctx) => _TextDialogBody(
    title: title,
    initial: initial,
    hint: hint,
    okLabel: okLabel,
    upperCase: upperCase,
    details: details,
  ),
);

/// Corpo do [showTextDialog]. O campo de texto vive aqui dentro para ser
/// descartado só quando o diálogo some da tela (no computador o diálogo
/// ainda aparece enquanto fecha, e descartar o campo antes dava erro).
class _TextDialogBody extends StatefulWidget {
  const _TextDialogBody({
    required this.title,
    required this.initial,
    required this.hint,
    required this.okLabel,
    required this.upperCase,
    this.details,
  });

  final String title;
  final String initial;
  final String? hint;
  final String okLabel;
  final bool upperCase;

  /// Uma linha curta embaixo do título, para explicar o campo.
  final String? details;

  @override
  State<_TextDialogBody> createState() => _TextDialogBodyState();
}

class _TextDialogBodyState extends State<_TextDialogBody> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      DialogLabel(widget.title),
      if (widget.details != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(
            widget.details!,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: SpendleColors.of(context).muted,
              fontSize: 12,
            ),
          ),
        ),
      PillTextField(
        controller: _controller,
        hint: widget.hint,
        autofocus: true,
        inputFormatters: [if (widget.upperCase) _UpperCaseFormatter()],
        onSubmitted: (t) => Navigator.of(context).pop(t.trim()),
      ),
      DialogActions(
        okLabel: widget.okLabel,
        onOk: () => Navigator.of(context).pop(_controller.text.trim()),
      ),
    ],
  );
}

class _UpperCaseFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) => newValue.copyWith(text: newValue.text.toUpperCase());
}

/// Confirmação antes de excluir (item do backlog).
Future<bool> confirmDelete(BuildContext context, String what) async {
  final result = await showSpendleDialog<bool>(
    context,
    builder: (ctx) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DialogLabel(tr('Deseja realmente excluir "{0}"?', [what])),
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

/// Confirmação com título, explicação curta e botão de perigo (tirar alguém
/// de uma casa, trocar o código de convite...). Com [danger] false o botão
/// é o comum (compartilhar algo com a casa).
Future<bool> confirmAction(
  BuildContext context, {
  required String title,
  required String details,
  required String okLabel,
  bool danger = true,
}) async {
  final result = await showSpendleDialog<bool>(
    context,
    builder: (ctx) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DialogLabel(title),
        Text(
          details,
          textAlign: TextAlign.center,
          style: TextStyle(color: SpendleColors.of(ctx).muted, fontSize: 12),
        ),
        DialogActions(
          okLabel: okLabel,
          danger: danger,
          onOk: () => Navigator.of(ctx).pop(true),
        ),
      ],
    ),
  );
  return result ?? false;
}

/// Menu de botões em pílula (menu da engrenagem e do carrinho).
Future<void> showPillMenu(
  BuildContext context, {
  required List<(String, SpendleIcons?, VoidCallback)> items,
}) {
  return showSpendleDialog<void>(
    context,
    width: 380,
    builder: (ctx) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (label, icon, action) in items) ...[
          PillButton(
            label: label,
            icon: icon,
            onPressed: () {
              Navigator.of(ctx).pop();
              action();
            },
          ),
          const SizedBox(height: 12),
        ],
        PillButton(
          label: tr('Fechar'),
          onPressed: () => Navigator.of(ctx).pop(),
        ),
      ],
    ),
  );
}

// ---------------------------------------------------------------------------
// Utilidades
// ---------------------------------------------------------------------------

/// Mostra erros de gravação (ex.: sem internet) em vez de engoli-los, como
/// fazia o protótipo com `except Exception: pass`.
Future<void> runGuarded(
  BuildContext context,
  Future<void> Function() action,
) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    await action();
  } catch (e) {
    messenger?.showSnackBar(
      SnackBar(
        content: Text(tr('Não foi possível salvar: {0}', [friendlyError(e)])),
      ),
    );
  }
}

/// Exibe um AsyncValue com carregando/erro padrão.
class AsyncBody<T> extends ConsumerWidget {
  const AsyncBody({super.key, required this.value, required this.builder});

  final AsyncValue<T> value;
  final Widget Function(T data) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Com dados já carregados, um erro passageiro (a internet caiu um
    // instante) não troca a tela pela mensagem de erro.
    if (value.hasValue) return builder(value.value as T);
    if (!value.hasError) {
      return const Center(child: CircularProgressIndicator());
    }
    return LoadErrorView(
      error: value.error!,
      onRetry: () => reloadAllData(ref),
    );
  }
}

/// Mensagem de "não deu para carregar" com o botão para tentar de novo.
class LoadErrorView extends StatelessWidget {
  const LoadErrorView({super.key, required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              tr('Erro ao carregar dados:\n{0}', [friendlyError(error)]),
              textAlign: TextAlign.center,
              style: TextStyle(color: c.text),
            ),
            const SizedBox(height: 16),
            PillButton(
              label: tr('Tentar de novo'),
              icon: SpendleIcons.rightArrow,
              onPressed: onRetry,
            ),
          ],
        ),
      ),
    );
  }
}

/// Cor da bolinha de status da fatura.
Color statusColor(BillStatus status) => switch (status) {
  BillStatus.ok => SpendleColors.ok,
  BillStatus.warning => SpendleColors.warning,
  BillStatus.danger => SpendleColors.danger,
};
