/// Trocar de aba arrastando para os lados (na tela inicial, entre Despesas
/// Mensais e Gastos Avulsos).
///
/// O que está dentro de um [TabSlide] acompanha o dedo, um pouco mais
/// devagar. Passou do ponto (ou foi um arrasto rápido), a aba troca e a lista
/// nova entra pelo lado; soltou antes, volta para o lugar. Na primeira e na
/// última aba o arrasto para fora quase não anda, para mostrar que acabou.
library;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'month_swipe.dart' show swipeDevices;
import 'motion.dart';

class TabSwipe extends StatefulWidget {
  const TabSwipe({
    super.key,
    required this.index,
    required this.count,
    required this.onChanged,
    required this.child,
    this.enabled = true,
  });

  final int index;
  final int count;
  final ValueChanged<int> onChanged;
  final Widget child;

  /// false: o arrasto não faz nada (por exemplo, no modo de seleção).
  final bool enabled;

  /// Velocidade mínima (px/s) para um arrasto rápido trocar a aba.
  static const minVelocity = 300.0;

  /// Parte da largura que, arrastada, já troca a aba ao soltar.
  static const threshold = 0.22;

  @override
  State<TabSwipe> createState() => _TabSwipeState();
}

class _TabSwipeState extends State<TabSwipe>
    with SingleTickerProviderStateMixin {
  /// Deslocamento da lista, em frações da largura (negativo = para a
  /// esquerda, rumo à próxima aba).
  late final AnimationController _offset = AnimationController.unbounded(
    vsync: this,
  );

  double _width = 360;
  double _raw = 0;
  bool _dragging = false;
  bool _armed = false;

  @override
  void dispose() {
    _offset.dispose();
    super.dispose();
  }

  /// Aba para onde o arrasto leva (null = não há aba daquele lado).
  int? _targetFor(double raw) {
    if (raw == 0) return null;
    final t = widget.index + (raw < 0 ? 1 : -1);
    return t >= 0 && t < widget.count ? t : null;
  }

  /// A lista anda menos que o dedo; sem aba daquele lado, quase nada.
  double _follow(double raw) {
    if (_targetFor(raw) == null) return raw * 0.08;
    final a = raw.abs();
    final eased = a <= 0.3 ? a : 0.3 + (a - 0.3) * 0.3;
    return raw.sign * eased * 0.6;
  }

  void _start(DragStartDetails _) {
    _offset.stop();
    _raw = 0;
    _dragging = true;
    _armed = false;
  }

  void _update(DragUpdateDetails d) {
    if (!_dragging) return;
    _raw += (d.primaryDelta ?? 0) / _width;
    _offset.value = _follow(_raw);
    final armed = _targetFor(_raw) != null && _raw.abs() >= TabSwipe.threshold;
    if (armed && !_armed) HapticFeedback.selectionClick();
    _armed = armed;
  }

  void _end(DragEndDetails d) {
    if (!_dragging) return;
    _dragging = false;
    final v = d.primaryVelocity ?? 0;
    int? target;
    if (v.abs() >= TabSwipe.minVelocity) {
      target = _targetFor(v < 0 ? -1 : 1);
    } else if (_raw.abs() >= TabSwipe.threshold) {
      target = _targetFor(_raw);
    }
    // A lista nova entra pelo lado (quem anima é a própria lista); aqui o
    // deslocamento só volta a zero.
    if (target != null) {
      _offset.value = 0;
      widget.onChanged(target);
    } else {
      _offset.animateTo(0, duration: Motion.medium, curve: Motion.curve);
    }
  }

  void _cancel() {
    if (!_dragging) return;
    _dragging = false;
    _offset.animateTo(0, duration: Motion.medium, curve: Motion.curve);
  }

  @override
  Widget build(BuildContext context) {
    final scope = _TabSwipeScope(
      offset: _offset,
      width: _width,
      child: widget.child,
    );
    if (!widget.enabled) return scope;
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        _width = w.isFinite && w > 0 ? w : MediaQuery.sizeOf(context).width;
        return GestureDetector(
          behavior: HitTestBehavior.translucent,
          supportedDevices: swipeDevices,
          onHorizontalDragStart: _start,
          onHorizontalDragUpdate: _update,
          onHorizontalDragEnd: _end,
          onHorizontalDragCancel: _cancel,
          child: _TabSwipeScope(
            offset: _offset,
            width: _width,
            child: widget.child,
          ),
        );
      },
    );
  }
}

class _TabSwipeScope extends InheritedWidget {
  const _TabSwipeScope({
    required this.offset,
    required this.width,
    required super.child,
  });

  final Animation<double> offset;
  final double width;

  static _TabSwipeScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_TabSwipeScope>();

  @override
  bool updateShouldNotify(_TabSwipeScope old) =>
      old.offset != offset || old.width != width;
}

/// Parte da tela que acompanha o dedo ao trocar de aba (a lista).
/// Fora de um [TabSwipe] não faz nada.
class TabSlide extends StatelessWidget {
  const TabSlide({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scope = _TabSwipeScope.maybeOf(context);
    if (scope == null) return child;
    return AnimatedBuilder(
      animation: scope.offset,
      child: RepaintBoundary(child: child),
      builder: (context, child) {
        final p = scope.offset.value;
        if (p == 0) return child!;
        return Transform.translate(
          offset: Offset(p * scope.width, 0),
          child: Opacity(
            opacity: (1 - p.abs() * 0.9).clamp(0.0, 1.0),
            child: child,
          ),
        );
      },
    );
  }
}
