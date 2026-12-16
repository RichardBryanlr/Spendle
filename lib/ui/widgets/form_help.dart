import 'package:material_ui/material_ui.dart';

import '../../core/i18n.dart';
import '../theme/spendle_theme.dart';
import 'spendle_widgets.dart';

/// Explicação curta, em palavras simples, logo abaixo de um campo de
/// formulário ("O salário da carteira, antes dos descontos.").
class FieldHint extends StatelessWidget {
  const FieldHint(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 6, left: 8, right: 8),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(
          color: c.text.withValues(alpha: 0.65),
          fontSize: 12,
          height: 1.35,
        ),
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
    this.summary,
  });

  final List<Widget> children;
  final bool initiallyOpen;

  /// Uma linha sob o botão, enquanto fechado, dizendo o que tem dentro.
  final String? summary;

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
        if (!_open && widget.summary != null)
          Text(
            widget.summary!,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: c.text.withValues(alpha: 0.6),
              fontSize: 12,
              height: 1.35,
            ),
          ),
        if (_open) ...[const SizedBox(height: 6), ...widget.children],
      ],
    );
  }
}
