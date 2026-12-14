import 'dart:math' as math;
import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import '../theme/spendle_theme.dart';

/// Textura de granulado (noise) aplicada por cima do vidro e do fundo.
const _noise = AssetImage('assets/textures/noise.png');

DecorationImage noiseImage({double opacity = 0.05}) => DecorationImage(
  image: _noise,
  repeat: ImageRepeat.repeat,
  opacity: opacity,
  scale: 2,
  filterQuality: FilterQuality.none,
);

/// Vidro fosco: desfoca o que está atrás, pinta uma camada translúcida da
/// cor do tema, um granulado sutil e uma borda fina de luz.
///
/// Desempenho: desfocar o fundo (BackdropFilter) é a operação mais cara que
/// o Flutter faz, e ela é refeita a cada quadro (rolagem, animação e
/// teclado). Por isso um vidro dentro de outro vidro não desfoca: atrás dele
/// só existe a superfície lisa do vidro de fora, então o desfoque não mudaria
/// nada na tela. Com `blur: 0` o vidro também não desfoca.
class Glass extends StatelessWidget {
  const Glass({
    super.key,
    required this.child,
    this.radius = 24,
    this.color,
    this.opacity = 0.62,
    this.blur = 24,
    this.noise = 0.045,
    this.border = true,
    this.bottomRadius,
  });

  final Widget child;
  final double radius;

  /// Raio dos cantos de baixo, se diferente de [radius] (painel que encosta
  /// na borda de baixo da tela).
  final double? bottomRadius;

  /// Cor do vidro; padrão: a cor da janela do tema.
  final Color? color;
  final double opacity;
  final double blur;
  final double noise;
  final bool border;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final dark = c.brightness == Brightness.dark;
    final shape = BorderRadius.vertical(
      top: Radius.circular(radius),
      bottom: Radius.circular(bottomRadius ?? radius),
    );
    final surface = DecoratedBox(
      decoration: BoxDecoration(
        color: (color ?? c.window).withValues(alpha: opacity),
        image: noise > 0 ? noiseImage(opacity: noise) : null,
        borderRadius: shape,
        border: border
            ? Border.all(
                color: dark
                    ? Colors.white.withValues(alpha: 0.08)
                    : Colors.white.withValues(alpha: 0.7),
              )
            : null,
      ),
      // Avisa os vidros de dentro que eles já estão sobre um vidro.
      child: _InsideGlass(child: child),
    );
    final blurs = blur > 0 && !_InsideGlass.isAbove(context);
    return ClipRRect(
      borderRadius: shape,
      child: blurs
          ? BackdropFilter(
              filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
              child: surface,
            )
          : surface,
    );
  }
}

/// Marca a parte da tela que fica dentro de um [Glass].
class _InsideGlass extends InheritedWidget {
  const _InsideGlass({required super.child});

  static bool isAbove(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_InsideGlass>() != null;

  @override
  bool updateShouldNotify(_InsideGlass oldWidget) => false;
}

/// Fundo ambiente: manchas grandes e desfocadas nas cores do tema, com
/// granulado por cima. É o que dá profundidade ao vidro.
///
/// Desempenho: antes as manchas eram círculos desfocados na hora
/// (ImageFiltered com desfoque 90 na tela inteira), e esse desfoque era
/// refeito a cada quadro. Agora cada mancha é um degradê radial que já tem o
/// formato exato de um círculo desfocado (ver [_blurredDiskStops]), então a
/// aparência é a mesma e o custo é quase zero.
class AmbientBackground extends StatelessWidget {
  const AmbientBackground({super.key, this.noise = true});

  /// Granulado por cima do fundo. Fica desligado quando um vidro cobre a
  /// tela toda, porque ali o granulado do próprio vidro já basta.
  final bool noise;

