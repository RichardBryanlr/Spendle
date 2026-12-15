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
    // Telas com o seletor de mês: arrastar sobre a data do topo troca o mês
    // (como na tela inicial), e o conteúdo anda junto com o dedo.
    final months = center is MonthNavigator;
    final content = Padding(
      padding: EdgeInsets.all(isPhoneLayout(context) ? 16 : 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MonthSwipeHandle(
            child: WindowHeader(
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
          Expanded(child: months ? MonthSlide(peek: true, child: body) : body),
        ],
      ),
    );
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SpendleFrame(
        child: months ? MonthSwipe(anywhere: false, child: content) : content,
      ),
    );
  }
}

/// Seletor em pílula cinza com seta (combos "Tipo" e "Vales" do protótipo).
///
/// A lista abre logo abaixo do campo. Se o teclado estiver aberto (num
/// painel que subiu com ele), o seletor primeiro fecha o teclado e espera o
/// painel voltar ao lugar; antes a lista abria onde o campo estava com o
/// teclado e ficava solta no alto da tela.
class PillDropdown<T> extends StatelessWidget {
  const PillDropdown({
    super.key,
    required this.label,
    required this.items,
    required this.onSelected,
    this.height = 36,
    this.filled = true,
    this.isSelected,
  });

  final String label;
  final List<(T, String)> items;
  final ValueChanged<T> onSelected;
  final double height;
  final bool filled;

  /// Marca com um visto a opção atual na lista.
  final bool Function(T value)? isSelected;

  static double _keyboard(BuildContext context) =>
      View.maybeOf(context)?.viewInsets.bottom ?? 0;

  Future<void> _open(BuildContext context) async {
    if (_keyboard(context) > 0) {
      FocusManager.instance.primaryFocus?.unfocus();
      // Espera o teclado sumir e o campo parar de se mexer (até ~1 s).
      // Só confia na posição depois de um quadro desenhado sem teclado.
      Offset? last;
      var still = 0;
      for (var i = 0; i < 60; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 16));
        await WidgetsBinding.instance.endOfFrame;
        if (!context.mounted) return;
        final box = context.findRenderObject() as RenderBox?;
        final now = box?.localToGlobal(Offset.zero);
        if (_keyboard(context) == 0 && now != null && now == last) {
          if (++still >= 2) break;
        } else {
          still = 0;
        }
        last = now;
      }
    }
    if (!context.mounted) return;
    final c = SpendleColors.of(context);
    final button = context.findRenderObject()! as RenderBox;
    // A lista do menu cobre a tela toda, então posições da tela servem.
    final screen = MediaQuery.sizeOf(context);
    final rect = Rect.fromPoints(
      button.localToGlobal(Offset(0, button.size.height + 4)),
      button.localToGlobal(button.size.bottomRight(const Offset(0, 4))),
    );
    final value = await showMenu<(T,)>(
      context: context,
      position: RelativeRect.fromRect(rect, Offset.zero & screen),
      color: c.window,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      constraints: BoxConstraints(
        minWidth: button.size.width,
        maxWidth: button.size.width < 280 ? 280 : button.size.width,
      ),
      items: [
        for (final (value, text) in items)
          PopupMenuItem<(T,)>(
            value: (value,),
            child: Row(
              children: [
                Expanded(
                  child: Text(tr(text), style: TextStyle(color: c.text)),
                ),
                if (isSelected?.call(value) ?? false)
                  SpendleIcon(SpendleIcons.check, color: c.strong, size: 16),
              ],
            ),
          ),
      ],
    );
    if (value != null) onSelected(value.$1);
  }

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return Builder(
      builder: (context) => Semantics(
        button: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _open(context),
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
        ),
      ),
    );
  }
}
