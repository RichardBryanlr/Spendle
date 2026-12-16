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
/// A lista abre logo abaixo do campo, ou logo acima quando o campo está
/// no fim da tela e ela não cabe embaixo. Se o teclado estiver aberto, o
/// seletor primeiro fecha o teclado e espera o campo parar de se mexer (num
/// painel, o painel fica no lugar; numa tela, ela pode descer); antes a
/// lista abria onde o campo estava com o teclado e ficava solta na tela.
class PillDropdown<T> extends StatelessWidget {
  const PillDropdown({
    super.key,
    required this.label,
    required this.items,
    required this.onSelected,
    this.height = 36,
    this.filled = true,
    this.isSelected,
    this.expand = false,
  });

  /// Ocupa a largura toda, com a seta no canto direito, como o campo Tipo.
  final bool expand;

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
    final padding = MediaQuery.paddingOf(context);
    final itemHeight = isPhoneLayout(context) ? 44.0 : 38.0;
    const gap = 6.0;
    const vertical = 6.0;
    final listHeight = items.length * itemHeight + vertical * 2;
    final top = button.localToGlobal(Offset.zero);
    final bottom = top.dy + button.size.height;
    // Abre embaixo do campo; se não couber (campo no fim da janela), abre
    // em cima dele, para não cobrir o próprio campo.
    final below = screen.height - padding.bottom - bottom - gap;
    final above = top.dy - padding.top - gap;
    final openUp = below < listHeight && above > below;
    final y = openUp ? top.dy - gap - listHeight : bottom + gap;
    final rect = Rect.fromLTWH(top.dx, y, button.size.width, listHeight);
    final value = await showMenu<(T,)>(
      context: context,
      position: RelativeRect.fromRect(rect, Offset.zero & screen),
      color: c.window,
      elevation: 2,
      shadowColor: c.mainButtons.withValues(alpha: 0.2),
      surfaceTintColor: Colors.transparent,
      menuPadding: const EdgeInsets.symmetric(vertical: vertical),
      // Mesma borda fina e cantos dos campos, em vez da moldura do Material.
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: c.fieldBorder, width: 1.2),
      ),
      constraints: BoxConstraints(
        minWidth: button.size.width,
        maxWidth: button.size.width < 200 ? 200 : button.size.width,
      ),
      items: [
        for (final (value, text) in items)
          PopupMenuItem<(T,)>(
            value: (value,),
            height: itemHeight,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    tr(text),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: c.text,
                      fontSize: 14,
                      fontWeight: (isSelected?.call(value) ?? false)
                          ? FontWeight.bold
                          : FontWeight.normal,
                    ),
                  ),
                ),
                if (isSelected?.call(value) ?? false)
                  SpendleIcon(SpendleIcons.check, color: c.strong, size: 14),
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
              mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
              children: [
                Flexible(
                  fit: expand ? FlexFit.tight : FlexFit.loose,
                  child: Text(
                    tr(label),
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: c.text, fontSize: expand ? 15 : 13),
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
