/// Apresentação de cada aba e das telas principais: na primeira vez que a
/// pessoa entra, um painel com uma simulação do app de verdade (um celular
/// em miniatura, com o dedo tocando, digitando, deslizando e segurando, e
/// os valores mudando como mudariam), uma legenda de poucas palavras e uma
/// frase sobre para que a tela serve.
///
/// Só abre na tela que está aberta, uma de cada vez, e não volta mais (até
/// que a pessoa peça em Ajustes, "Mostrar as dicas de novo").
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/i18n.dart';
import '../../core/money.dart';
import '../../core/year_month.dart';
import '../../ui/platform/device_kind.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/spendle_widgets.dart';
import 'tutorial.dart';

export 'tutorial.dart' show TabIntro;

bool _open = false;

/// Uma apresentação está aberta agora (outra pergunta espera a vez).
bool get tabIntroOpen => _open;

/// Mostra a apresentação se ela ainda não foi vista neste aparelho.
Future<void> showTabIntroIfNeeded(BuildContext context, TabIntro intro) async {
  final tutorial = Tutorial.instance;
  await tutorial.load();
  if (_open || !context.mounted || !tutorial.shouldShowIntro(intro)) return;
  _open = true;
  tutorial.noteIntroShown();
  try {
    await showTabIntro(context, intro);
  } finally {
    _open = false;
  }
  await tutorial.markIntroSeen(intro);
}

/// Abre o painel da apresentação (no celular, o painel de baixo; no
/// computador, um diálogo). Tocar fora ou arrastar para baixo também fecha.
Future<void> showTabIntro(BuildContext context, TabIntro intro) =>
    showSpendleDialog<void>(
      context,
      width: 400,
      builder: (ctx) => TabIntroPanel(intro: intro, touch: isMobileDevice),
    );

/// Conteúdo do painel: a simulação com a legenda, o nome da tela, uma frase
/// e o botão.
class TabIntroPanel extends StatelessWidget {
  const TabIntroPanel({super.key, required this.intro, required this.touch});

  final TabIntro intro;

  /// Celular: deslizar e segurar. Computador: clicar.
  final bool touch;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final short = MediaQuery.sizeOf(context).height < 700;
    return Semantics(
      container: true,
      label: tr('Apresentação: {0}', [tr(intro.title)]),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TabIntroAnimation(
            scenes: introScenes(intro, touch: touch),
            height: short ? 230 : 300,
          ),
          const SizedBox(height: 12),
          Text(
            tr(intro.title),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: c.text,
              fontSize: 20,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            tr(intro.text),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: c.text.withValues(alpha: 0.8),
              fontSize: 14.5,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 16),
          PillButton(
            label: tr('Entendi'),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }
}

/// Uma cena da simulação: a legenda (o gesto, em poucas palavras), o
/// desenho no instante t (de 0 a 1) e quanto tempo ela dura.
class IntroScene {
  const IntroScene(this.caption, this.draw, {this.seconds = 3.6});

  final String caption;
  final Widget Function(BuildContext context, double t) draw;
  final double seconds;
}

/// As cenas de cada tela.
List<IntroScene> introScenes(
  TabIntro intro, {
  required bool touch,
}) => switch (intro) {
  TabIntro.home => [
    IntroScene(
      'Toque no + para lançar',
      (context, t) => _homeAdd(context, t, touch: touch),
      seconds: 6.5,
    ),
    IntroScene(
      touch ? 'Deslize para trocar de aba' : 'Toque na aba para trocar',
      (context, t) => _homeSwitch(context, t, touch: touch),
    ),
    IntroScene(
      touch ? 'Deslize o mês para trocar' : 'Use as setas para trocar o mês',
      (context, t) => _homeMonth(context, t, touch: touch),
    ),
    if (touch)
      const IntroScene('Segure para marcar várias', _homeHold, seconds: 4),
    IntroScene(
      'Toque no (i) para ver a conta',
      (context, t) => _homeInfo(context, t, touch: touch),
      seconds: 4.2,
    ),
  ],
  TabIntro.shopping => const [
    IntroScene('Leia o código de barras', _shoppingScan, seconds: 5),
    IntroScene('Toque no item ao pegar', _shoppingCheck),
    IntroScene('Cada mercado tem a sua lista', _shoppingMarkets),
  ],
  TabIntro.vouchers => const [
    IntroScene('Crie o vale em Novo vale', _voucherAdd, seconds: 5.5),
    IntroScene('O gasto sai do saldo do vale', _voucherSpend, seconds: 5.5),
  ],
  TabIntro.settings => const [
    IntroScene('Tudo do app fica aqui', _settingsScroll),
    IntroScene('Toque para ver o tour completo', _settingsTour, seconds: 4.2),
  ],
  TabIntro.plan => const [
    IntroScene('Tudo para o futuro num lugar só', _planOpen, seconds: 4.2),
    IntroScene('Toque em Guardar', _goalsSave, seconds: 5.5),
  ],
  TabIntro.goals => const [
    IntroScene('Toque em Guardar', _goalsSave, seconds: 5.5),
    IntroScene('Crie uma meta no +', _goalsNew, seconds: 4.5),
  ],
  TabIntro.households => const [
    IntroScene('Convide quem mora com você', _houseInvite, seconds: 4.2),
    IntroScene('Cada um vê a sua parte', _houseSplit, seconds: 4.5),
  ],
  TabIntro.financing => const [
    IntroScene('Valor, juros e prazo', _financingNew, seconds: 5.5),
    IntroScene('A parcela entra todo mês', _financingMonth, seconds: 4.2),
  ],
  TabIntro.cards => const [
    IntroScene('Escolha o banco', _cardsBank, seconds: 4.2),
    IntroScene('O fechamento decide a fatura', _cardsClosing, seconds: 5),
  ],
  TabIntro.billImport => const [
    IntroScene('Escolha o arquivo do banco', _billFile, seconds: 4.2),
    IntroScene('Confira e lance', _billLaunch, seconds: 4.5),
  ],
};

/// Toca as cenas em sequência, duas vezes, e para na última imagem (o botão
/// continua lá). Sem animações no aparelho: passa uma vez só.
class TabIntroAnimation extends StatefulWidget {
  const TabIntroAnimation({
    super.key,
    required this.scenes,
    this.loops = 2,
    this.height = 300,
  });

  final List<IntroScene> scenes;
  final int loops;
  final double height;

