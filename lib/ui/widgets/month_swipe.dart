/// Trocar de mês arrastando para os lados.
///
/// O conteúdo do mês acompanha o dedo, e na beirada aparece o nome do mês
/// para onde você está indo. Passou do ponto (ou foi um arrasto rápido), o
/// mês atual sai pelo lado e o novo entra pelo outro, como virar uma página.
/// Soltou antes, tudo volta para o lugar. Trocar pelas setas também faz o mês
/// novo entrar pelo lado certo.
library;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/year_month.dart';
import '../../state/providers.dart';
import '../platform/device_kind.dart';
import '../theme/spendle_theme.dart';
import 'motion.dart';

/// Área onde arrastar para os lados troca o mês: para a esquerda vai para o
/// próximo, para a direita volta. O que deve andar junto com o dedo fica
/// dentro de um [MonthSlide].
///
/// Com [anywhere] false, só arrastar sobre um [MonthSwipeHandle] (a data do
/// topo) troca o mês; o resto da tela fica livre para outros arrastos.
class MonthSwipe extends ConsumerStatefulWidget {
  const MonthSwipe({super.key, required this.child, this.anywhere = true});

  final Widget child;
  final bool anywhere;

  /// Velocidade mínima (px/s) para um arrasto rápido trocar o mês.
  static const minVelocity = 250.0;

  /// Parte da largura que, arrastada, já troca o mês ao soltar.
  static const threshold = 0.25;

  @override
  ConsumerState<MonthSwipe> createState() => _MonthSwipeState();
}

class _MonthSwipeState extends ConsumerState<MonthSwipe>
    with SingleTickerProviderStateMixin {
  /// Deslocamento do conteúdo, em frações da largura: negativo = puxado para
  /// a esquerda (rumo ao próximo mês).
  late final AnimationController _offset = AnimationController.unbounded(
    vsync: this,
  );

  /// Mês para onde o arrasto leva (null quando ninguém está arrastando).
  final _target = ValueNotifier<YearMonth?>(null);

  double _width = 360;

  /// Quanto o dedo andou, sem a resistência das pontas.
  double _raw = 0;
  bool _dragging = false;
  bool _leaving = false;
  bool _armed = false;

  @override
  void dispose() {
    _offset.dispose();
    _target.dispose();
    super.dispose();
  }

  bool get _reduceMotion => MediaQuery.disableAnimationsOf(context);

  /// Depois de meia tela o conteúdo anda cada vez menos (resistência).
  static double _resist(double raw) {
    final a = raw.abs();
    if (a <= 0.5) return raw;
    return raw.sign * (0.5 + (a - 0.5) * 0.35);
  }

  void _start(DragStartDetails _) {
    if (_leaving) return;
    _offset.stop();
    _raw = _offset.value;
    _dragging = true;
    _armed = _raw.abs() >= MonthSwipe.threshold;
  }

  void _update(DragUpdateDetails d) {
    if (!_dragging) return;
    _raw += (d.primaryDelta ?? 0) / _width;
    _offset.value = _resist(_raw);
    final month = ref.read(selectedMonthProvider);
    _target.value = _raw == 0 ? null : (_raw < 0 ? month.next : month.previous);
    final armed = _raw.abs() >= MonthSwipe.threshold;
    if (armed && !_armed) HapticFeedback.selectionClick();
    _armed = armed;
  }

  void _end(DragEndDetails d) {
    if (!_dragging) return;
    _dragging = false;
    final v = d.primaryVelocity ?? 0;
    // +1: próximo mês, -1: mês anterior, 0: volta para o lugar.
    var dir = 0;
    if (v.abs() >= MonthSwipe.minVelocity) {
      dir = v < 0 ? 1 : -1;
    } else if (_raw.abs() >= MonthSwipe.threshold) {
      dir = _raw < 0 ? 1 : -1;
    }
    if (dir == 0) {
      _cancel();
    } else {
      _commit(dir);
    }
  }

  void _cancel() {
    _dragging = false;
    _target.value = null;
    _offset.animateTo(0, duration: Motion.medium, curve: Motion.curve);
  }

  Future<void> _commit(int dir) async {
    final month = ref.read(selectedMonthProvider);
    _target.value = dir > 0 ? month.next : month.previous;
    _leaving = true;
    if (!_reduceMotion) {
      // O mês atual termina de sair pelo lado para onde foi puxado.
      final to = -dir * 0.6;
      final left = ((to - _offset.value).abs() / 0.6).clamp(0.2, 1.0);
      await _offset
          .animateTo(to, duration: Motion.fast * left, curve: Curves.easeIn)
          .orCancel
          .catchError((_) {});
    }
    if (!mounted) return;
    _leaving = false;
    _target.value = null;
    final notifier = ref.read(selectedMonthProvider.notifier);
    dir > 0 ? notifier.next() : notifier.previous();
  }

  /// O mês novo entra pelo lado de onde veio (pelas setas também).
  void _enter(YearMonth prev, YearMonth next) {
    if (_dragging) return;
    if (_reduceMotion) {
      _offset.value = 0;
      return;
    }
    final dir = next.isAfter(prev) ? 1 : -1;
    _offset.value = dir * 0.45;
    _offset.animateTo(0, duration: Motion.medium, curve: Motion.curve);
  }

  /// Arrastos que trocam o mês sobre [child].
  Widget _gestures(Widget child) => GestureDetector(
    behavior: HitTestBehavior.translucent,
    // No computador o mouse fica de fora (arrastar com ele é para
    // selecionar texto e mover a janela); tela de toque e touchpad com
    // dois dedos trocam o mês.
    supportedDevices: swipeDevices,
    onHorizontalDragStart: _start,
    onHorizontalDragUpdate: _update,
    onHorizontalDragEnd: _end,
    onHorizontalDragCancel: () {
      if (_dragging) _cancel();
    },
    child: child,
  );

  @override
  Widget build(BuildContext context) {
    ref.listen(selectedMonthProvider, (prev, next) {
      if (prev != null && prev != next) _enter(prev, next);
    });
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        _width = w.isFinite && w > 0 ? w : MediaQuery.sizeOf(context).width;
        final scope = _MonthSwipeScope(
          state: this,
          offset: _offset,
          target: _target,
          width: _width,
          child: widget.child,
        );
        return widget.anywhere ? _gestures(scope) : scope;
      },
    );
  }
}

