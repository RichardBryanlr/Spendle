/// Animações de transição do app: curtas (200 a 300 ms), com curvas suaves,
/// e baratas (só deslocam e esmaecem o que já está desenhado).
library;

import 'package:material_ui/material_ui.dart';

/// Durações padrão, para tudo andar no mesmo ritmo.
abstract final class Motion {
  static const fast = Duration(milliseconds: 180);
  static const medium = Duration(milliseconds: 260);
  static const curve = Curves.easeOutCubic;
}

/// Como um [IndexedStack] (cada aba guarda o seu estado), mas a aba nova
/// aparece com um esmaecer e um leve deslizar para cima.
class FadeIndexedStack extends StatefulWidget {
  const FadeIndexedStack({
    super.key,
    required this.index,
    required this.children,
  });

  final int index;
  final List<Widget> children;

  @override
  State<FadeIndexedStack> createState() => _FadeIndexedStackState();
}

class _FadeIndexedStackState extends State<FadeIndexedStack>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: Motion.medium,
    value: 1,
  );
  late final _curve = CurvedAnimation(parent: _c, curve: Motion.curve);

  @override
  void didUpdateWidget(FadeIndexedStack old) {
    super.didUpdateWidget(old);
    if (old.index != widget.index) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _curve.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: _curve,
    child: SlideTransition(
      position: Tween(
        begin: const Offset(0, 0.02),
        end: Offset.zero,
      ).animate(_curve),
      child: IndexedStack(index: widget.index, children: widget.children),
    ),
  );
}

/// Troca o conteúdo deslizando para o lado de [direction] (+1: o novo vem
/// da direita, -1: da esquerda, 0: troca no lugar, esmaecendo e crescendo
/// de leve). Usado na troca de mês e de
/// aba das listas.
class SlideSwitcher extends StatelessWidget {
  const SlideSwitcher({
    super.key,
    required this.child,
    this.direction = 0,
    this.instant = false,
  });

  /// Precisa de uma chave diferente a cada troca.
  final Widget child;
  final int direction;

  /// Troca sem animar (quando quem está em volta já anima a troca).
  final bool instant;

  @override
  Widget build(BuildContext context) => ClipRect(
    child: AnimatedSwitcher(
      duration: instant ? Duration.zero : Motion.medium,
      reverseDuration: instant ? Duration.zero : Motion.fast,
      switchInCurve: Motion.curve,
      switchOutCurve: Curves.easeIn,
      layoutBuilder: (current, previous) =>
          Stack(fit: StackFit.expand, children: [...previous, ?current]),
      transitionBuilder: (child, anim) {
        final incoming = child.key == this.child.key;
        if (direction == 0) {
          // Troca no lugar: o novo cresce de leve enquanto aparece.
          return FadeTransition(
            opacity: anim,
            child: ScaleTransition(
              scale: Tween(
                begin: incoming ? 0.97 : 1.0,
                end: 1.0,
              ).animate(anim),
              child: child,
            ),
          );
        }
        final dx = 0.18 * direction * (incoming ? 1 : -1);
        return FadeTransition(
          opacity: anim,
          child: SlideTransition(
            position: Tween(
              begin: Offset(dx, 0),
              end: Offset.zero,
            ).animate(anim),
            child: child,
          ),
        );
      },
      child: child,
    ),
  );
}

/// Troca um rodapé por outro (o de sempre e o do modo de exclusão): o novo
/// sobe um pouco enquanto aparece, e o antigo esmaece.
class SwapIn extends StatelessWidget {
  const SwapIn({super.key, required this.swapKey, required this.child});

  /// Quando muda, o [child] novo entra animado.
  final Object swapKey;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: Motion.medium,
    reverseDuration: Motion.fast,
    switchInCurve: Motion.curve,
    switchOutCurve: Curves.easeIn,
    transitionBuilder: (child, anim) => FadeTransition(
      opacity: anim,
      child: SlideTransition(
        position: Tween(
          begin: const Offset(0, 0.35),
          end: Offset.zero,
        ).animate(anim),
        child: child,
      ),
    ),
    child: KeyedSubtree(key: ValueKey(swapKey), child: child),
  );
}

/// Lista cujas linhas novas entram crescendo e aparecendo, e as removidas
/// saem encolhendo, em vez de surgir e sumir de repente. As linhas precisam
/// de chave (a mesma chave = a mesma linha).
class AnimatedRowList extends StatefulWidget {
  const AnimatedRowList({super.key, required this.children, this.padding});

