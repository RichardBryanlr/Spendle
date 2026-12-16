import 'package:material_ui/material_ui.dart';

import '../../core/i18n.dart';
import '../platform/desktop_window.dart';
import '../theme/spendle_theme.dart';

/// Altura da barra de cima da janela do Windows.
const desktopTitleBarHeight = 36.0;

/// Barra de cima da janela do Windows, nas cores do tema: o nome do app à
/// esquerda, um espaço livre para arrastar a janela (dois cliques maximizam)
/// e os botões de minimizar, maximizar ou restaurar e fechar à direita, no
/// jeito dos botões do Windows. Fora do Windows não aparece.
class DesktopTitleBar extends StatelessWidget {
  const DesktopTitleBar({super.key});

  @override
  Widget build(BuildContext context) {
    if (!desktopWindowIsFrameless) return const SizedBox.shrink();
    final c = SpendleColors.of(context);
    final ink = SpendleColors.readableOn(c.text, c.window);
    return SizedBox(
      height: desktopTitleBarHeight,
      child: Row(
        children: [
          Expanded(
            child: desktopDragArea(
              Padding(
                padding: const EdgeInsets.only(left: 16),
                child: Row(
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: c.mainButtons,
                        shape: BoxShape.circle,
                        border: c.edgeBorder(c.mainButtons),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Spendle',
                      style: TextStyle(
                        color: ink.withValues(alpha: 0.85),
                        fontWeight: FontWeight.w700,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          _CaptionButton(
            glyph: _Glyph.minimize,
            tooltip: tr('Minimizar'),
            onPressed: minimizeDesktopWindow,
          ),
          ValueListenableBuilder<bool>(
            valueListenable: desktopWindowMaximized,
            builder: (_, maximized, _) => _CaptionButton(
              glyph: maximized ? _Glyph.restore : _Glyph.maximize,
              tooltip: maximized ? tr('Restaurar') : tr('Maximizar'),
              onPressed: toggleMaximizeDesktopWindow,
            ),
          ),
          _CaptionButton(
            glyph: _Glyph.close,
            tooltip: tr('Fechar'),
            onPressed: closeDesktopWindow,
            close: true,
          ),
        ],
      ),
    );
  }
}

enum _Glyph { minimize, maximize, restore, close }

/// Botão da barra de cima: sem fundo, com o desenho fino dos botões do
/// Windows; o fechar fica vermelho ao passar o mouse.
class _CaptionButton extends StatefulWidget {
  const _CaptionButton({
    required this.glyph,
    required this.tooltip,
    required this.onPressed,
    this.close = false,
  });

  final _Glyph glyph;
  final String tooltip;
  final VoidCallback onPressed;
  final bool close;

  @override
  State<_CaptionButton> createState() => _CaptionButtonState();
}

class _CaptionButtonState extends State<_CaptionButton> {
  bool _hover = false;
  bool _down = false;

  static const _closeRed = Color(0xFFC42B1C);

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final ink = SpendleColors.readableOn(c.text, c.window);
    final Color bg;
    final Color fg;
    if (widget.close && (_hover || _down)) {
      bg = _down ? _closeRed.withValues(alpha: 0.85) : _closeRed;
      fg = Colors.white;
    } else {
      bg = _down
          ? ink.withValues(alpha: 0.14)
          : _hover
          ? ink.withValues(alpha: 0.08)
          : Colors.transparent;
      fg = ink;
    }
    return Tooltip(
      message: widget.tooltip,
      waitDuration: const Duration(milliseconds: 600),
      child: Semantics(
        button: true,
        label: widget.tooltip,
        child: MouseRegion(
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() {
            _hover = false;
            _down = false;
          }),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) => setState(() => _down = true),
            onTapCancel: () => setState(() => _down = false),
            onTap: () {
              setState(() => _down = false);
              widget.onPressed();
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 90),
              width: 46,
              height: desktopTitleBarHeight,
              color: bg,
              alignment: Alignment.center,
              child: CustomPaint(
                size: const Size(10, 10),
                painter: _GlyphPainter(widget.glyph, fg),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GlyphPainter extends CustomPainter {
  const _GlyphPainter(this.glyph, this.color);

  final _Glyph glyph;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1
      ..isAntiAlias = true;
    final w = size.width;
    final h = size.height;
    switch (glyph) {
      case _Glyph.minimize:
        canvas.drawLine(Offset(0, h / 2), Offset(w, h / 2), p);
      case _Glyph.maximize:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(0.5, 0.5, w - 1, h - 1),
            const Radius.circular(1.5),
          ),
          p,
        );
      case _Glyph.restore:
        // Dois quadrados: o da frente e a ponta do de trás.
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(0.5, 2.5, w - 3, h - 3),
            const Radius.circular(1.2),
          ),
          p,
        );
        final back = Path()
          ..moveTo(2.5, 0.5)
          ..lineTo(w - 0.5, 0.5)
          ..lineTo(w - 0.5, h - 2.5);
        canvas.drawPath(back, p);
      case _Glyph.close:
        canvas.drawLine(Offset.zero, Offset(w, h), p);
        canvas.drawLine(Offset(w, 0), Offset(0, h), p);
    }
  }

  @override
  bool shouldRepaint(_GlyphPainter old) =>
      old.glyph != glyph || old.color != color;
}
