/// Painel do celular que sobe de baixo, flutuando acima do teclado, com o
/// fundo desfocado.
///
/// Desempenho (o motivo deste arquivo existir):
///
/// * O fundo é fotografado uma vez, numa resolução menor, e desfocado uma
///   vez só. A cada quadro o painel só desenha essa foto pronta, em vez de
///   pedir um desfoque ao vivo (BackdropFilter), que é a operação mais cara
///   do Flutter e foi o que deixou o app lento antes.
/// * Enquanto o painel está aberto, as telas de baixo não ficam sabendo do
///   teclado ([SheetHost] congela o `viewInsets` delas). Antes, a cada quadro
///   da animação do teclado o app inteiro (abas, lista, cartões) era
///   remontado e medido de novo, e era isso que travava a abertura.
/// * O painel segue o teclado quadro a quadro, sem uma animação própria
///   por cima (o sistema já anima o teclado). Só quando o teclado "pula"
///   de uma vez (Android antigo) o painel anima até a nova posição.
/// * Depois que o teclado abriu, o painel fica no alto enquanto a pessoa
///   passa de um campo de texto para uma escolha e volta: o teclado fecha e
///   abre, mas o painel não sai do lugar.
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/spendle_theme.dart';
import 'glass.dart';
import '../../core/i18n.dart';

/// Fica em volta do app inteiro (no `builder` do MaterialApp). Guarda a
/// moldura da tela para a foto do fundo e congela o teclado para as telas
/// de baixo enquanto um painel está aberto.
class SheetHost extends StatefulWidget {
  const SheetHost({super.key, required this.child});

  final Widget child;

  /// Quantos painéis estão abertos (em todo o app).
  static final openSheets = ValueNotifier<int>(0);

  static _SheetHostState? _of(BuildContext context) =>
      context.findAncestorStateOfType<_SheetHostState>();

  @override
  State<SheetHost> createState() => _SheetHostState();
}

class _SheetHostState extends State<SheetHost> {
  final _boundary = GlobalKey();

  /// Foto da tela atual já desfocada, ou null se não deu para tirar (web
  /// antigo, tela ainda sendo desenhada): aí o painel usa o desfoque ao
  /// vivo, como antes.
  ui.Image? captureBlurred({double scale = 0.5, double sigma = 8}) {
    try {
      final box = _boundary.currentContext?.findRenderObject();
      if (box is! RenderRepaintBoundary || !box.hasSize) return null;
      final raw = box.toImageSync(pixelRatio: scale);
      try {
        final w = raw.width;
        final h = raw.height;
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        canvas.drawImage(
          raw,
          Offset.zero,
          Paint()
            ..filterQuality = FilterQuality.low
            ..imageFilter = ui.ImageFilter.blur(
              sigmaX: sigma,
              sigmaY: sigma,
              tileMode: TileMode.clamp,
            ),
        );
        final picture = recorder.endRecording();
        final blurred = picture.toImageSync(w, h);
        picture.dispose();
        return blurred;
      } finally {
        raw.dispose();
      }
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return _RealInsets(
      viewInsets: media.viewInsets,
      padding: media.viewPadding,
      child: RepaintBoundary(
        key: _boundary,
        child: ValueListenableBuilder<int>(
          valueListenable: SheetHost.openSheets,
          child: widget.child,
          builder: (context, open, child) => MediaQuery(
            // Com um painel aberto, as telas de baixo veem a tela como se
            // o teclado estivesse fechado: nada nelas muda a cada quadro.
            data: open == 0
                ? media
                : media.copyWith(
                    viewInsets: EdgeInsets.zero,
                    padding: media.viewPadding,
                  ),
            child: child!,
          ),
        ),
      ),
    );
  }
}

/// Teclado e bordas reais da tela, para o painel (que fica por cima das
/// telas congeladas).
class _RealInsets extends InheritedWidget {
  const _RealInsets({
    required this.viewInsets,
    required this.padding,
    required super.child,
  });

  final EdgeInsets viewInsets;
  final EdgeInsets padding;

  static _RealInsets? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_RealInsets>();

  @override
  bool updateShouldNotify(_RealInsets old) =>
      old.viewInsets != viewInsets || old.padding != padding;
}

/// Abre o painel do celular. Arrastar para baixo ou tocar fora fecha.
Future<T?> showSpendleSheet<T>(BuildContext context, WidgetBuilder builder) {
  final host = SheetHost._of(context);
  final shot = host?.captureBlurred();
  final route = _SheetRoute<T>(builder: builder, backdrop: shot);
  Navigator.of(context).push<T>(route);
  // Responde só depois que o painel terminou de sair: quem abriu costuma
  // descartar os controladores dos campos logo em seguida, e o painel ainda
  // é desenhado durante a animação de saída.
  return route.completed;
}

class _SheetRoute<T> extends PopupRoute<T> {
  _SheetRoute({required this.builder, this.backdrop});

  final WidgetBuilder builder;

  /// Foto desfocada da tela de baixo. O [_Backdrop] é o dono dela e a
  /// libera quando sai da tela.
  final ui.Image? backdrop;

