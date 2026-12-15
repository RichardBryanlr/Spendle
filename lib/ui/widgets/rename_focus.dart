import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

import '../theme/spendle_theme.dart';
import 'spendle_widgets.dart';
import '../../core/i18n.dart';

/// Renomear em foco: o item sai do lugar onde está ([from]), vai para o meio
/// da tela e cresce, e o resto do app fica desfocado e escurecido atrás dele.
/// Com o teclado aberto, o item fica no meio do espaço que sobra acima dele.
///
/// Devolve o nome novo (sem espaços nas pontas), ou null se a pessoa
/// cancelar, tocar fora ou deixar o nome vazio.
///
/// Desempenho: o fundo é desfocado uma vez só (um BackdropFilter), e só
/// enquanto o item está em foco. O cartão do item não desfoca de novo.
Future<String?> showRenameFocus(
  BuildContext context, {
  required String title,
  required String initial,
  String hint = 'Nome',
  String? details,
  Rect? from,
}) {
  return showGeneralDialog<String>(
    context: context,
    barrierDismissible: true,
    barrierLabel: tr('Cancelar'),
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 300),
    pageBuilder: (ctx, animation, _) => _RenameFocus(
      animation: animation,
      title: title,
      initial: initial,
      hint: hint,
      details: details,
      from: from,
    ),
    // A animação é feita dentro de [_RenameFocus].
    transitionBuilder: (_, _, _, child) => child,
  );
}

class _RenameFocus extends StatefulWidget {
  const _RenameFocus({
    required this.animation,
    required this.title,
    required this.initial,
    required this.hint,
    required this.details,
    required this.from,
  });

  final Animation<double> animation;
  final String title;
  final String initial;
  final String hint;
  final String? details;
  final Rect? from;

  @override
  State<_RenameFocus> createState() => _RenameFocusState();
}

class _RenameFocusState extends State<_RenameFocus> {
  late final _controller = TextEditingController(text: widget.initial)
    // Já vem tudo selecionado: digitar substitui o nome antigo.
    ..selection = TextSelection(
      baseOffset: 0,
      extentOffset: widget.initial.length,
    );
  late final _curve = CurvedAnimation(
    parent: widget.animation,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeInCubic,
  );

  /// Espaço entre o cartão e os botões, e a altura dos botões.
  static const _gap = 16.0;

  @override
  void initState() {
    super.initState();
    _controller.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _curve.dispose();
    _controller.dispose();
    super.dispose();
  }

  bool get _valid => _controller.text.trim().isNotEmpty;

  void _save() {
    if (!_valid) return;
    Navigator.of(context).pop(_controller.text.trim());
  }

  void _cancel() => Navigator.of(context).pop();

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final media = MediaQuery.of(context);
    final size = media.size;
    final phone = isPhoneLayout(context);
    final buttonHeight = phone ? 48.0 : 40.0;
    final cardWidth = math.min(size.width - 40, 420.0);

    // Área visível: sem a barra de status e sem o teclado.
    final bottom = math.max(media.viewInsets.bottom, media.padding.bottom);
    final area = Rect.fromLTRB(
      0,
      media.padding.top,
      size.width,
      size.height - bottom,
    );
    // O conjunto (cartão + botões) fica centralizado; o centro do cartão
    // fica acima do centro da área, pela metade da altura dos botões.
    final cardCenter = area.center - Offset(0, (_gap + buttonHeight) / 2);

    final card = _FocusCard(
      controller: _controller,
      title: widget.title,
      hint: widget.hint,
      details: widget.details,
      onSubmitted: _save,
    );
    final buttons = SizedBox(
      height: buttonHeight,
      child: Row(
        children: [
          Expanded(
            child: PillButton(
              label: tr('Cancelar'),
              primary: false,
              onPressed: _cancel,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: PillButton(
              label: tr('Salvar'),
              onPressed: _valid ? _save : null,
              background: _valid ? null : SpendleColors.okButtonDisabled,
            ),
          ),
        ],
      ),
    );

    return Semantics(
      scopesRoute: true,
      namesRoute: true,
      explicitChildNodes: true,
      label: widget.title,
      child: Stack(
        children: [
          // Fundo: toque fora cancela.
          Positioned.fill(
            child: GestureDetector(
              onTap: _cancel,
              child: FadeTransition(
                opacity: _curve,
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                  child: ColoredBox(
                    color: Colors.black.withValues(
                      alpha: c.brightness == Brightness.dark ? 0.4 : 0.22,
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned.fromRect(
            rect: area,
            child: Center(
              child: SizedBox(
                width: cardWidth,
                child: AnimatedBuilder(
                  animation: _curve,
                  builder: (context, _) {
                    final t = _curve.value;
                    // Sai de onde o item estava e cresce até o tamanho final.
                    final from = widget.from;
                    final offset = from == null
                        ? const Offset(0, 24)
                        : from.center - cardCenter;
                    final startScale = from == null
                        ? 0.94
                        : (from.width / cardWidth).clamp(0.5, 1.0);
                    final scale = startScale + (1 - startScale) * t;
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Transform.translate(
                          offset: offset * (1 - t),
                          child: Transform.scale(
                            scale: scale,
                            child: Opacity(
                              opacity: (0.4 + 0.6 * t).clamp(0.0, 1.0),
                              child: card,
                            ),
                          ),
                        ),
                        const SizedBox(height: _gap),
                        Opacity(
                          opacity: t,
                          child: Transform.translate(
                            offset: Offset(0, 12 * (1 - t)),
                            child: buttons,
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// O item em destaque: mesmo branco das linhas, maior, com o campo do nome.
class _FocusCard extends StatelessWidget {
  const _FocusCard({
    required this.controller,
    required this.title,
    required this.hint,
    required this.details,
    required this.onSubmitted,
  });

  final TextEditingController controller;
  final String title;
  final String hint;
  final String? details;
  final VoidCallback onSubmitted;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final dark = c.brightness == Brightness.dark;
    return Material(
      type: MaterialType.transparency,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: dark ? Color.lerp(c.window, Colors.black, 0.15) : c.window,
          borderRadius: BorderRadius.circular(28),
          border: Border.all(
            color: Colors.white.withValues(alpha: dark ? 0.1 : 0.9),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: dark ? 0.3 : 0.1),
              blurRadius: 36,
              spreadRadius: -8,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                tr(title),
                style: TextStyle(
                  color: c.text.withValues(alpha: 0.6),
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.3,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: controller,
                autofocus: true,
                minLines: 1,
                maxLines: 4,
                keyboardType: TextInputType.text,
                textInputAction: TextInputAction.done,
                textCapitalization: TextCapitalization.sentences,
                onSubmitted: (_) => onSubmitted(),
                style: TextStyle(
                  color: c.text,
                  fontSize: 19,
                  height: 1.3,
                  fontWeight: FontWeight.w600,
                ),
                decoration: InputDecoration(
                  hintText: tr(hint),
                  hintStyle: TextStyle(color: c.text.withValues(alpha: 0.4)),
                  filled: true,
                  fillColor: c.fieldFill,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide(color: c.fieldBorder),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide(color: c.fieldBorder, width: 1.2),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide(color: c.strong, width: 2),
                  ),
                ),
              ),
              if (details != null) ...[
                const SizedBox(height: 10),
                Text(
                  details!,
                  style: TextStyle(
                    color: c.text.withValues(alpha: 0.7),
                    fontSize: 14,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
