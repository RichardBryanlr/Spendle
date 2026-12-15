import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../platform/desktop_window.dart';

import 'spendle_widgets.dart';
import '../../core/i18n.dart';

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
      // Janela sem barra de título do Windows: o app traz o minimizar.
      if (showClose && desktopWindowIsFrameless)
        CircleIconButton(
          icon: SpendleIcons.minimize,
          tooltip: tr('Minimizar'),
          onPressed: minimizeDesktopWindow,
        ),
      if (showClose && isDesktop)
        CircleIconButton(
          icon: SpendleIcons.x,
          tooltip: tr('Fechar'),
          onPressed: closeDesktopWindow,
        ),
    ];
    // Os dois lados têm a mesma largura, para o mês ficar no meio da tela.
    // No celular os botões são maiores (44 px) e mais juntos.
    final phone = isPhoneLayout(context);
    final gap = phone ? 8.0 : 12.0;
    final most = leading.length > right.length ? leading.length : right.length;
    final sideWidth = phone
        ? (most == 0 ? 0.0 : most * phoneTapTarget + (most - 1) * gap)
        : math.max(92.0, most * 36.0 + (most - 1) * gap);
    Widget side(List<Widget> items, MainAxisAlignment align) => SizedBox(
      width: sideWidth,
      child: Row(
        mainAxisAlignment: align,
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) SizedBox(width: gap),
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