  bool _counted = false;

  /// Com a foto cobrindo tudo, as telas de baixo nem precisam ser desenhadas
  /// depois que o painel termina de abrir.
  @override
  bool get opaque => backdrop != null;

  @override
  Color? get barrierColor =>
      backdrop == null ? Colors.black.withValues(alpha: 0.3) : null;

  @override
  bool get barrierDismissible => true;

  @override
  String? get barrierLabel => tr('Fechar');

  @override
  Duration get transitionDuration => const Duration(milliseconds: 320);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 220);

  @override
  void install() {
    super.install();
    SheetHost.openSheets.value++;
    _counted = true;
  }

  @override
  void dispose() {
    if (_counted) {
      _counted = false;
      // Fora do quadro atual: mexer no MediaQuery do app durante a
      // desmontagem de uma rota não é permitido.
      SchedulerBinding.instance.addPostFrameCallback((_) {
        SheetHost.openSheets.value--;
      });
      SchedulerBinding.instance.ensureVisualUpdate();
    }
    super.dispose();
  }

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => _SheetPage(
    animation: animation,
    backdrop: backdrop,
    child: Builder(builder: builder),
  );
}

class _SheetPage extends StatelessWidget {
  const _SheetPage({
    required this.animation,
    required this.backdrop,
    required this.child,
  });

  final Animation<double> animation;
  final ui.Image? backdrop;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final dark = c.brightness == Brightness.dark;
    final rise = animation.drive(CurveTween(curve: Curves.easeOutCubic));
    final fade = animation.drive(
      CurveTween(curve: const Interval(0, 0.5, curve: Curves.easeOut)),
    );
    final sheet = RepaintBoundary(
      child: _SheetDrag(
        child: CustomPaint(
          // A sombra fica só do lado de fora: o vidro é translúcido e uma
          // sombra comum apareceria através dele.
          painter: _OutsideShadow(
            radius: 30,
            color: Colors.black.withValues(alpha: dark ? 0.45 : 0.18),
          ),
          child: Glass(
            radius: 30,
            // A foto de trás já vem desfocada: o vidro não precisa desfocar
            // de novo. Sem a foto (web), desfoca ao vivo como antes.
            blur: backdrop == null ? 24 : 0,
            opacity: dark ? 0.9 : 0.84,
            child: Material(
              type: MaterialType.transparency,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 10),
                  Container(
                    width: 40,
                    height: 5,
                    decoration: BoxDecoration(
                      color: c.text.withValues(alpha: 0.25),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                  Flexible(
                    // Quando o conteúdo cresce (uma linha nova, um aviso),
                    // o painel cresce junto, sem pular.
                    child: AnimatedSize(
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      alignment: Alignment.bottomCenter,
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
                        child: child,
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
    return Stack(
      fit: StackFit.expand,
      children: [
        // Toques no fundo passam para a barreira da rota, que fecha o painel.
        IgnorePointer(
          child: _Backdrop(image: backdrop, opacity: fade),
        ),
        _KeyboardFollower(
          child: FadeTransition(
            opacity: fade,
            child: SlideTransition(
              position: Tween(
                begin: const Offset(0, 0.6),
                end: Offset.zero,
              ).animate(rise),
              child: sheet,
            ),
          ),
        ),
      ],
    );
  }
}

class _OutsideShadow extends CustomPainter {
  const _OutsideShadow({required this.radius, required this.color});

  final double radius;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final shape = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(radius),
    );
    canvas.save();
    canvas.clipPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRect((Offset.zero & size).inflate(80))
        ..addRRect(shape),
    );
    canvas.drawRRect(
      shape.shift(const Offset(0, 10)),
      Paint()
        ..color = color
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_OutsideShadow old) =>
      old.radius != radius || old.color != color;
}

/// Fundo do painel: a foto desfocada com um véu da cor do tema, aparecendo
/// junto com o painel.
class _Backdrop extends StatefulWidget {
  const _Backdrop({required this.image, required this.opacity});

  final ui.Image? image;
  final Animation<double> opacity;

  @override
  State<_Backdrop> createState() => _BackdropState();
}

class _BackdropState extends State<_Backdrop> {
  @override
  void dispose() {
    widget.image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final dark = c.brightness == Brightness.dark;
    final veil = (dark ? Colors.black : c.text).withValues(
      alpha: dark ? 0.35 : 0.14,
    );
    final image = widget.image;
    if (image == null) {
      return FadeTransition(
        opacity: widget.opacity,
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 6, sigmaY: 6),
          child: const SizedBox.expand(),
        ),
      );
    }
    return FadeTransition(
      opacity: widget.opacity,
      child: Stack(
        fit: StackFit.expand,
        children: [
          RawImage(
            image: image,
            fit: BoxFit.fill,
            filterQuality: FilterQuality.low,
          ),
          ColoredBox(color: veil),
        ],
      ),
    );
  }
}

/// Põe o painel logo acima do teclado (ou da barra de gestos), com margem
/// dos lados, e acompanha o teclado.
class _KeyboardFollower extends StatefulWidget {
  const _KeyboardFollower({required this.child});

  final Widget child;

  /// Margem do painel até o teclado e as bordas da tela.
  static const gap = 12.0;

  @override
  State<_KeyboardFollower> createState() => _KeyboardFollowerState();
}

class _KeyboardFollowerState extends State<_KeyboardFollower>
    with SingleTickerProviderStateMixin {
  late final _jump = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 240),
  );
  double _from = 0;
  double _to = 0;
  bool _first = true;

  /// Mudança maior que isto num quadro só = o teclado pulou em vez de
  /// deslizar; aí o painel anima sozinho até lá.
  static const _jumpThreshold = 80.0;

  /// Quanto o teclado fechado precisa ficar fechado, com um campo de texto
  /// ainda em foco, para o painel descer (ver [_held]).
  static const releaseDelay = Duration(milliseconds: 350);

  /// Maior altura de teclado vista com o painel aberto.
  ///
  /// O painel fica nessa altura mesmo quando o teclado fecha porque a pessoa
  /// passou de um campo de texto para uma escolha (lista, outro painel...):
  /// antes ele descia e subia a cada troca de campo, fugindo do dedo. Ele só
  /// desce quando a pessoa fecha o teclado de propósito (Voltar, ou a seta
  /// do teclado), que é quando o teclado fecha com o campo ainda em foco.
  double _held = 0;

  /// Teclado de agora (0 = fechado).
  double _keyboard = 0;

  /// Bordas da tela embaixo (barra de gestos).
  double _safeBottom = 0;
  Timer? _release;

  @override
  void dispose() {
    _release?.cancel();
    _jump.dispose();
    super.dispose();
  }

  /// true quando um campo de texto está em foco (o teclado é dele).
  static bool _typing() {
    final context = FocusManager.instance.primaryFocus?.context;
    return context != null &&
        context.findAncestorStateOfType<EditableTextState>() != null;
  }

  void _onKeyboard(double keyboard) {
    final closed = keyboard == 0 && _keyboard > 0;
    _keyboard = keyboard;
    if (keyboard > 0) {
      _release?.cancel();
      _release = null;
      _held = math.max(_held, keyboard);
    } else if (closed && _held > 0 && _typing()) {
      // Espera um pouco: ao trocar de um campo de texto para outro, alguns
      // teclados fecham e abrem de novo num instante.
      _release?.cancel();
      _release = Timer(releaseDelay, () {
        _release = null;
        if (!mounted || _keyboard > 0 || !_typing()) return;
        setState(() {
          _held = 0;
          _target(_safeBottom);
        });
      });
    }
    _target(math.max(_held, _safeBottom));
  }

  double get _current => _jump.isAnimating
      ? ui.lerpDouble(_from, _to, Curves.easeOutCubic.transform(_jump.value))!
      : _to;

  void _target(double bottom) {
    if (_first) {
      _first = false;
      _from = _to = bottom;
      return;
    }
    if (bottom == _to) return;
    final now = _current;
    _from = now;
    _to = bottom;
    if ((bottom - now).abs() > _jumpThreshold) {
      _jump.forward(from: 0);
    } else {
      _jump.value = 1;
    }
  }

  EdgeInsets _padding = EdgeInsets.zero;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final real = _RealInsets.maybeOf(context);
    final media = MediaQuery.of(context);
    final insets = real?.viewInsets ?? media.viewInsets;
    _padding = real?.padding ?? media.viewPadding;
    _safeBottom = _padding.bottom;
    _onKeyboard(insets.bottom);
  }