  @override
  State<TabIntroAnimation> createState() => _TabIntroAnimationState();
}

class _TabIntroAnimationState extends State<TabIntroAnimation>
    with SingleTickerProviderStateMixin {
  late final double _total = widget.scenes.fold(0.0, (s, e) => s + e.seconds);
  late final _c = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: (_total * 1000).round()),
  );
  int _loop = 0;

  @override
  void initState() {
    super.initState();
    _c.addStatusListener((status) {
      if (status != AnimationStatus.completed || !mounted) return;
      _loop++;
      final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
      if (_loop < widget.loops && !reduced) _c.forward(from: 0);
    });
    _c.forward();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  /// A cena do instante e o tempo dentro dela.
  (int, double) _sceneAt(double value) {
    var s = value * _total;
    for (final (i, scene) in widget.scenes.indexed) {
      if (s <= scene.seconds || i == widget.scenes.length - 1) {
        return (i, (s / scene.seconds).clamp(0.0, 1.0));
      }
      s -= scene.seconds;
    }
    return (0, 0);
  }

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final n = widget.scenes.length;
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final (i, t) = _sceneAt(_c.value);
        final scene = widget.scenes[i];
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ExcludeSemantics(
              child: MediaQuery.withNoTextScaling(
                child: SizedBox(
                  height: widget.height,
                  child: FittedBox(
                    child: SizedBox.fromSize(
                      size: _stage,
                      child: _Phone(child: scene.draw(context, t)),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              child: Container(
                key: ValueKey(i),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: c.strong.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  tr(scene.caption),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: c.text,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            if (n > 1) ...[
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var k = 0; k < n; k++)
                    Container(
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      width: k == i ? 16 : 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: k == i ? c.strong : c.fieldBorder,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                ],
              ),
            ],
          ],
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// O celular em miniatura: 200 × 360. Tudo é desenhado nessas coordenadas; a
// tela do celular vai de 6 a 194 na largura e de 6 a 354 na altura.

const _stage = Size(200, 360);
const _bezel = 6.0;

class _Phone extends StatelessWidget {
  const _Phone({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return Container(
      decoration: BoxDecoration(
        color: Color.lerp(c.text, Colors.black, 0.4),
        borderRadius: BorderRadius.circular(30),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.18),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      padding: const EdgeInsets.all(_bezel),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: ColoredBox(
          color: c.window,
          child: _Canvas(offset: const Offset(_bezel, _bezel), child: child),
        ),
      ),
    );
  }
}

/// Mostra [child] (desenhado nas coordenadas do palco) a partir de
/// [offset], recortado no tamanho de quem o contém.
class _Canvas extends StatelessWidget {
  const _Canvas({required this.offset, required this.child});

  final Offset offset;
  final Widget child;

  @override
  Widget build(BuildContext context) => ClipRect(
    child: OverflowBox(
      alignment: Alignment.topLeft,
      minWidth: _stage.width,
      maxWidth: _stage.width,
      minHeight: _stage.height,
      maxHeight: _stage.height,
      child: Transform.translate(
        offset: -offset,
        child: SizedBox.fromSize(
          size: _stage,
          // Cada cena ocupa o palco inteiro, mesmo quando uma peça dela
          // (o dedo, um painel) está escondida.
          child: Stack(
            fit: StackFit.expand,
            clipBehavior: Clip.none,
            children: [child],
          ),
        ),
      ),
    ),
  );
}

/// Avanço de 0 a 1 entre [a] e [b] do tempo da cena.
double _seg(double t, double a, double b, [Curve curve = Curves.easeInOut]) =>
    curve.transform(((t - a) / (b - a)).clamp(0.0, 1.0));

/// Aparece entre [inA] e [inB] e some entre [outA] e [outB].
double _showing(double t, double inA, double inB, double outA, double outB) =>
    _seg(t, inA, inB) * (1 - _seg(t, outA, outB));

/// Um toque rápido em volta de [at]: 0 fora dele, 1 no meio.
double _tap(double t, double at) =>
    _showing(t, at - 0.02, at, at + 0.02, at + 0.06);

/// O dedo indo de [from] a [to] entre [a] e [b].
Offset _path(double t, Offset from, Offset to, double a, double b) =>
    Offset.lerp(from, to, _seg(t, a, b))!;

/// Texto sendo digitado: aparece letra por letra.
String _typed(String text, double p) =>
    text.substring(0, (text.length * p.clamp(0.0, 1.0)).round());

int _lerpCents(int a, int b, double p) => (a + (b - a) * p).round();

/// Valor sendo digitado, de centavo em centavo até [cents].
String _typedCents(int cents, double p, {int step = 100}) =>
    formatCents((cents * p.clamp(0.0, 1.0)).round() ~/ step * step);

/// Uma camada do tamanho da tela, para juntar várias peças.
Widget _layer(List<Widget> children) => Positioned.fill(
  child: Stack(clipBehavior: Clip.none, children: children),
);

/// Uma camada que aparece ([opacity]) e pode vir deslizando ([dy]).
Widget _fade(double opacity, List<Widget> children, {double dy = 0}) =>
    Positioned.fill(
      child: Opacity(
        opacity: opacity.clamp(0.0, 1.0),
        child: Transform.translate(
          offset: Offset(0, dy),
          child: Stack(clipBehavior: Clip.none, children: children),
        ),
      ),
    );

TextStyle _small(
  BuildContext context, {
  bool bold = false,
  Color? color,
  double size = 8.5,
}) => TextStyle(
  color: color ?? SpendleColors.of(context).text,
  fontSize: size,
  fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
  height: 1.2,
);

Widget _at(double x, double y, Widget child, {double? width, double? height}) =>
    Positioned(left: x, top: y, width: width, height: height, child: child);

Widget _label(
  BuildContext context,
  double x,
  double y,
  String text, {
  double? width,
  TextAlign align = TextAlign.left,
  bool bold = false,
  double size = 8,
  Color? color,
}) => _at(
  x,
  y,
  width: width,
  Text(
    text,
    maxLines: 1,
    softWrap: false,
    overflow: TextOverflow.clip,
    textAlign: align,
    style: _small(context, bold: bold, size: size, color: color),
  ),
);

/// Pílula de valor, como as da tela inicial.
Widget _valuePill(
  BuildContext context,
  double x,
  double y,
  double w,
  int cents, {
  String kind = 'primary',
  double glow = 0,
}) {
  final c = SpendleColors.of(context);
  final (bg, fg) = switch (kind) {
    'accent' => (c.accent, c.onAccent),
    'field' => (c.fieldFill, c.onField),
    _ => (c.salaryBg, c.salaryText),
  };
  return _at(
    x,
    y,
    width: w,
    height: 18,
    Container(
      alignment: Alignment.center,
      decoration: ShapeDecoration(
        color: bg,
        shape: StadiumBorder(
          side: BorderSide(
            color: Color.lerp(c.fieldBorder, c.strong, glow)!,
            width: 1 + glow,
          ),
        ),
      ),
      child: Text(
        formatCents(cents),
        maxLines: 1,
        style: _small(context, bold: true, color: fg, size: 8.5),
      ),
    ),
  );
}

/// Uma linha de lista: nome, valor e a bolinha (de pago ou de marcar).
Widget _row(
  BuildContext context,
  double x,
  double y,
  String name,
  int? cents, {
  double width = 164,
  double check = -1,
  double highlight = 0,
  double dim = 0,
  String? detail,
}) {
  final c = SpendleColors.of(context);
  final fg = c.onField;
  return _at(
    x,
    y,
    width: width,
    height: 22,
    Opacity(
      opacity: (1 - dim * 0.55).clamp(0.0, 1.0),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7),
        decoration: BoxDecoration(
          color: Color.lerp(
            c.fieldFill,
            Color.alphaBlend(c.strong.withValues(alpha: 0.3), c.fieldFill),
            highlight.clamp(0.0, 1.0),
          ),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: c.fieldBorder),
        ),
        child: Row(
          children: [
            if (check >= 0) ...[
              _check(context, check),
              const SizedBox(width: 5),
            ],
            Expanded(
              flex: 3,
              child: Text(
                tr(name),
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.clip,
                style: _small(context, color: fg),
              ),
            ),
            if (detail != null) ...[
              Text(detail, style: _small(context, color: fg, size: 7)),
              const SizedBox(width: 4),
            ],
            if (cents != null)
              Flexible(
                flex: 2,
                child: Text(
                  formatCents(cents),
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.clip,
                  style: _small(context, bold: true, color: fg),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

/// Bolinha de marcar.
Widget _check(BuildContext context, double on) {
  final c = SpendleColors.of(context);
  return Container(
    width: 11,
    height: 11,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: c.strong.withValues(alpha: on.clamp(0.0, 1.0)),
      border: Border.all(color: c.strong, width: 1.2),
    ),
    child: on > 0.5
        ? SpendleIcon(SpendleIcons.check, color: Colors.white, size: 6.5)
        : null,
  );
}

/// Botão redondo (o +, a engrenagem, o código de barras).
Widget _circleButton(
  BuildContext context,
  Offset center,
  SpendleIcons icon, {
  double pressed = 0,
  double size = 22,
}) {
  final c = SpendleColors.of(context);
  return Positioned(
    left: center.dx - size / 2,
    top: center.dy - size / 2,
    child: Transform.scale(
      scale: 1 - 0.15 * pressed,
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: c.mainButtons,
          border: c.edgeBorder(c.mainButtons),
        ),
        child: SpendleIcon(icon, color: c.icons1, size: size * 0.45),
      ),
    ),
  );
}

/// Botão de texto em pílula (Salvar, Guardar, Lançar).
Widget _button(
  BuildContext context,
  double x,
  double y,
  double w,
  String label, {
  double pressed = 0,
  bool primary = true,
}) {
  final c = SpendleColors.of(context);
  return _at(
    x,
    y,
    width: w,
    height: 20,
    Transform.scale(
      scale: 1 - 0.08 * pressed,
      child: Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: primary ? c.mainButtons : c.fieldFill,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: primary ? c.mainButtons : c.fieldBorder),
        ),
        child: Text(
          tr(label),
          maxLines: 1,
          style: _small(
            context,
            bold: true,
            color: primary ? c.icons1 : c.onField,
          ),
        ),
      ),
    ),
  );
}

/// Campo de texto com o rótulo em cima; [typing] mostra o cursor.
Widget _field(
  BuildContext context,
  double x,
  double y,
  double w,
  String label,
  String value, {
  bool typing = false,
}) {
  final c = SpendleColors.of(context);
  return _at(
    x,
    y,
    width: w,
    height: 32,
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          tr(label),
          maxLines: 1,
          style: _small(context, size: 7, color: c.text.withValues(alpha: 0.7)),
        ),
        const SizedBox(height: 2),
        Container(
          height: 20,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          alignment: Alignment.centerLeft,
          decoration: BoxDecoration(
            color: c.fieldFill,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: typing ? c.strong : c.fieldBorder,
              width: typing ? 1.4 : 1,
            ),
          ),
          child: Text(
            typing ? '$value|' : value,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.clip,
            style: _small(context, color: c.onField),
          ),
        ),
      ],
    ),
  );
}

/// Painel que sobe de baixo, como os do app. As peças dele são desenhadas a
/// partir do canto de cima do painel.
Widget _sheet(
  BuildContext context,
  double rise,
  double height,
  List<Widget> children,
) {
  final c = SpendleColors.of(context);
  if (rise <= 0) return const SizedBox.shrink();
  return Positioned.fill(
    child: Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: ColoredBox(color: Colors.black.withValues(alpha: 0.28 * rise)),
        ),
        Positioned(
          left: 0,
          right: 0,
          top: _stage.height - height * rise,
          height: height,
          child: Container(
            decoration: BoxDecoration(
              color: Color.alphaBlend(
                c.fieldFill.withValues(alpha: 0.5),
                c.window,
              ),
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(18),
              ),
            ),
            child: Stack(clipBehavior: Clip.none, children: children),
          ),
        ),
      ],
    ),
  );
}

