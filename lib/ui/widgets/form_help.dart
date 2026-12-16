import 'package:material_ui/material_ui.dart';

import '../../core/i18n.dart';
import '../theme/spendle_theme.dart';
import 'info_button.dart';
import 'spendle_widgets.dart';

/// Abre a explicação de um campo, em palavras simples, só quando a pessoa
/// pede (botão "i" ao lado do rótulo).
Future<void> showFieldInfo(
  BuildContext context, {
  required String title,
  required String text,
}) {
  return showSpendleDialog<void>(
    context,
    builder: (ctx) {
      final c = SpendleColors.of(ctx);
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DialogLabel(title),
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: c.text.withValues(alpha: 0.8),
              fontSize: 14,
              height: 1.45,
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: PillButton(
              label: tr('Entendi'),
              onPressed: () => Navigator.of(ctx).pop(),
            ),
          ),
        ],
      );
    },
  );
}

/// Botão pequeno "i" que abre uma explicação: um texto curto ([info]) ou um
/// conteúdo montado na hora ([builder]), como a conta do mês com os valores
/// da própria pessoa.
class InfoButton extends StatelessWidget {
  const InfoButton({
    super.key,
    required this.title,
    this.info,
    this.builder,
    this.size = 18,
    this.color,
  }) : assert((info == null) != (builder == null));

  /// Nome do campo, sem os dois-pontos, para o título da explicação.
  final String title;
  final String? info;
  final WidgetBuilder? builder;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return Tooltip(
      message: tr('O que é isso?'),
      child: Semantics(
        button: true,
        label: tr('Como funciona: {0}', [tr(title)]),
        excludeSemantics: true,
        child: InkResponse(
          radius: 18,
          onTap: () => builder != null
              ? showInfoSheet(context, title: title, builder: builder!)
              : showFieldInfo(context, title: title, text: info!),
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: InfoGlyph(size: size, color: color ?? c.labelColor),
          ),
        ),
      ),
    );
  }
}

/// Rótulo de campo centralizado, como nos outros diálogos, com o botão "i"
/// ao lado quando há [info].
class InfoLabel extends StatelessWidget {
  const InfoLabel(this.text, {super.key, this.info});

  final String text;
  final String? info;

  @override
  Widget build(BuildContext context) {
    if (info == null) return DialogLabel(text, size: 14);
    final c = SpendleColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Flexible(
            child: Text(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(color: c.text, fontSize: 14),
            ),
          ),
          const SizedBox(width: 2),
          InfoButton(
            title: text.replaceFirst(RegExp(r':\s*$'), ''),
            info: info!,
          ),
        ],
      ),
    );
  }
}

/// "Mais opções": campos que a maioria das pessoas não precisa mexer ficam
/// escondidos até alguém abrir. Abre sozinho quando [initiallyOpen] (um
/// registro que já usa algum desses campos).
class MoreOptions extends StatefulWidget {
  const MoreOptions({
    super.key,
    required this.children,
    this.initiallyOpen = false,
  });

  final List<Widget> children;
  final bool initiallyOpen;

  @override
  State<MoreOptions> createState() => _MoreOptionsState();
}

class _MoreOptionsState extends State<MoreOptions> {
  late bool _open = widget.initiallyOpen;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: TextButton.icon(
            onPressed: () => setState(() => _open = !_open),
            icon: RotatedBox(
              quarterTurns: _open ? 2 : 0,
              child: SpendleIcon(
                SpendleIcons.openDownArrow,
                color: c.labelColor,
                size: 14,
              ),
            ),
            label: Text(
              _open ? tr('Menos opções') : tr('Mais opções'),
              style: TextStyle(
                color: c.labelColor,
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
        if (_open) ...[const SizedBox(height: 6), ...widget.children],
      ],
    );
  }
}