  final List<Widget> children;
  final EdgeInsetsGeometry? padding;

  @override
  State<AnimatedRowList> createState() => _AnimatedRowListState();
}

class _Entry {
  _Entry(this.key, this.child, this.controller);

  final Key key;
  Widget child;
  final AnimationController controller;
  bool leaving = false;
}

class _AnimatedRowListState extends State<AnimatedRowList>
    with TickerProviderStateMixin {
  final _entries = <_Entry>[];

  Key _keyOf(Widget w, int i) => w.key ?? ValueKey<int>(i);

  _Entry _entry(Key key, Widget child, {required bool animate}) => _Entry(
    key,
    child,
    AnimationController(
      vsync: this,
      duration: Motion.medium,
      reverseDuration: Motion.fast,
      value: animate ? 0 : 1,
    ),
  );

  @override
  void initState() {
    super.initState();
    for (final (i, w) in widget.children.indexed) {
      _entries.add(_entry(_keyOf(w, i), w, animate: false));
    }
  }

  @override
  void didUpdateWidget(AnimatedRowList old) {
    super.didUpdateWidget(old);
    final next = <Key, Widget>{
      for (final (i, w) in widget.children.indexed) _keyOf(w, i): w,
    };
    final byKey = {for (final e in _entries) e.key: e};
    // Linhas que saíram: encolhem e somem; ficam no mesmo lugar enquanto isso.
    for (final e in _entries) {
      if (!next.containsKey(e.key) && !e.leaving) {
        e.leaving = true;
        e.controller.reverse().whenCompleteOrCancel(() {
          if (!mounted || !e.leaving) return;
          setState(() => _entries.remove(e));
          e.controller.dispose();
        });
      }
    }
    // Nova ordem: as linhas atuais na ordem pedida, com as que estão saindo
    // encaixadas onde estavam.
    final merged = <_Entry>[];
    var cursor = 0;
    final leaving = [
      for (final (i, e) in _entries.indexed)
        if (e.leaving && !next.containsKey(e.key)) (i, e),
    ];
    var li = 0;
    for (final k in next.keys) {
      while (li < leaving.length && leaving[li].$1 <= cursor) {
        merged.add(leaving[li].$2);
        li++;
      }
      final existing = byKey[k];
      if (existing != null) {
        existing.child = next[k]!;
        if (existing.leaving) {
          existing.leaving = false;
          existing.controller.forward();
        }
        merged.add(existing);
      } else {
        merged.add(_entry(k, next[k]!, animate: true)..controller.forward());
      }
      cursor++;
    }
    while (li < leaving.length) {
      merged.add(leaving[li].$2);
      li++;
    }
    _entries
      ..clear()
      ..addAll(merged);
  }

  @override
  void dispose() {
    for (final e in _entries) {
      e.controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: widget.padding,
    children: [
      for (final e in _entries)
        _RowTransition(
          key: e.key,
          animation: e.controller,
          child: e.leaving ? IgnorePointer(child: e.child) : e.child,
        ),
    ],
  );
}

class _RowTransition extends StatelessWidget {
  const _RowTransition({
    super.key,
    required this.animation,
    required this.child,
  });

  final Animation<double> animation;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final curve = animation.drive(CurveTween(curve: Motion.curve));
    return SizeTransition(
      sizeFactor: curve,
      alignment: Alignment.topCenter,
      child: FadeTransition(
        opacity: curve,
        child: SlideTransition(
          position: Tween(
            begin: const Offset(0, 0.15),
            end: Offset.zero,
          ).animate(curve),
          child: child,
        ),
      ),
    );
  }
}

/// Valor em dinheiro que "conta" até o número novo quando muda (troca de
/// mês, despesa paga), em vez de trocar de repente.
class CountingCents extends StatelessWidget {
  const CountingCents({
    super.key,
    required this.cents,
    required this.format,
    required this.builder,
  });

  final int cents;
  final String Function(int cents) format;
  final Widget Function(BuildContext context, String text) builder;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(end: cents.toDouble()),
    duration: const Duration(milliseconds: 380),
    curve: Motion.curve,
    builder: (context, value, _) => builder(context, format(value.round())),
  );
}