/// Janela no meio da tela (a conta do (i), um valor para digitar). As peças
/// dela são desenhadas a partir do canto de cima da janela, que tem 164 de
/// largura e começa em x = 18.
Widget _dialog(
  BuildContext context,
  double open,
  double height,
  List<Widget> children,
) {
  final c = SpendleColors.of(context);
  if (open <= 0) return const SizedBox.shrink();
  return Positioned.fill(
    child: Opacity(
      opacity: open.clamp(0.0, 1.0),
      child: Stack(
        children: [
          Positioned.fill(
            child: ColoredBox(color: Colors.black.withValues(alpha: 0.3)),
          ),
          Positioned(
            left: 18,
            right: 18,
            top: 180 - height / 2,
            height: height,
            child: Transform.scale(
              scale: 0.9 + 0.1 * open,
              child: Container(
                decoration: BoxDecoration(
                  color: Color.alphaBlend(
                    c.fieldFill.withValues(alpha: 0.5),
                    c.window,
                  ),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Stack(clipBehavior: Clip.none, children: children),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// O dedo: [press] de 0 a 1 é o toque (o círculo cresce e some); [hold] de
/// 0 a 1 enche o anel de quem segura.
Widget _finger(
  BuildContext context,
  Offset at, {
  double opacity = 1,
  double press = 0,
  double hold = 0,
}) {
  final c = SpendleColors.of(context);
  if (opacity <= 0) return const SizedBox.shrink();
  final down = press > 0 && press < 1 ? math.sin(press * math.pi) : 0.0;
  return Positioned(
    left: at.dx - 18,
    top: at.dy - 18,
    child: Opacity(
      opacity: opacity.clamp(0.0, 1.0),
      child: SizedBox(
        width: 36,
        height: 36,
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (press > 0 && press < 1)
              Container(
                width: 14 + 22 * press,
                height: 14 + 22 * press,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: c.strong.withValues(alpha: 1 - press),
                    width: 2,
                  ),
                ),
              ),
            if (hold > 0)
              SizedBox.square(
                dimension: 30,
                child: CustomPaint(
                  painter: _RingPainter(value: hold, color: c.strong),
                ),
              ),
            Transform.scale(
              scale: 1 - 0.2 * down - (hold > 0 ? 0.1 : 0),
              child: Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.black.withValues(alpha: 0.32),
                  border: Border.all(color: Colors.white, width: 2),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.3),
                      blurRadius: 5,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _RingPainter extends CustomPainter {
  const _RingPainter({required this.value, required this.color});

  final double value;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawArc(
      (Offset.zero & size).deflate(1.5),
      -math.pi / 2,
      2 * math.pi * value,
      false,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.value != value || old.color != color;
}

/// Barra de baixo do celular, com a aba [selected] marcada.
Widget _navBar(BuildContext context, String selected) {
  final c = SpendleColors.of(context);
  const tabs = [
    (SpendleIcons.house, 'Início'),
    (SpendleIcons.shopcart, 'Compras'),
    (SpendleIcons.card, 'Vales'),
    (SpendleIcons.gear, 'Ajustes'),
  ];
  return _at(
    _bezel,
    322,
    width: _stage.width - 2 * _bezel,
    height: 32,
    Container(
      color: c.fieldFill,
      child: Row(
        children: [
          for (final (icon, label) in tabs)
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: label == selected ? 30 : 22,
                    height: 14,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: label == selected ? c.mainButtons : null,
                      borderRadius: BorderRadius.circular(7),
                    ),
                    child: SpendleIcon(
                      icon,
                      color: label == selected
                          ? c.icons1
                          : c.text.withValues(alpha: 0.7),
                      size: 8,
                    ),
                  ),
                  Text(
                    tr(label),
                    maxLines: 1,
                    style: _small(context, size: 6, bold: label == selected),
                  ),
                ],
              ),
            ),
        ],
      ),
    ),
  );
}

/// Título de uma tela, com a seta de voltar.
Widget _titleBar(BuildContext context, String title) => _layer([
  _at(
    14,
    13,
    SpendleIcon(
      SpendleIcons.leftArrow,
      color: SpendleColors.of(context).text,
      size: 10,
    ),
  ),
  _label(context, 30, 12, tr(title), width: 130, bold: true, size: 10),
]);

/// Lista de lugares, como a de Ajustes: ícone, nome e a seta.
Widget _placeRow(
  BuildContext context,
  double y,
  SpendleIcons icon,
  String label, {
  double glow = 0,
  double pressed = 0,
}) {
  final c = SpendleColors.of(context);
  return _at(
    12,
    y,
    width: 176,
    height: 24,
    Transform.scale(
      scale: 1 - 0.04 * pressed,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: Color.lerp(
            c.fieldFill,
            Color.alphaBlend(c.strong.withValues(alpha: 0.3), c.fieldFill),
            glow.clamp(0.0, 1.0),
          ),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: c.fieldBorder),
        ),
        child: Row(
          children: [
            SpendleIcon(icon, color: c.strong, size: 9),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                tr(label),
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.clip,
                style: _small(context, color: c.onField),
              ),
            ),
            SpendleIcon(
              SpendleIcons.rightArrow,
              color: c.onField.withValues(alpha: 0.5),
              size: 6,
            ),
          ],
        ),
      ),
    ),
  );
}

// --- Início ------------------------------------------------------------------

const _plus = Offset(100, 304);
const _listX = 18.0;
const _listTop = 166.0;
const _salary = 400000;
const _reserve = 60000;
const _monthly = [('Aluguel', 150000), ('Internet', 11000)];
const _oneOffs = [('Lanche', 10200), ('Farmácia', 4800)];
const _monthlyTotal = 161000;
const _oneOffTotal = 15000;

double _rowY(int i) => _listTop + 4 + i * 26.0;

/// A tela inicial: topo, cartão, abas, lista e rodapé. [tab] vai de 0
/// (Mensais) a 1 (Avulsos); [month] desliza o mês para o lado.
Widget _home(
  BuildContext context, {
  required bool touch,
  double tab = 0,
  int fatura = -1,
  double month = 0,
  List<Widget> list = const [],
  Widget? footer,
  double footerGlow = 0,
  double infoPressed = 0,
}) {
  final c = SpendleColors.of(context);
  final now = YearMonth.now();
  final oneOff = c.oneOffColors;
  final bill = fatura < 0 ? _monthlyTotal : fatura;
  final saldo = _salary - bill - _oneOffTotal;
  Widget monthLabel(YearMonth m, double dx) => _label(
    context,
    55 + dx,
    16,
    m.shortLabel(),
    width: 90,
    align: TextAlign.center,
    bold: true,
    size: 8.5,
  );
  const tabW = 70.0;
  const tabLeft = 100 - tabW - 4;
  return _layer([
    // Topo: perfil, mês e receita extra.
    _at(
      12,
      12,
      Container(
        width: 16,
        height: 16,
        alignment: Alignment.center,
        decoration: BoxDecoration(shape: BoxShape.circle, color: c.mainButtons),
        child: SpendleIcon(SpendleIcons.user, color: c.icons1, size: 8),
      ),
    ),
    _label(context, 46, 14, '‹', size: 10, bold: true),
    _label(context, 148, 14, '›', size: 10, bold: true),
    _at(
      50,
      12,
      width: 100,
      height: 16,
      ClipRect(
        child: _Canvas(
          offset: const Offset(50, 12),
          child: _layer([
            monthLabel(now, -110 * month),
            if (month > 0) monthLabel(now.addMonths(1), 110 * (1 - month)),
          ]),
        ),
      ),
    ),
    _circleButton(
      context,
      const Offset(178, 20),
      SpendleIcons.addMoney,
      size: 16,
    ),
    // Salário e Livre para gastar.
    _label(context, 14, 37, tr('Salário'), size: 7),
    _label(
      context,
      100,
      37,
      tr('Livre para gastar'),
      width: 86,
      align: TextAlign.right,
      size: 7,
    ),
    _valuePill(context, 14, 47, 78, _salary),
    _valuePill(context, 108, 47, 78, _reserve - _oneOffTotal, kind: 'field'),
    // O cartão do carrossel.
    _at(
      52,
      74,
      width: 96,
      height: 56,
      Container(
        padding: const EdgeInsets.all(7),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(9),
          gradient: const LinearGradient(
            colors: [Color(0xFF8A05BE), Color(0xFF5B0F8F)],
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.2),
              blurRadius: 4,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 12,
              height: 9,
              decoration: BoxDecoration(
                color: const Color(0xFFE8C66A),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const Spacer(),
            Text(
              tr('Todos'),
              style: _small(context, bold: true, color: Colors.white, size: 7),
            ),
          ],
        ),
      ),
    ),
    // Abas: o fundo da aba escolhida desliza.
    _at(
      tabLeft + tab * (tabW + 8),
      140,
      width: tabW,
      height: 18,
      Container(
        decoration: BoxDecoration(
          color: c.mainButtons,
          borderRadius: BorderRadius.circular(9),
        ),
      ),
    ),
    _label(
      context,
      tabLeft,
      144,
      tr('Mensais'),
      width: tabW,
      align: TextAlign.center,
      bold: tab < 0.5,
      size: 7.5,
      color: tab < 0.5 ? c.icons1 : null,
    ),
    _label(
      context,
      tabLeft + tabW + 8,
      144,
      tr('Avulsos'),
      width: tabW,
      align: TextAlign.center,
      bold: tab >= 0.5,
      size: 7.5,
      color: tab >= 0.5 ? c.icons1 : null,
    ),
    // A lista: área clara em Mensais e escura em Avulsos.
    _at(
      12,
      _listTop,
      width: 176,
      height: 118,
      ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: ColoredBox(
          color: Color.lerp(c.area, oneOff.area, tab)!,
          child: _Canvas(
            offset: const Offset(12, _listTop),
            child: _layer(list),
          ),
        ),
      ),
    ),
    // Rodapé: Fatura, + e Saldo.
    if (footer != null)
      footer
    else ...[
      _label(context, 14, 289, tr('Fatura'), size: 7),
      _label(context, 132, 289, tr('Saldo'), size: 7),
      _at(
        154,
        289,
        Transform.scale(
          scale: 1 - 0.2 * infoPressed,
          child: Container(
            width: 9,
            height: 9,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: c.text, width: 0.9),
            ),
            child: Text('i', style: _small(context, size: 6, bold: true)),
          ),
        ),
      ),
      _valuePill(context, 14, 299, 64, bill, glow: footerGlow),
      _valuePill(
        context,
        122,
        299,
        64,
        saldo,
        kind: 'accent',
        glow: footerGlow,
      ),
    ],
    if (touch) _navBar(context, 'Início'),
  ]);
}

List<Widget> _homeRows(
  BuildContext context,
  List<(String, int)> rows, {
  double dx = 0,
}) {
  return [
    for (final (i, (name, cents)) in rows.indexed)
      _row(context, _listX + dx, _rowY(i), name, cents),
  ];
}

Widget _homeAdd(BuildContext context, double t, {required bool touch}) {
  final sheet = _showing(t, 0.13, 0.22, 0.72, 0.8);
  final name = _seg(t, 0.26, 0.38, Curves.linear);
  final value = _seg(t, 0.42, 0.56, Curves.linear);
  final added = _seg(t, 0.78, 0.88, Curves.easeOutBack);
  const cents = 18000;
  const save = Offset(100, 332);
  return Stack(
    children: [
      _home(
        context,
        touch: touch,
        fatura: _lerpCents(
          _monthlyTotal,
          _monthlyTotal + cents,
          _seg(t, 0.82, 0.95),
        ),
        footerGlow: _showing(t, 0.82, 0.88, 0.92, 1),
        list: [
          ..._homeRows(context, _monthly),
          if (added > 0)
            _fade(added, [
              _row(
                context,
                _listX,
                _rowY(2),
                'Luz',
                cents,
                highlight: _showing(t, 0.8, 0.86, 0.92, 1),
              ),
            ], dy: 10 * (1 - added)),
        ],
      ),
      _circleButton(context, _plus, SpendleIcons.plus, pressed: _tap(t, 0.12)),
      _sheet(context, sheet, 150, [
        _label(context, 14, 12, tr('Nova despesa'), bold: true, size: 9),
        _field(
          context,
          14,
          32,
          160,
          'Nome',
          _typed(tr('Luz'), name),
          typing: t > 0.24 && t < 0.4,
        ),
        _field(
          context,
          14,
          70,
          160,
          'Valor',
          _typedCents(cents, value),
          typing: t >= 0.4 && t < 0.6,
        ),
        _button(context, 50, 112, 100, 'Salvar', pressed: _tap(t, 0.7)),
      ]),
      _finger(
        context,
        t < 0.5
            ? _path(t, const Offset(170, 380), _plus, 0.02, 0.11)
            : _path(t, _plus + const Offset(40, 0), save, 0.58, 0.68),
        opacity:
            _showing(t, 0.02, 0.06, 0.14, 0.2) +
            _showing(t, 0.58, 0.62, 0.74, 0.8),
        press: t < 0.5
            ? _seg(t, 0.11, 0.2, Curves.linear)
            : _seg(t, 0.69, 0.78, Curves.linear),
      ),
    ],
  );
}