  /// Quanto as manchas são desfocadas (o mesmo valor de antes).
  static const _blur = 90.0;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final dark = c.brightness == Brightness.dark;
    return RepaintBoundary(
      child: LayoutBuilder(
        builder: (context, box) {
          final w = box.maxWidth;
          final h = box.maxHeight;
          final r = (w < h ? w : h) * 0.55;
          Widget blob(
            double left,
            double top,
            double size,
            Color color,
            double alpha,
          ) {
            final stops = _blurredDiskStops(radius: size / 2, sigma: _blur);
            final reach = stops.reach;
            return Positioned(
              left: left - reach,
              top: top - reach,
              child: SizedBox(
                width: reach * 2,
                height: reach * 2,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      colors: [
                        for (final cover in stops.coverage)
                          color.withValues(alpha: alpha * cover),
                      ],
                      stops: stops.positions,
                    ),
                  ),
                ),
              ),
            );
          }

          return DecoratedBox(
            decoration: BoxDecoration(color: dark ? c.window : c.frame),
            child: Stack(
              fit: StackFit.expand,
              clipBehavior: Clip.hardEdge,
              children: [
                blob(
                  w * 0.12,
                  h * 0.15,
                  r * 1.4,
                  c.mainButtons,
                  dark ? 0.55 : 0.45,
                ),
                blob(w * 0.92, h * 0.35, r * 1.1, c.accent, dark ? 0.22 : 0.55),
                blob(
                  w * 0.35,
                  h * 0.95,
                  r * 1.3,
                  c.mainButtons,
                  dark ? 0.35 : 0.3,
                ),
                if (noise)
                  DecoratedBox(
                    decoration: BoxDecoration(image: noiseImage(opacity: 0.06)),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Degradê radial com o formato de um círculo desfocado.
typedef _BlurStops = ({
  double reach,
  List<double> positions,
  List<double> coverage,
});

/// Calcula, para um círculo de raio [radius] desfocado com [sigma], quanto
/// da cor sobra a cada distância do centro (1 = cor cheia, 0 = nada).
///
/// É a mesma conta que o desfoque gaussiano faz: a cor num ponto é a média
/// do círculo pesada por um sino centrado nesse ponto. [reach] é até onde a
/// mancha vai (3 sigmas além da borda, onde sobra menos de 0,1%).
_BlurStops _blurredDiskStops({required double radius, required double sigma}) {
  const count = 16;
  final reach = radius + 3 * sigma;
  final positions = <double>[];
  final coverage = <double>[];
  for (var i = 0; i < count; i++) {
    final t = i / (count - 1);
    positions.add(t);
    final cover = _diskCoverage(t * reach, radius, sigma);
    coverage.add(cover.clamp(0.0, 1.0));
  }
  return (reach: reach, positions: positions, coverage: coverage);
}

/// Fração de um círculo de raio [radius] "vista" por um sino gaussiano de
/// largura [sigma] centrado a [distance] do centro do círculo.
/// Integral em anéis (regra de Simpson).
double _diskCoverage(double distance, double radius, double sigma) {
  const steps = 48;
  final s2 = sigma * sigma;
  final h = radius / steps;
  var sum = 0.0;
  for (var i = 0; i <= steps; i++) {
    final rho = i * h;
    final d = distance - rho;
    final bell = math.exp(-d * d / (2 * s2));
    final f = rho / s2 * bell * _besselI0Scaled(distance * rho / s2);
    final weight = (i == 0 || i == steps) ? 1 : (i.isOdd ? 4 : 2);
    sum += weight * f;
  }
  return sum * h / 3;
}

/// Função de Bessel I0(x) multiplicada por e^-x, para não estourar com x
/// grande (aproximação de Abramowitz e Stegun, 9.8.1 e 9.8.2).
double _besselI0Scaled(double x) {
  if (x <= 3.75) {
    final t = (x / 3.75) * (x / 3.75);
    return _poly(_i0Small, t) * math.exp(-x);
  }
  return _poly(_i0Large, 3.75 / x) / math.sqrt(x);
}

const _i0Small = [
  1.0, 3.5156229, 3.0899424, 1.2067492, 0.2659732, 0.0360768, 0.0045813, //
];
const _i0Large = [
  0.39894228, 0.01328592, 0.00225319, -0.00157565, 0.00916281, //
  -0.02057706, 0.02635537, -0.01647633, 0.00392377,
];

/// c0 + c1·t + c2·t² + ...
double _poly(List<double> coefficients, double t) {
  var result = 0.0;
  for (final c in coefficients.reversed) {
    result = result * t + c;
  }
  return result;
}