/// Aparelhos cujo arrasto para os lados troca o mês ou a aba: no celular
/// todos; no computador o mouse fica de fora.
Set<PointerDeviceKind>? get swipeDevices => isMobileDevice
    ? null
    : const {
        PointerDeviceKind.touch,
        PointerDeviceKind.stylus,
        PointerDeviceKind.invertedStylus,
        PointerDeviceKind.trackpad,
      };

/// Parte da tela onde arrastar para os lados troca o mês, dentro de um
/// [MonthSwipe] com `anywhere: false` (na tela inicial, a data do topo).
class MonthSwipeHandle extends StatelessWidget {
  const MonthSwipeHandle({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scope = _MonthSwipeScope.maybeOf(context);
    if (scope == null || scope.state.widget.anywhere) return child;
    return scope.state._gestures(child);
  }
}

class _MonthSwipeScope extends InheritedWidget {
  const _MonthSwipeScope({
    required this.state,
    required this.offset,
    required this.target,
    required this.width,
    required super.child,
  });

  final _MonthSwipeState state;
  final Animation<double> offset;
  final ValueListenable<YearMonth?> target;
  final double width;

  static _MonthSwipeScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_MonthSwipeScope>();

  @override
  bool updateShouldNotify(_MonthSwipeScope old) =>
      old.state != state ||
      old.offset != offset ||
      old.target != target ||
      old.width != width;
}

/// Parte da tela que anda junto com o dedo ao trocar de mês (lista, saldo).
/// Com [peek], mostra na beirada o nome do mês para onde se está indo.
/// Fora de um [MonthSwipe] não faz nada.
class MonthSlide extends StatelessWidget {
  const MonthSlide({super.key, required this.child, this.peek = false});

  final Widget child;
  final bool peek;

  @override
  Widget build(BuildContext context) {
    final scope = _MonthSwipeScope.maybeOf(context);
    if (scope == null) return child;
    final moving = AnimatedBuilder(
      animation: scope.offset,
      // O conteúdo é desenhado uma vez e só deslocado a cada quadro.
      child: RepaintBoundary(child: child),
      builder: (context, child) {
        final p = scope.offset.value;
        return Transform.translate(
          offset: Offset(p * scope.width, 0),
          child: Opacity(
            opacity: (1 - p.abs() * 1.3).clamp(0.0, 1.0),
            child: child,
          ),
        );
      },
    );
    if (!peek) return moving;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        moving,
        Positioned.fill(
          child: IgnorePointer(
            child: _MonthPeek(offset: scope.offset, target: scope.target),
          ),
        ),
      ],
    );
  }
}

/// Etiqueta com o mês de destino, que entra pela beirada enquanto se arrasta
/// e fica cheia (com a cor do tema) quando soltar já troca o mês.
class _MonthPeek extends StatelessWidget {
  const _MonthPeek({required this.offset, required this.target});

  final Animation<double> offset;
  final ValueListenable<YearMonth?> target;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return ValueListenableBuilder<YearMonth?>(
      valueListenable: target,
      builder: (context, month, _) {
        if (month == null) return const SizedBox.shrink();
        return AnimatedBuilder(
          animation: offset,
          builder: (context, _) {
            final p = offset.value;
            if (p == 0) return const SizedBox.shrink();
            final forward = p < 0;
            final t = (p.abs() / MonthSwipe.threshold).clamp(0.0, 1.0);
            final armed = t >= 1;
            // Fundo cheio, para o nome ler bem por cima das linhas.
            final bg = armed
                ? c.mainButtons
                : Color.alphaBlend(c.secondaryButtonBg, c.window);
            final fg = armed
                ? SpendleColors.readableOn(Colors.white, c.mainButtons)
                : SpendleColors.readableOn(c.secondaryButtonText, bg);
            final name = month.longLabel();
            final label = name.isEmpty
                ? name
                : name[0].toUpperCase() + name.substring(1);
            final icon = Icon(
              forward
                  ? Icons.chevron_right_rounded
                  : Icons.chevron_left_rounded,
              size: 20,
              color: fg,
            );
            final chip = AnimatedContainer(
              duration: Motion.fast,
              curve: Motion.curve,
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(20),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: armed ? 0.18 : 0.1),
                    blurRadius: 12,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!forward) icon,
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(
                      label,
                      style: TextStyle(
                        color: fg,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (forward) icon,
                ],
              ),
            );
            return Align(
              alignment: forward ? Alignment.centerRight : Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Opacity(
                  opacity: Curves.easeOut.transform((t * 2).clamp(0.0, 1.0)),
                  child: Transform.translate(
                    offset: Offset((forward ? 1 : -1) * (1 - t) * 28, 0),
                    child: Transform.scale(
                      scale: armed ? 1.0 : 0.94,
                      child: chip,
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}