Widget _homeSwitch(BuildContext context, double t, {required bool touch}) {
  final k = touch ? _seg(t, 0.28, 0.6) : _seg(t, 0.4, 0.58);
  return Stack(
    children: [
      _home(
        context,
        touch: touch,
        tab: k,
        list: [
          ..._homeRows(context, _monthly, dx: -190 * k),
          ..._homeRows(context, _oneOffs, dx: 190 * (1 - k)),
        ],
      ),
      _circleButton(context, _plus, SpendleIcons.plus),
      _finger(
        context,
        touch
            ? _path(t, const Offset(160, 220), const Offset(40, 220), 0.28, 0.6)
            : _path(
                t,
                const Offset(170, 260),
                const Offset(139, 149),
                0.06,
                0.32,
              ),
        opacity: _showing(t, 0.08, 0.18, 0.7, 0.84),
        press: touch ? 0 : _seg(t, 0.34, 0.54, Curves.linear),
      ),
    ],
  );
}

Widget _homeMonth(BuildContext context, double t, {required bool touch}) {
  final k = touch ? _seg(t, 0.3, 0.6) : _seg(t, 0.38, 0.58);
  // As despesas mensais se repetem: o mês seguinte já vem com elas.
  return Stack(
    children: [
      _home(
        context,
        touch: touch,
        month: k,
        list: [
          ..._homeRows(context, _monthly, dx: -190 * k),
          ..._homeRows(context, _monthly, dx: 190 * (1 - k)),
        ],
      ),
      _circleButton(context, _plus, SpendleIcons.plus),
      _finger(
        context,
        touch
            ? _path(t, const Offset(130, 22), const Offset(70, 22), 0.3, 0.6)
            : _path(
                t,
                const Offset(170, 120),
                const Offset(151, 21),
                0.06,
                0.32,
              ),
        opacity: _showing(t, 0.08, 0.18, 0.7, 0.84),
        press: touch ? 0 : _seg(t, 0.34, 0.54, Curves.linear),
      ),
    ],
  );
}

Widget _homeHold(BuildContext context, double t) {
  final c = SpendleColors.of(context);
  final hold = _seg(t, 0.3, 0.58, Curves.linear);
  final selecting = _seg(t, 0.58, 0.7);
  final second = _seg(t, 0.78, 0.82);
  final first = Offset(90, _rowY(0) + 11);
  final next = Offset(90, _rowY(1) + 11);
  return Stack(
    children: [
      _home(
        context,
        touch: true,
        list: [
          for (final (i, (name, cents)) in _monthly.indexed)
            _row(
              context,
              _listX,
              _rowY(i),
              name,
              cents,
              check: selecting > 0 ? (i == 0 ? 1 : second) : -1,
              highlight: (i == 0 ? selecting : second) * 0.6,
            ),
        ],
        // Marcando: a barra de editar várias no lugar do rodapé.
        footer: selecting > 0
            ? _fade(selecting, [
                _at(
                  30,
                  296,
                  width: 140,
                  height: 22,
                  Container(
                    decoration: BoxDecoration(
                      color: c.mainButtons,
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        Text(
                          second > 0.5 ? '2' : '1',
                          style: _small(context, bold: true, color: c.icons1),
                        ),
                        for (final icon in const [
                          SpendleIcons.pencil,
                          SpendleIcons.check,
                          SpendleIcons.trash,
                        ])
                          SpendleIcon(icon, color: c.icons1, size: 9),
                      ],
                    ),
                  ),
                ),
              ], dy: 10 * (1 - selecting))
            : null,
      ),
      if (selecting < 1)
        _fade(1 - selecting, [
          _circleButton(context, _plus, SpendleIcons.plus),
        ]),
      _finger(
        context,
        t < 0.72
            ? _path(t, const Offset(170, 380), first, 0.04, 0.28)
            : _path(t, first, next, 0.72, 0.78),
        opacity: _showing(t, 0.04, 0.12, 0.88, 0.96),
        hold: t < 0.62 ? hold : 0,
        press: _seg(t, 0.78, 0.9, Curves.linear),
      ),
    ],
  );
}

Widget _homeInfo(BuildContext context, double t, {required bool touch}) {
  final c = SpendleColors.of(context);
  final open = _showing(t, 0.3, 0.38, 0.88, 0.96);
  const info = Offset(158, 293);
  const ok = Offset(100, 232);
  final lines = [
    ('', 'Renda do mês', _salary),
    ('−', 'Despesas mensais', _monthlyTotal),
    ('−', 'Gastos avulsos', _oneOffTotal),
  ];
  List<Widget> line(
    int i,
    String sign,
    String label,
    int cents, {
    bool bold = false,
  }) {
    final y = 32 + i * 16.0;
    return [
      _label(context, 14, y, sign, size: 8, bold: bold),
      _label(context, 24, y, tr(label), width: 80, size: 8, bold: bold),
      _label(
        context,
        96,
        y,
        formatCents(cents),
        width: 56,
        align: TextAlign.right,
        size: 8,
        bold: bold,
      ),
    ];
  }

  return Stack(
    children: [
      _home(
        context,
        touch: touch,
        infoPressed: _tap(t, 0.28),
        list: _homeRows(context, _monthly),
      ),
      _circleButton(context, _plus, SpendleIcons.plus),
      _dialog(context, open, 140, [
        _label(
          context,
          0,
          11,
          tr('Saldo'),
          width: 164,
          align: TextAlign.center,
          bold: true,
          size: 10,
        ),
        for (final (i, (sign, label, cents)) in lines.indexed)
          _fade(
            _seg(t, 0.4 + i * 0.07, 0.46 + i * 0.07),
            line(i, sign, label, cents),
          ),
        _at(14, 82, width: 136, height: 1, ColoredBox(color: c.fieldBorder)),
        _fade(
          _seg(t, 0.62, 0.68),
          line(
            3,
            '=',
            'Saldo',
            _salary - _monthlyTotal - _oneOffTotal,
            bold: true,
          ),
        ),
        _button(context, 40, 112, 84, 'Entendi', pressed: _tap(t, 0.86)),
      ]),
      _finger(
        context,
        t < 0.6
            ? _path(t, const Offset(170, 380), info, 0.04, 0.24)
            : _path(t, info, ok, 0.7, 0.82),
        opacity:
            _showing(t, 0.04, 0.12, 0.36, 0.42) +
            _showing(t, 0.7, 0.76, 0.9, 0.96),
        press: t < 0.6
            ? _seg(t, 0.26, 0.36, Curves.linear)
            : _seg(t, 0.84, 0.94, Curves.linear),
      ),
    ],
  );
}

// --- Compras -----------------------------------------------------------------

const _scanButton = Offset(152, 20);
const _groceries = [('Leite', 590), ('Café', 1890)];

double _shopRowY(int i) => 70 + i * 26.0;

int _sum(List<(String, int)> l) => l.fold(0, (s, e) => s + e.$2);

Widget _shopping(
  BuildContext context, {
  List<Widget> list = const [],
  int cart = 0,
  int total = 0,
  double market = 0,
  double scanPressed = 0,
  double marketPressed = 0,
  double glow = 0,
}) {
  final c = SpendleColors.of(context);
  Widget chip(double x, String name, bool on, {double pressed = 0}) => _at(
    x,
    38,
    width: 58,
    height: 18,
    Transform.scale(
      scale: 1 - 0.1 * pressed,
      child: Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: on ? c.mainButtons : c.fieldFill,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: on ? c.mainButtons : c.fieldBorder),
        ),
        child: Text(
          name,
          maxLines: 1,
          style: _small(context, bold: on, color: on ? c.icons1 : c.onField),
        ),
      ),
    ),
  );
  return _layer([
    _label(context, 14, 13, tr('Lista de compras'), bold: true, size: 10),
    _circleButton(
      context,
      _scanButton,
      SpendleIcons.barcode,
      pressed: scanPressed,
      size: 18,
    ),
    _circleButton(
      context,
      const Offset(176, 20),
      SpendleIcons.receipt,
      size: 18,
    ),
    chip(14, tr('Mercado {0}', ['1']), market < 0.5),
    chip(76, tr('Mercado {0}', ['2']), market >= 0.5, pressed: marketPressed),
    _at(
      12,
      64,
      width: 176,
      height: 220,
      Container(
        decoration: BoxDecoration(
          color: c.area,
          borderRadius: BorderRadius.circular(14),
        ),
      ),
    ),
    ...list,
    _label(context, 14, 288, tr('No carrinho'), size: 7),
    _label(context, 132, 288, tr('Total'), size: 7),
    _valuePill(context, 14, 298, 64, cart, kind: 'field', glow: glow),
    _valuePill(context, 122, 298, 64, total, kind: 'accent'),
    _navBar(context, 'Compras'),
  ]);
}