  @override
  Widget build(BuildContext context) {
    final padding = _padding;
    return AnimatedBuilder(
      animation: _jump,
      child: widget.child,
      builder: (context, child) => Padding(
        padding: EdgeInsets.fromLTRB(
          _KeyboardFollower.gap,
          padding.top + 24,
          _KeyboardFollower.gap,
          _current + _KeyboardFollower.gap,
        ),
        child: Align(
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Arrastar o painel para baixo o fecha; soltando antes, ele volta.
class _SheetDrag extends StatefulWidget {
  const _SheetDrag({required this.child});

  final Widget child;

  @override
  State<_SheetDrag> createState() => _SheetDragState();
}

class _SheetDragState extends State<_SheetDrag>
    with SingleTickerProviderStateMixin {
  late final AnimationController _back = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
  )..addListener(() => setState(() => _dy = _release * (1 - _back.value)));
  double _dy = 0;
  double _release = 0;

  @override
  void dispose() {
    _back.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    onVerticalDragStart: (_) => _back.stop(),
    onVerticalDragUpdate: (d) =>
        setState(() => _dy = math.max(0, _dy + d.delta.dy)),
    onVerticalDragEnd: (d) {
      if (_dy > 80 || (d.primaryVelocity ?? 0) > 700) {
        Navigator.of(context).maybePop();
      } else {
        _release = _dy;
        _back.forward(from: 0);
      }
    },
    child: Transform.translate(offset: Offset(0, _dy), child: widget.child),
  );
}
