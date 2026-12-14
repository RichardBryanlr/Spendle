import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../platform/desktop_window.dart';

import 'spendle_widgets.dart';

/// Windows, macOS e Linux: janela sem barra de título, como o protótipo.
bool get isDesktop =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.macOS ||
        defaultTargetPlatform == TargetPlatform.linux);

/// Cabeçalho das janelas: botões à esquerda, navegação de mês no meio,
/// botões à direita. No desktop dá para arrastar a janela por ele.
class WindowHeader extends StatelessWidget {
  const WindowHeader({
    super.key,
    this.leading = const [],
    this.trailing = const [],
    this.center = const MonthNavigator(),
    this.showClose = true,
  });

  final List<Widget> leading;
  final List<Widget> trailing;
  final Widget center;
  final bool showClose;

  @override
  Widget build(BuildContext context) {
    final right = [
      ...trailing,
      if (showClose && isDesktop)
        CircleIconButton(
          icon: SpendleIcons.x,
          tooltip: 'Fechar',
          onPressed: closeDesktopWindow,
        ),
    ];
    Widget side(List<Widget> items, MainAxisAlignment align) => SizedBox(
      width: 92,
      child: Row(
        mainAxisAlignment: align,
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) const SizedBox(width: 12),
            items[i],
          ],
        ],
      ),
    );
    final row = Row(
      children: [
        side(leading, MainAxisAlignment.start),
        Expanded(
          child: Center(
            child: FittedBox(fit: BoxFit.scaleDown, child: center),
          ),
        ),
        side(right, MainAxisAlignment.end),
      ],
    );
    return desktopDragArea(row);
  }
}