Widget _shoppingScan(BuildContext context, double t) {
  final camera = _showing(t, 0.2, 0.28, 0.58, 0.64);
  final line = _seg(t, 0.28, 0.52, Curves.linear);
  final flash = _showing(t, 0.52, 0.54, 0.56, 0.6);
  final added = _seg(t, 0.64, 0.76, Curves.easeOutBack);
  final before = _sum(_groceries);
  return Stack(
    children: [
      _shopping(
        context,
        scanPressed: _tap(t, 0.16),
        total: _lerpCents(before, before + 2590, _seg(t, 0.7, 0.82)),
        list: [
          for (final (i, (name, cents)) in _groceries.indexed)
            _row(
              context,
              _listX,
              _shopRowY(i) + 26 * added.clamp(0.0, 1.0),
              name,
              cents,
              check: 0,
            ),
          if (added > 0)
            _fade(added, [
              _row(
                context,
                _listX,
                _shopRowY(0),
                'Arroz',
                2590,
                check: 0,
                highlight: _showing(t, 0.66, 0.72, 0.85, 1),
              ),
            ], dy: -8 * (1 - added)),
        ],
      ),
      // A câmera lendo o código de barras.
      if (camera > 0)
        Positioned.fill(
          child: Opacity(
            opacity: camera,
            child: ColoredBox(
              color: const Color(0xFF111111),
              child: Center(
                child: Container(
                  width: 130,
                  height: 80,
                  color: Color.lerp(Colors.white, SpendleColors.ok, flash),
                  padding: const EdgeInsets.fromLTRB(10, 10, 10, 18),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          for (var i = 0; i < 24; i++)
                            Container(
                              width: const [1.0, 2.5, 1.0, 3.5, 1.5][i % 5],
                              color: Colors.black87,
                            ),
                        ],
                      ),
                      Positioned(
                        left: -6,
                        right: -6,
                        top: 52 * line,
                        child: Container(
                          height: 2,
                          color: SpendleColors.danger,
                        ),
                      ),
                      const Positioned(
                        left: 0,
                        right: 0,
                        bottom: -14,
                        child: Text(
                          '7 891234 567890',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 7, color: Colors.black87),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      _finger(
        context,
        _path(t, const Offset(120, 380), _scanButton, 0.02, 0.14),
        opacity: _showing(t, 0.02, 0.08, 0.18, 0.22),
        press: _seg(t, 0.14, 0.24, Curves.linear),
      ),
    ],
  );
}

Widget _shoppingCheck(BuildContext context, double t) {
  final checked = _seg(t, 0.34, 0.4, Curves.linear);
  final move = _seg(t, 0.46, 0.7);
  final total = 2590 + _sum(_groceries);
  final circle = Offset(_listX + 12, _shopRowY(0) + 11);
  return Stack(
    children: [
      _shopping(
        context,
        total: total,
        cart: _lerpCents(0, 2590, _seg(t, 0.46, 0.7, Curves.easeOut)),
        glow: _showing(t, 0.5, 0.6, 0.72, 0.85),
        list: [
          for (final (i, (name, cents)) in _groceries.indexed)
            _row(
              context,
              _listX,
              _shopRowY(i + 1) - 26 * move,
              name,
              cents,
              check: 0,
            ),
          // O que já está no carrinho desce para o fim da lista.
          _row(
            context,
            _listX,
            _shopRowY(0) + 52 * move,
            'Arroz',
            2590,
            check: checked,
            dim: move,
          ),
        ],
      ),
      _finger(
        context,
        _path(t, const Offset(120, 380), circle, 0.05, 0.3),
        opacity: _showing(t, 0.05, 0.12, 0.5, 0.6),
        press: _seg(t, 0.32, 0.5, Curves.linear),
      ),
    ],
  );
}

Widget _shoppingMarkets(BuildContext context, double t) {
  final k = _seg(t, 0.36, 0.56);
  const a = [('Arroz', 2590), ('Café', 1890), ('Leite', 590)];
  const b = [('Arroz', 2350), ('Café', 2090)];
  return Stack(
    children: [
      _shopping(
        context,
        market: k,
        marketPressed: _tap(t, 0.32),
        total: _lerpCents(_sum(a), _sum(b), k),
        list: [
          for (final (i, (name, cents)) in a.indexed)
            _row(
              context,
              _listX - 190 * k,
              _shopRowY(i),
              name,
              cents,
              check: 0,
            ),
          for (final (i, (name, cents)) in b.indexed)
            _row(
              context,
              _listX + 190 * (1 - k),
              _shopRowY(i),
              name,
              cents,
              check: 0,
              highlight: i == 0 ? _showing(t, 0.6, 0.66, 0.85, 1) : 0,
            ),
        ],
      ),
      _finger(
        context,
        _path(t, const Offset(150, 380), const Offset(105, 47), 0.06, 0.3),
        opacity: _showing(t, 0.06, 0.14, 0.6, 0.72),
        press: _seg(t, 0.3, 0.5, Curves.linear),
      ),
    ],
  );
}

// --- Vales -------------------------------------------------------------------

const _gear = Offset(176, 20);
const _voucherStart = 80000;

/// O vale, com o saldo e a barra do que sobra.
Widget _voucherCard(
  BuildContext context,
  double x,
  double y,
  int cents, {
  double glow = 0,
}) {
  final c = SpendleColors.of(context);
  return _at(
    x,
    y,
    width: 120,
    height: 58,
    Container(
      padding: const EdgeInsets.fromLTRB(9, 6, 9, 7),
      decoration: BoxDecoration(
        color: c.mainButtons,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(
          color: Color.lerp(c.mainButtons, c.strong, glow)!,
          width: 1 + glow,
        ),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 100,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  SpendleIcon(
                    SpendleIcons.shoppingBasket,
                    color: c.icons1,
                    size: 9,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    tr('Vale'),
                    style: _small(context, bold: true, color: c.icons1),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                formatCents(cents),
                style: TextStyle(
                  color: c.icons1,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 3),
              Container(
                height: 4,
                alignment: Alignment.centerLeft,
                decoration: BoxDecoration(
                  color: c.icons1.withValues(alpha: 0.25),
                  borderRadius: BorderRadius.circular(2),
                ),
                child: FractionallySizedBox(
                  widthFactor: (cents / _voucherStart).clamp(0.0, 1.0),
                  heightFactor: 1,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: c.icons1,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

Widget _vouchers(
  BuildContext context, {
  double gearPressed = 0,
  List<Widget> children = const [],
}) => _layer([
  _label(context, 14, 13, tr('Vales'), bold: true, size: 10),
  _circleButton(
    context,
    _gear,
    SpendleIcons.gear,
    pressed: gearPressed,
    size: 18,
  ),
  ...children,
  _navBar(context, 'Vales'),
]);

Widget _voucherAdd(BuildContext context, double t) {
  final c = SpendleColors.of(context);
  // O botão Novo vale abre o formulário, que entra pela direita e sai.
  final manage = _showing(t, 0.16, 0.26, 0.84, 0.92);
  final name = _seg(t, 0.36, 0.46, Curves.linear);
  final value = _seg(t, 0.5, 0.64, Curves.linear);
  final created = _seg(t, 0.72, 0.8, Curves.easeOutBack);
  const save = Offset(100, 186);
  const newVoucher = Offset(100, 100);
  return Stack(
    children: [
      _vouchers(
        context,
        children: [
          if (t <= 0.86)
            _button(
              context,
              50,
              90,
              100,
              '+ Novo vale',
              primary: false,
              pressed: _tap(t, 0.13),
            ),
          if (t > 0.86)
            _voucherCard(
              context,
              40,
              44,
              _voucherStart,
              glow: _showing(t, 0.88, 0.92, 0.96, 1),
            )
          else
            _label(
              context,
              14,
              60,
              tr('Nenhum vale ainda'),
              width: 172,
              align: TextAlign.center,
              size: 8,
              color: c.text.withValues(alpha: 0.6),
            ),
        ],
      ),
      if (manage > 0)
        Positioned(
          left: _stage.width * (1 - manage),
          top: 0,
          width: _stage.width,
          height: _stage.height,
          child: ColoredBox(
            color: c.window,
            child: Stack(
              children: [
                _titleBar(context, 'Novo vale'),
                _field(
                  context,
                  14,
                  40,
                  172,
                  'Nome',
                  _typed(tr('Vale'), name),
                  typing: t > 0.34 && t < 0.48,
                ),
                _field(
                  context,
                  14,
                  80,
                  172,
                  'Valor por mês',
                  _typedCents(_voucherStart, value, step: 1000),
                  typing: t >= 0.48 && t < 0.66,
                ),
                _button(
                  context,
                  50,
                  176,
                  100,
                  'Criar vale',
                  pressed: _tap(t, 0.7),
                ),
                if (created > 0)
                  _fade(created, [
                    _voucherCard(context, 40, 220, _voucherStart),
                  ]),
              ],
            ),
          ),
        ),
      _finger(
        context,
        t < 0.5
            ? _path(t, const Offset(120, 380), newVoucher, 0.02, 0.12)
            : _path(t, const Offset(150, 260), save, 0.6, 0.68),
        opacity:
            _showing(t, 0.02, 0.06, 0.14, 0.18) +
            _showing(t, 0.58, 0.62, 0.74, 0.8),
        press: t < 0.5
            ? _seg(t, 0.12, 0.22, Curves.linear)
            : _seg(t, 0.69, 0.79, Curves.linear),
      ),
    ],
  );
}

Widget _voucherSpend(BuildContext context, double t) {
  final c = SpendleColors.of(context);
  final name = _seg(t, 0.1, 0.22, Curves.linear);
  final value = _seg(t, 0.26, 0.38, Curves.linear);
  final pick = _seg(t, 0.44, 0.5);
  final added = _seg(t, 0.62, 0.72, Curves.easeOutBack);
  final spent = _seg(t, 0.7, 0.86, Curves.easeOut);
  const cents = 12000;
  const plus = Offset(176, 140);
  const dropdown = Offset(70, 140);
  return Stack(
    children: [
      _vouchers(
        context,
        children: [
          _voucherCard(
            context,
            40,
            36,
            _lerpCents(_voucherStart, _voucherStart - cents, spent),
            glow: _showing(t, 0.7, 0.76, 0.86, 0.94),
          ),
          // O gasto: nome, valor e qual vale pagou.
          _field(
            context,
            14,
            92,
            100,
            'Nome',
            _typed(tr('Mercado'), name),
            typing: t > 0.08 && t < 0.24,
          ),
          _field(
            context,
            120,
            92,
            66,
            'Valor',
            _typedCents(cents, value),
            typing: t >= 0.24 && t < 0.4,
          ),
          _at(
            14,
            130,
            width: 140,
            height: 20,
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              decoration: BoxDecoration(
                color: c.fieldFill,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: pick > 0 && pick < 1 ? c.strong : c.fieldBorder,
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      pick > 0.5 ? tr('Vale') : tr('Sem vale'),
                      maxLines: 1,
                      style: _small(
                        context,
                        bold: pick > 0.5,
                        color: c.onField,
                      ),
                    ),
                  ),
                  SpendleIcon(
                    SpendleIcons.downArrow,
                    color: c.onField,
                    size: 7,
                  ),
                ],
              ),
            ),
          ),
          _circleButton(
            context,
            plus,
            SpendleIcons.plus,
            pressed: _tap(t, 0.6),
            size: 20,
          ),
          _at(
            12,
            160,
            width: 176,
            height: 150,
            Container(
              decoration: BoxDecoration(
                color: c.area,
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
          if (added > 0)
            _fade(added, [
              _row(
                context,
                _listX,
                168,
                'Mercado',
                cents,
                detail: tr('Vale'),
                highlight: _showing(t, 0.64, 0.7, 0.88, 1),
              ),
            ], dy: 8 * (1 - added)),
        ],
      ),
      _finger(
        context,
        t < 0.52
            ? _path(t, const Offset(120, 380), dropdown, 0.3, 0.42)
            : _path(t, dropdown, plus, 0.52, 0.58),
        opacity: _showing(t, 0.3, 0.36, 0.7, 0.8),
        press: t < 0.52
            ? _seg(t, 0.42, 0.52, Curves.linear)
            : _seg(t, 0.59, 0.7, Curves.linear),
      ),
    ],
  );
}

// --- Ajustes -----------------------------------------------------------------

const _settingsGroups = [
  (
    'Preferências',
    [(SpendleIcons.brush, 'Alterar Tema'), (SpendleIcons.globe, 'Idioma')],
  ),
  (
    'Suas contas',
    [
      (SpendleIcons.people, 'Casas compartilhadas'),
      (SpendleIcons.briefcase, 'Empresas'),
    ],
  ),
  (
    'Ferramentas',
    [
      (SpendleIcons.receipt, 'Importar fatura do banco'),
      (SpendleIcons.sparkle, 'Compras pelas notificações'),
    ],
  ),
  (
    'Ajuda',
    [
      (SpendleIcons.book, 'Ver o tutorial'),
      (SpendleIcons.sparkle, 'Mostrar as dicas de novo'),
    ],
  ),
];

/// Quanto a lista de Ajustes rola até "Ver o tutorial".
const _settingsScrolled = 90.0;

/// Onde fica o centro de "Ver o tutorial" depois da rolagem.
const _tutorialRowCenter = Offset(100, 282 - _settingsScrolled);

Widget _settings(
  BuildContext context,
  double scroll, {
  double tutorialGlow = 0,
  double tutorialPressed = 0,
}) {
  final c = SpendleColors.of(context);
  final rows = <Widget>[];
  var y = 36.0 - scroll;
  for (final (title, items) in _settingsGroups) {
    rows.add(
      _label(
        context,
        16,
        y,
        tr(title),
        bold: true,
        size: 7.5,
        color: c.text.withValues(alpha: 0.7),
      ),
    );
    y += 12;
    for (final (icon, label) in items) {
      final tutorial = label == 'Ver o tutorial';
      rows.add(
        _placeRow(
          context,
          y,
          icon,
          label,
          glow: tutorial ? tutorialGlow : 0,
          pressed: tutorial ? tutorialPressed : 0,
        ),
      );
      y += 27;
    }
    y += 8;
  }
  return _layer([
    _at(
      0,
      30,
      width: _stage.width,
      height: 290,
      _Canvas(offset: const Offset(0, 30), child: _layer(rows)),
    ),
    _label(context, 14, 13, tr('Ajustes'), bold: true, size: 10),
    _navBar(context, 'Ajustes'),
  ]);
}

Widget _settingsScroll(BuildContext context, double t) => Stack(
  children: [
    _settings(context, _settingsScrolled * _seg(t, 0.3, 0.7)),
    _finger(
      context,
      _path(t, const Offset(110, 270), const Offset(110, 180), 0.3, 0.7),
      opacity: _showing(t, 0.1, 0.24, 0.76, 0.88),
    ),
  ],
);

Widget _settingsTour(BuildContext context, double t) {
  final c = SpendleColors.of(context);
  final tour = _seg(t, 0.4, 0.55);
  final page = _seg(t, 0.72, 0.84);
  Widget tourPage(double x, SpendleArt art, String title) => _at(
    x,
    70,
    width: 140,
    Column(
      children: [
        SpendleIllustration(art, height: 80),
        const SizedBox(height: 8),
        Text(
          tr(title),
          textAlign: TextAlign.center,
          style: _small(context, bold: true, size: 10),
        ),
      ],
    ),
  );
  return Stack(
    children: [
      _settings(
        context,
        _settingsScrolled,
        tutorialGlow: _showing(t, 0.3, 0.34, 0.42, 0.5),
        tutorialPressed: _tap(t, 0.32),
      ),
      if (tour > 0)
        Positioned.fill(
          child: Opacity(
            opacity: tour,
            child: ColoredBox(
              color: c.window,
              child: ClipRect(
                child: Stack(
                  children: [
                    _label(context, 160, 14, tr('Pular'), size: 8),
                    // Uma página do tour, que passa para a próxima.
                    tourPage(
                      30 - 160 * page,
                      SpendleArt.welcome,
                      'Boas-vindas ao Spendle',
                    ),
                    tourPage(
                      30 + 160 * (1 - page),
                      SpendleArt.emptyOneOffs,
                      'Mensais e avulsos',
                    ),
                    _button(
                      context,
                      40,
                      300,
                      120,
                      'Próximo',
                      pressed: _tap(t, 0.7),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      _finger(
        context,
        t < 0.5
            ? _path(t, const Offset(150, 380), _tutorialRowCenter, 0.04, 0.26)
            : _path(
                t,
                const Offset(150, 380),
                const Offset(100, 310),
                0.56,
                0.66,
              ),
        opacity:
            _showing(t, 0.04, 0.1, 0.36, 0.42) +
            _showing(t, 0.56, 0.62, 0.82, 0.9),
        press: t < 0.5
            ? _seg(t, 0.28, 0.4, Curves.linear)
            : _seg(t, 0.68, 0.8, Curves.linear),
      ),
    ],
  );
}

// --- Planejar ----------------------------------------------------------------

const _planPlaces = [
  (SpendleIcons.wishList, 'Metas'),
  (SpendleIcons.shield, 'Reserva de emergência'),
  (SpendleIcons.key, 'Financiamentos'),
  (SpendleIcons.addMoney, 'Férias e 13º'),
  (SpendleIcons.sparkle, 'Resumo do mês'),
];

Widget _planOpen(BuildContext context, double t) {
  final c = SpendleColors.of(context);
  // Os lugares aparecem um a um; depois o dedo abre as Metas.
  final goals = _seg(t, 0.66, 0.8);
  return Stack(
    children: [
      _layer([
        _label(context, 14, 13, tr('Planejar'), bold: true, size: 10),
        for (final (i, (icon, label)) in _planPlaces.indexed)
          _fade(_seg(t, 0.06 + i * 0.08, 0.16 + i * 0.08), [
            _placeRow(
              context,
              40 + i * 30.0,
              icon,
              label,
              glow: i == 0 ? _showing(t, 0.5, 0.56, 0.66, 0.72) : 0,
              pressed: i == 0 ? _tap(t, 0.58) : 0,
            ),
          ], dy: 6 * (1 - _seg(t, 0.06 + i * 0.08, 0.16 + i * 0.08))),
      ]),
      if (goals > 0)
        Positioned(
          left: _stage.width * (1 - goals),
          top: 0,
          width: _stage.width,
          height: _stage.height,
          child: ColoredBox(
            color: c.window,
            child: Stack(
              children: [
                _goals(context, [
                  _goalCard(
                    context,
                    50,
                    'Apartamento',
                    345000,
                    1380000,
                    icon: SpendleIcons.house,
                  ),
                ]),
              ],
            ),
          ),
        ),
      _finger(
        context,
        _path(t, const Offset(150, 380), const Offset(80, 52), 0.36, 0.54),
        opacity: _showing(t, 0.36, 0.44, 0.66, 0.74),
        press: _seg(t, 0.56, 0.68, Curves.linear),
      ),
    ],
  );
}

// --- Metas -------------------------------------------------------------------

/// Uma meta: nome, quanto já guardou de quanto e os botões.
Widget _goalCard(
  BuildContext context,
  double y,
  String name,
  int saved,
  int target, {
  double guardarPressed = 0,
  double glow = 0,
  SpendleIcons icon = SpendleIcons.shield,
}) {
  final c = SpendleColors.of(context);
  final pct = target == 0 ? 0.0 : (saved / target).clamp(0.0, 1.0);
  return _layer([
    _at(
      12,
      y,
      width: 176,
      height: 78,
      Container(
        decoration: BoxDecoration(
          color: c.fieldFill,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: Color.lerp(c.fieldBorder, c.strong, glow)!,
            width: 1 + glow,
          ),
        ),
      ),
    ),
    _at(20, y + 9, SpendleIcon(icon, color: c.strong, size: 10)),
    _label(context, 34, y + 9, tr(name), width: 110, bold: true, size: 8.5),
    _label(
      context,
      140,
      y + 9,
      '${(pct * 100).round()}%',
      width: 40,
      align: TextAlign.right,
      bold: true,
      size: 8.5,
    ),
    _at(
      20,
      y + 26,
      width: 160,
      height: 6,
      Container(
        alignment: Alignment.centerLeft,
        decoration: BoxDecoration(
          color: c.onField.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(3),
        ),
        child: FractionallySizedBox(
          widthFactor: math.max(pct, 0.001),
          heightFactor: 1,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: c.strong,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
        ),
      ),
    ),
    _label(
      context,
      20,
      y + 36,
      tr('{0} de {1}', [formatCents(saved), formatCents(target)]),
      width: 160,
      size: 7.5,
    ),
    _button(context, 20, y + 50, 76, 'Guardar', pressed: guardarPressed),
    _button(context, 104, y + 50, 76, 'Usar', primary: false),
  ]);
}

Widget _goals(
  BuildContext context,
  List<Widget> children, {
  double plusPressed = 0,
}) => _layer([
  _titleBar(context, 'Metas'),
  _circleButton(
    context,
    const Offset(176, 20),
    SpendleIcons.plus,
    pressed: plusPressed,
    size: 18,
  ),
  ...children,
]);

Widget _goalsSave(BuildContext context, double t) {
  final dialog = _showing(t, 0.2, 0.28, 0.6, 0.66);
  final typed = _seg(t, 0.3, 0.44, Curves.linear);
  final grow = _seg(t, 0.66, 0.86, Curves.easeOut);
  const start = 345000;
  const add = 345000;
  const target = 1380000;
  const guardar = Offset(58, 110);
  const ok = Offset(100, 211);
  return Stack(
    children: [
      _goals(context, [
        _goalCard(
          context,
          50,
          'Apartamento',
          _lerpCents(start, start + add, grow),
          target,
          icon: SpendleIcons.house,
          guardarPressed: _tap(t, 0.17),
          glow: _showing(t, 0.66, 0.72, 0.86, 0.96),
        ),
      ]),
      _dialog(context, dialog, 110, [
        _label(
          context,
          0,
          11,
          tr('Guardar'),
          width: 164,
          align: TextAlign.center,
          bold: true,
          size: 10,
        ),
        _field(
          context,
          14,
          30,
          136,
          'Valor',
          _typedCents(add, typed, step: 1000),
          typing: t > 0.28 && t < 0.48,
        ),
        _button(context, 40, 76, 84, 'OK', pressed: _tap(t, 0.56)),
      ]),
      _finger(
        context,
        t < 0.4
            ? _path(t, const Offset(150, 380), guardar, 0.03, 0.15)
            : _path(t, const Offset(150, 300), ok, 0.44, 0.54),
        opacity:
            _showing(t, 0.03, 0.08, 0.18, 0.24) +
            _showing(t, 0.44, 0.48, 0.6, 0.66),
        press: t < 0.4
            ? _seg(t, 0.15, 0.25, Curves.linear)
            : _seg(t, 0.55, 0.65, Curves.linear),
      ),
    ],
  );
}

Widget _goalsNew(BuildContext context, double t) {
  final sheet = _showing(t, 0.18, 0.26, 0.62, 0.7);
  final name = _seg(t, 0.3, 0.42, Curves.linear);
  final value = _seg(t, 0.44, 0.54, Curves.linear);
  final created = _seg(t, 0.68, 0.8, Curves.easeOutBack);
  const target = 500000;
  const plus = Offset(176, 20);
  const save = Offset(100, 332);
  return Stack(
    children: [
      _goals(context, [
        _goalCard(
          context,
          50,
          'Apartamento',
          690000,
          1380000,
          icon: SpendleIcons.house,
        ),
        if (created > 0)
          _fade(created, [
            _goalCard(
              context,
              138,
              'Viagem',
              0,
              target,
              icon: SpendleIcons.wishList,
              glow: _showing(t, 0.72, 0.78, 0.9, 1),
            ),
          ], dy: 12 * (1 - created)),
      ], plusPressed: _tap(t, 0.15)),
      _sheet(context, sheet, 150, [
        _label(context, 14, 12, tr('Nova meta'), bold: true, size: 9),
        _field(
          context,
          14,
          32,
          160,
          'Nome',
          _typed(tr('Viagem'), name),
          typing: t > 0.28 && t < 0.43,
        ),
        _field(
          context,
          14,
          70,
          160,
          'Meta',
          _typedCents(target, value, step: 10000),
          typing: t >= 0.43 && t < 0.56,
        ),
        _button(context, 50, 112, 100, 'Salvar', pressed: _tap(t, 0.6)),
      ]),
      _finger(
        context,
        t < 0.4
            ? _path(t, const Offset(120, 380), plus, 0.02, 0.13)
            : _path(t, const Offset(150, 380), save, 0.5, 0.58),
        opacity:
            _showing(t, 0.02, 0.07, 0.16, 0.22) +
            _showing(t, 0.5, 0.54, 0.64, 0.7),
        press: t < 0.4
            ? _seg(t, 0.13, 0.23, Curves.linear)
            : _seg(t, 0.59, 0.69, Curves.linear),
      ),
    ],
  );
}

// --- Casas -------------------------------------------------------------------

Widget _avatar(
  BuildContext context,
  double x,
  double y,
  String letter, {
  double scale = 1,
}) {
  final c = SpendleColors.of(context);
  return _at(
    x,
    y,
    Transform.scale(
      scale: scale,
      child: Container(
        width: 24,
        height: 24,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: c.mainButtons,
          border: Border.all(color: c.window, width: 2),
        ),
        child: Text(
          letter,
          style: _small(context, bold: true, color: c.icons1, size: 9),
        ),
      ),
    ),
  );
}

Widget _houseCard(
  BuildContext context,
  double y,
  double second, {
  double glow = 0,
}) {
  final c = SpendleColors.of(context);
  return _layer([
    _at(
      12,
      y,
      width: 176,
      height: 62,
      Container(
        decoration: BoxDecoration(
          color: c.fieldFill,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: Color.lerp(c.fieldBorder, c.strong, glow)!,
            width: 1 + glow,
          ),
        ),
      ),
    ),
    _at(20, y + 9, SpendleIcon(SpendleIcons.house, color: c.strong, size: 11)),
    _label(context, 36, y + 9, tr('Casa'), bold: true, size: 9),
    _avatar(context, 20, y + 28, tr('Você').substring(0, 1)),
    if (second > 0) _avatar(context, 38, y + 28, 'A', scale: second),
    _label(
      context,
      70,
      y + 34,
      second > 0.5 ? tr('2 pessoas') : tr('Só você'),
      size: 8,
    ),
  ]);
}

Widget _houseInvite(BuildContext context, double t) {
  final c = SpendleColors.of(context);
  final link = _showing(t, 0.28, 0.36, 0.6, 0.68);
  final fly = _seg(t, 0.36, 0.6);
  final joined = _seg(t, 0.66, 0.78, Curves.easeOutBack);
  const invite = Offset(100, 150);
  return Stack(
    children: [
      _layer([
        _titleBar(context, 'Casas compartilhadas'),
        _houseCard(
          context,
          44,
          joined,
          glow: _showing(t, 0.68, 0.74, 0.88, 0.98),
        ),
        _button(context, 40, 140, 120, 'Convidar', pressed: _tap(t, 0.24)),
        // O convite vai até a outra pessoa, e ela entra na casa.
        if (link > 0)
          _at(
            60 - 20 * fly,
            170 - 100 * fly,
            Opacity(
              opacity: link,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: c.mainButtons,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SpendleIcon(SpendleIcons.copy, color: c.icons1, size: 8),
                    const SizedBox(width: 4),
                    Text(
                      tr('Convite'),
                      style: _small(context, bold: true, color: c.icons1),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ]),
      _finger(
        context,
        _path(t, const Offset(150, 380), invite, 0.04, 0.2),
        opacity: _showing(t, 0.04, 0.1, 0.3, 0.38),
        press: _seg(t, 0.22, 0.34, Curves.linear),
      ),
    ],
  );
}

Widget _houseSplit(BuildContext context, double t) {
  final c = SpendleColors.of(context);
  final split = _seg(t, 0.3, 0.6);
  const rent = 200000;
  return _layer([
    _titleBar(context, 'Casas compartilhadas'),
    _houseCard(context, 44, 1),
    _row(
      context,
      _listX,
      120,
      'Aluguel',
      rent,
      highlight: _showing(t, 0.1, 0.2, 0.3, 0.4),
    ),
    // O aluguel se divide: metade para cada um.
    for (final (i, who) in [tr('Você'), 'A'].indexed)
      _at(
        59 + (i == 0 ? -42 : 42) * split,
        150 + 30 * split,
        width: 82,
        Opacity(
          opacity: split,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 5),
            decoration: BoxDecoration(
              color: i == 0 ? c.accent : c.fieldFill,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: c.fieldBorder),
            ),
            child: Column(
              children: [
                Text(
                  who,
                  style: _small(
                    context,
                    size: 7,
                    color: i == 0 ? c.onAccent : c.onField,
                  ),
                ),
                Text(
                  formatCents(rent ~/ 2),
                  style: _small(
                    context,
                    bold: true,
                    color: i == 0 ? c.onAccent : c.onField,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    // A sua parte sai do seu Saldo.
    _fade(_seg(t, 0.66, 0.76), [
      _label(context, 14, 238, tr('Sua parte'), size: 7),
      _valuePill(
        context,
        14,
        248,
        80,
        rent ~/ 2,
        kind: 'accent',
        glow: _showing(t, 0.7, 0.76, 0.9, 1),
      ),
      _label(context, 106, 238, tr('Saldo'), size: 7),
      _valuePill(
        context,
        106,
        248,
        80,
        _lerpCents(_salary, _salary - rent ~/ 2, _seg(t, 0.72, 0.9)),
        kind: 'field',
      ),
    ]),
  ]);
}

// --- Financiamentos ----------------------------------------------------------

const _installment = 104900;

Widget _financingNew(BuildContext context, double t) {
  final c = SpendleColors.of(context);
  final value = _seg(t, 0.06, 0.2, Curves.linear);
  final rate = _seg(t, 0.24, 0.32, Curves.linear);
  final months = _seg(t, 0.36, 0.44, Curves.linear);
  final calc = _seg(t, 0.6, 0.72, Curves.easeOutBack);
  const save = Offset(100, 196);
  return Stack(
    children: [
      _layer([
        _titleBar(context, 'Financiamentos'),
        _field(
          context,
          14,
          40,
          172,
          'Valor',
          _typedCents(4000000, value, step: 100000),
          typing: t > 0.04 && t < 0.22,
        ),
        _field(
          context,
          14,
          78,
          80,
          'Juros ao mês',
          _typed('1,2%', rate),
          typing: t >= 0.22 && t < 0.34,
        ),
        _field(
          context,
          106,
          78,
          80,
          'Parcelas',
          _typed('48', months),
          typing: t >= 0.34 && t < 0.46,
        ),
        _button(context, 50, 186, 100, 'Salvar', pressed: _tap(t, 0.56)),
        if (calc > 0)
          _fade(calc, [
            _at(
              12,
              226,
              width: 176,
              height: 50,
              Container(
                decoration: BoxDecoration(
                  color: c.fieldFill,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: Color.lerp(
                      c.fieldBorder,
                      c.strong,
                      _showing(t, 0.62, 0.7, 0.86, 0.96),
                    )!,
                    width: 1.4,
                  ),
                ),
              ),
            ),
            _label(context, 22, 234, tr('Parcela do mês'), size: 7.5),
            _label(
              context,
              22,
              248,
              formatCents(_installment),
              bold: true,
              size: 12,
            ),
            _label(
              context,
              110,
              250,
              tr('{0} de {1}', ['1', '48']),
              width: 70,
              align: TextAlign.right,
              size: 8,
            ),
          ], dy: 8 * (1 - calc)),
      ]),
      _finger(
        context,
        _path(t, const Offset(150, 380), save, 0.44, 0.54),
        opacity: _showing(t, 0.44, 0.5, 0.62, 0.68),
        press: _seg(t, 0.55, 0.65, Curves.linear),
      ),
    ],
  );
}

Widget _financingMonth(BuildContext context, double t) {
  final drop = _seg(t, 0.3, 0.6, Curves.easeOutBack);
  return Stack(
    children: [
      _home(
        context,
        touch: false,
        fatura: _lerpCents(
          _monthlyTotal,
          _monthlyTotal + _installment,
          _seg(t, 0.6, 0.8),
        ),
        footerGlow: _showing(t, 0.6, 0.66, 0.82, 0.92),
        list: [
          ..._homeRows(context, _monthly),
          if (drop > 0)
            _fade(drop, [
              _row(
                context,
                _listX,
                _rowY(2),
                'Carro',
                _installment,
                detail: '1/48',
                highlight: _showing(t, 0.5, 0.58, 0.8, 0.95),
              ),
            ], dy: -30 * (1 - drop)),
        ],
      ),
      _circleButton(context, _plus, SpendleIcons.plus),
    ],
  );
}

// --- Cartões -----------------------------------------------------------------

const _banks = [
  ('Nubank', Color(0xFF8A05BE)),
  ('Itaú', Color(0xFFEC7000)),
  ('Inter', Color(0xFFFF7A00)),
  ('Santander', Color(0xFFEC0000)),
];

Widget _cardFace(
  BuildContext context,
  double y,
  String name,
  Color color, {
  String? closing,
}) => _at(
  40,
  y,
  width: 120,
  height: 72,
  Container(
    padding: const EdgeInsets.all(9),
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(10),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.2),
          blurRadius: 5,
          offset: const Offset(0, 2),
        ),
      ],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 14,
          height: 10,
          decoration: BoxDecoration(
            color: const Color(0xFFE8C66A),
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const Spacer(),
        Text(
          name,
          maxLines: 1,
          style: _small(context, bold: true, color: Colors.white, size: 9),
        ),
        if (closing != null)
          Text(
            closing,
            maxLines: 1,
            style: _small(context, color: Colors.white, size: 7),
          ),
      ],
    ),
  ),
);

Offset _bankChip(int i) => Offset(54 + (i % 2) * 92.0, 160 + (i ~/ 2) * 26.0);

Widget _cardsBank(BuildContext context, double t) {
  final c = SpendleColors.of(context);
  // Toca num banco e depois troca por outro.
  final pick = t < 0.3 ? -1 : (t < 0.58 ? 1 : 3);
  final (name, color) = pick < 0 ? (tr('Cartão'), c.mainButtons) : _banks[pick];
  return Stack(
    children: [
      _layer([
        _titleBar(context, 'Seus cartões'),
        _cardFace(context, 50, name, color),
        for (final (i, (bank, bankColor)) in _banks.indexed)
          _at(
            _bankChip(i).dx - 40,
            _bankChip(i).dy - 10,
            width: 80,
            height: 20,
            Container(
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: i == pick ? bankColor : c.fieldFill,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: i == pick ? bankColor : c.fieldBorder,
                ),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: bankColor,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      bank,
                      style: _small(
                        context,
                        bold: i == pick,
                        color: i == pick ? Colors.white : c.onField,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ]),
      _finger(
        context,
        t < 0.4
            ? _path(t, const Offset(150, 380), _bankChip(1), 0.04, 0.22)
            : _path(t, _bankChip(1), _bankChip(3), 0.42, 0.52),
        opacity: _showing(t, 0.04, 0.1, 0.72, 0.84),
        press: t < 0.4
            ? _seg(t, 0.24, 0.36, Curves.linear)
            : _seg(t, 0.54, 0.66, Curves.linear),
      ),
    ],
  );
}

Widget _cardsClosing(BuildContext context, double t) {
  final c = SpendleColors.of(context);
  final (bank, color) = _banks.first;
  final day = _seg(t, 0.08, 0.16, Curves.linear);
  // Uma compra antes do fechamento (dia 5) e outra depois.
  final first = _seg(t, 0.3, 0.48);
  final second = _seg(t, 0.56, 0.74);
  final month = YearMonth.now();
  List<Widget> bill(double x, String label, int cents, double glow) => [
    _at(
      x,
      236,
      width: 84,
      height: 44,
      Container(
        decoration: BoxDecoration(
          color: c.fieldFill,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: Color.lerp(c.fieldBorder, c.strong, glow)!,
            width: 1 + glow,
          ),
        ),
      ),
    ),
    _label(
      context,
      x + 6,
      242,
      label,
      width: 72,
      align: TextAlign.center,
      size: 7,
      color: c.onField,
    ),
    _label(
      context,
      x + 6,
      256,
      formatCents(cents),
      width: 72,
      align: TextAlign.center,
      bold: true,
      size: 9,
      color: c.onField,
    ),
  ];
  Widget purchase(String label, double p, double toX) => _at(
    60 + (toX - 60) * p,
    176 + 64 * p,
    Opacity(
      opacity: 1 - _seg(p, 0.85, 1),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: c.mainButtons,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          label,
          style: _small(context, bold: true, color: c.icons1, size: 7.5),
        ),
      ),
    ),
  );
  final closing = _typed('5', day);
  return _layer([
    _titleBar(context, 'Seus cartões'),
    _cardFace(
      context,
      40,
      bank,
      color,
      closing: closing.isEmpty ? null : tr('Fecha dia {0}', [closing]),
    ),
    _field(
      context,
      50,
      122,
      100,
      'Dia do fechamento',
      closing,
      typing: t > 0.06 && t < 0.2,
    ),
    ...bill(
      14,
      month.shortLabel(),
      first > 0.95 ? 5000 : 0,
      _showing(t, 0.46, 0.5, 0.56, 0.62),
    ),
    ...bill(
      102,
      month.addMonths(1).shortLabel(),
      second > 0.95 ? 8000 : 0,
      _showing(t, 0.72, 0.76, 0.86, 0.94),
    ),
    if (first > 0 && first < 1)
      purchase(tr('Compra no dia {0}', ['3']), first, 30),
    if (second > 0 && second < 1)
      purchase(tr('Compra no dia {0}', ['8']), second, 118),
  ]);
}

// --- Importar fatura ---------------------------------------------------------

const _billLines = [('Padaria', 1250), ('Posto', 18000), ('Cinema', 4400)];
const _billFileName = 'fatura.csv';

Widget _billFile(BuildContext context, double t) {
  final c = SpendleColors.of(context);
  final pick = _showing(t, 0.22, 0.3, 0.5, 0.56);
  final done = _seg(t, 0.56, 0.68);
  const choose = Offset(100, 150);
  const file = Offset(80, 283);
  return Stack(
    children: [
      _layer([
        _titleBar(context, 'Importar fatura'),
        _at(
          24,
          60,
          width: 152,
          height: 110,
          Container(
            decoration: BoxDecoration(
              color: Color.lerp(
                c.fieldFill,
                Color.alphaBlend(c.strong.withValues(alpha: 0.25), c.fieldFill),
                done,
              ),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: c.strong.withValues(alpha: 0.6),
                width: 1.3,
              ),
            ),
          ),
        ),
        _at(
          89,
          74,
          SpendleIcon(SpendleIcons.receipt, color: c.strong, size: 22),
        ),
        _button(
          context,
          40,
          140,
          120,
          'Escolher arquivo',
          pressed: _tap(t, 0.18),
        ),
        if (done > 0)
          _fade(done, [
            _label(
              context,
              24,
              106,
              _billFileName,
              width: 152,
              align: TextAlign.center,
              bold: true,
              size: 8,
              color: c.onField,
            ),
          ]),
        // Os arquivos do celular.
        _sheet(context, pick, 120, [
          _label(context, 14, 12, tr('Arquivos'), bold: true, size: 9),
          _row(
            context,
            12,
            32,
            _billFileName,
            null,
            width: 176,
            highlight: _tap(t, 0.46),
          ),
          _row(context, 12, 58, 'foto.jpg', null, width: 176),
        ]),
      ]),
      _finger(
        context,
        t < 0.32
            ? _path(t, const Offset(150, 380), choose, 0.03, 0.15)
            : _path(t, choose, file, 0.32, 0.42),
        opacity: _showing(t, 0.03, 0.08, 0.5, 0.56),
        press: t < 0.32
            ? _seg(t, 0.16, 0.26, Curves.linear)
            : _seg(t, 0.44, 0.54, Curves.linear),
      ),
    ],
  );
}

Widget _billLaunch(BuildContext context, double t) {
  const launch = Offset(100, 290);
  final launched = _seg(t, 0.6, 0.8);
  return Stack(
    children: [
      _layer([
        _titleBar(context, 'Importar fatura'),
        _label(
          context,
          14,
          36,
          tr('Confira as compras'),
          bold: true,
          size: 8.5,
        ),
        for (final (i, (name, cents)) in _billLines.indexed)
          _row(
            context,
            _listX,
            54.0 + i * 26,
            name,
            cents,
            check: _seg(t, 0.1 + i * 0.1, 0.16 + i * 0.1),
            dim: launched,
          ),
        _button(context, 50, 280, 100, 'Lançar', pressed: _tap(t, 0.56)),
        _fade(_seg(t, 0.78, 0.88), [
          _label(
            context,
            14,
            150,
            tr('{0} compras lançadas', ['3']),
            width: 172,
            align: TextAlign.center,
            bold: true,
            size: 10,
          ),
        ]),
      ]),
      _finger(
        context,
        _path(t, const Offset(150, 380), launch, 0.36, 0.52),
        opacity: _showing(t, 0.36, 0.42, 0.62, 0.7),
        press: _seg(t, 0.54, 0.64, Curves.linear),
      ),
    ],
  );
}
