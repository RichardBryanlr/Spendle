import 'package:material_ui/material_ui.dart';

import '../theme/spendle_theme.dart';
import 'spendle_widgets.dart';
import 'window_header.dart';
import '../../core/i18n.dart';

/// Janelas abertas pelo carrinho ("Gastos Relacionados a Vales", "Lista de
/// compras", "Gerenciar Vales"): mesmo tamanho e estilo da principal, com
/// botão [<] para voltar.
class SecondaryScreen extends StatelessWidget {
  const SecondaryScreen({
    super.key,
    required this.title,
    required this.body,
    this.center = const MonthNavigator(),
    this.trailing = const [],
  });

  final String title;
  final Widget body;
  final Widget center;
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SpendleFrame(
        child: Padding(
          padding: EdgeInsets.all(isPhoneLayout(context) ? 16 : 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              WindowHeader(
                // Numa aba do celular (tela de baixo da pilha) não há para
                // onde voltar.
                leading: [
                  if (Navigator.of(context).canPop())
                    CircleIconButton(
                      icon: SpendleIcons.leftArrow,
                      tooltip: tr('Voltar'),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                ],
                center: center,
                trailing: trailing,
                showClose: false,
              ),
              const SizedBox(height: 18),
              Text(
                tr(title),
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: c.text,
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
              ),
              const SizedBox(height: 18),
              // Telas com o seletor de mês: arrastar para os lados troca o mês.
              Expanded(
                child: center is MonthNavigator
                    ? MonthSwipe(child: body)
                    : body,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Seletor em pílula cinza com seta (combos "Tipo" e "Vales" do protótipo).
class PillDropdown<T> extends StatelessWidget {
  const PillDropdown({
    super.key,
    required this.label,
    required this.items,
    required this.onSelected,
    this.height = 36,
    this.filled = true,
  });

  final String label;
  final List<(T, String)> items;
  final ValueChanged<T> onSelected;
  final double height;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return PopupMenuButton<T>(
      tooltip: '',
      onSelected: onSelected,
      color: c.window,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      itemBuilder: (_) => [
        for (final (value, text) in items)
          PopupMenuItem<T>(
            value: value,
            child: Text(tr(text), style: TextStyle(color: c.text)),
          ),
      ],
      child: Container(
        height: height,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: filled ? c.fieldFill : c.window,
          borderRadius: BorderRadius.circular(height / 2),
          border: Border.all(color: c.fieldBorder, width: 1.2),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                tr(label),
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: c.text, fontSize: 13),
              ),
            ),
            const SizedBox(width: 6),
            SpendleIcon(SpendleIcons.downArrow, color: c.icons2, size: 12),
          ],
        ),
      ),
    );
  }
}
