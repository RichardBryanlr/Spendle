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
  });

  final Widget child;
  final double radius;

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
    final shape = BorderRadius.circular(radius);
    return ClipRRect(
      borderRadius: shape,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: DecoratedBox(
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
          child: child,
        ),
      ),
    );
  }
}

/// Fundo ambiente: manchas grandes e desfocadas nas cores do tema, com
/// granulado por cima. É o que dá profundidade ao vidro.
class AmbientBackground extends StatelessWidget {
  const AmbientBackground({super.key});

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final dark = c.brightness == Brightness.dark;
    return LayoutBuilder(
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
        ) => Positioned(
          left: left - size / 2,
          top: top - size / 2,
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color.withValues(alpha: alpha),
            ),
          ),
        );
        return DecoratedBox(
          decoration: BoxDecoration(color: dark ? c.window : c.frame),
          child: Stack(
            fit: StackFit.expand,
            children: [
              ImageFiltered(
                imageFilter: ImageFilter.blur(
                  sigmaX: 90,
                  sigmaY: 90,
                  tileMode: TileMode.decal,
                ),
                child: Stack(
                  children: [
                    blob(
                      w * 0.12,
                      h * 0.15,
                      r * 1.4,
                      c.mainButtons,
                      dark ? 0.55 : 0.45,
                    ),
                    blob(
                      w * 0.92,
                      h * 0.35,
                      r * 1.1,
                      c.accent,
                      dark ? 0.22 : 0.55,
                    ),
                    blob(
                      w * 0.35,
                      h * 0.95,
                      r * 1.3,
                      c.mainButtons,
                      dark ? 0.35 : 0.3,
                    ),
                  ],
                ),
              ),
              DecoratedBox(
                decoration: BoxDecoration(image: noiseImage(opacity: 0.06)),
              ),
            ],
          ),
        );
      },
    );
  }
}
