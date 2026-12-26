import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../ui/platform/device_kind.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/glass.dart';
import '../../ui/widgets/spendle_widgets.dart';
import '../../core/i18n.dart';
import 'product_code.dart';

enum ScanKind {
  /// Código de barras de produto (EAN).
  barcode,

  /// QR Code da nota fiscal (NFC-e).
  receipt,
}

/// Abre a câmera e devolve o código lido (ou null se cancelar). Onde não há
/// câmera para ler códigos (app de Windows e de Linux), pede para digitar o
/// código ou colar o link da nota direto.
Future<String?> scanCode(BuildContext context, ScanKind kind) async {
  if (!hasCameraScanner) {
    final code = await typeCode(context, kind);
    if (code == null || code.isEmpty || !context.mounted) return null;
    return kind == ScanKind.barcode ? checkTypedBarcode(context, code) : code;
  }
  return Navigator.of(context).push<String>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => ScannerScreen(kind: kind),
    ),
  );
}

/// Campo para digitar o código de barras ou colar o link da nota fiscal.
Future<String?> typeCode(BuildContext context, ScanKind kind) => showTextDialog(
  context,
  title: kind == ScanKind.barcode
      ? tr('Número do código de barras:')
      : tr('Link da nota fiscal:'),
  okLabel: tr('Usar'),
);

/// O código de barras digitado, só com os números, se for de um produto.
/// Se não for (faltou um número, trocou um, ou é o código curto da fábrica
/// que alguns tubos têm), avisa e devolve null.
String? checkTypedBarcode(BuildContext context, String typed) {
  final code = productBarcode(typed);
  if (code == null) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(
          tr(
            'Esse número não é de um código de barras de produto. Confira os 13 números embaixo das barras.',
          ),
        ),
      ),
    );
  }
  return code;
}

/// Quanto tempo sem ler nada até mostrar a ajuda de onde fica o código.
const scannerHelpDelay = Duration(seconds: 6);

/// Quanto o botão de aproximar dá de zoom (0 a 1 do zoom da câmera), quando
/// a câmera abre sem zoom.
const scannerZoomIn = 0.35;

/// Zoom (vezes) com que a câmera do código de barras abre no Android. Em 1x,
/// a câmera principal dos celulares novos (Galaxy S25 FE, por exemplo) vê
/// tanta coisa que o código, a um palmo, fica pequeno demais para ler, e só
/// lia encostando. Em 2x ele enche a área de leitura à distância de sempre,
/// e ainda cabe inteiro de perto.
const scannerStartZoom = 2.0;

/// O zoom inicial vai como vezes (acima de 1) só no Android; no iPhone o
/// mesmo valor seria lido como 0 a 1 e abriria no zoom máximo.
double? scannerInitialZoom(TargetPlatform platform) =>
    platform == TargetPlatform.android ? scannerStartZoom : null;

class ScannerScreen extends StatefulWidget {
  const ScannerScreen({super.key, required this.kind});

  final ScanKind kind;

  @override
  State<ScannerScreen> createState() => _ScannerScreenState();
}

class _ScannerScreenState extends State<ScannerScreen> {
  late final MobileScannerController _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    // Só os códigos que os mercados usam para o produto. O Code 128 saiu:
    // ele lia códigos internos de lote e de caixa, que nenhuma base conhece.
    formats: widget.kind == ScanKind.barcode
        ? const [
            BarcodeFormat.ean13,
            BarcodeFormat.ean8,
            BarcodeFormat.upcA,
            BarcodeFormat.upcE,
          ]
        : const [BarcodeFormat.qrCode],
    // No Android a câmera abria em 640x480, pouco para códigos pequenos
    // como o de um tubo de pasta de dente.
    cameraResolution: const Size(1920, 1080),
    // No Android, aproxima sozinho quando o código está longe.
    autoZoom: true,
    initialZoom: scannerInitialZoom(defaultTargetPlatform),
  );
  bool _done = false;
  // Abre com o zoom inicial: o botão mostra "Afastar".
  late bool _zoomed = scannerInitialZoom(defaultTargetPlatform) != null;
  // O zoom inicial em 0 a 1, como a câmera conta, para o botão voltar a ele.
  double? _startScale;
  bool _showHelp = false;
  Timer? _helpTimer;

  @override
  void initState() {
    super.initState();
    if (_zoomed) _controller.addListener(_rememberStartZoom);
    if (widget.kind == ScanKind.barcode) {
      _helpTimer = Timer(scannerHelpDelay, () {
        if (mounted && !_done) setState(() => _showHelp = true);
      });
    }
  }

  void _rememberStartZoom() {
    final scale = _controller.value.zoomScale;
    if (!_controller.value.isRunning || scale <= 0) return;
    _startScale = scale;
    _controller.removeListener(_rememberStartZoom);
  }

  @override
  void dispose() {
    _controller.removeListener(_rememberStartZoom);
    _helpTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _toggleZoom() async {
    setState(() => _zoomed = !_zoomed);
    try {
      // Afastar volta ao 1x: o zoom 0 da câmera, nos celulares com lente
      // grande-angular, abre nela, e ela não foca de perto.
      _zoomed
          ? await _controller.setZoomScale(_startScale ?? scannerZoomIn)
          : await _controller.resetZoomScale();
    } catch (_) {
      // Câmera sem zoom: fica como está.
    }
  }

  void _finish(String value) {
    if (_done) return;
    _done = true;
    HapticFeedback.mediumImpact();
    Navigator.of(context).pop(value);
  }

  Future<void> _typeCode() async {
    final typed = await typeCode(context, widget.kind);
    if (typed == null || typed.isEmpty || !mounted) return;
    final code = widget.kind == ScanKind.barcode
        ? checkTypedBarcode(context, typed)
        : typed;
    if (code != null) _finish(code);
  }

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return Scaffold(
      // Antes de a câmera abrir (e se ela não abrir), a janela de leitura
      // mostra o fundo do tema, não um buraco preto.
      backgroundColor: c.window,
      body: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(
            controller: _controller,
            // Um toque na imagem foca ali: ajuda com códigos pequenos e
            // embalagens curvas.
            tapToFocus: true,
            onDetect: (capture) {
              final value = pickScannedCode(
                widget.kind,
                capture.barcodes.map((b) => b.rawValue),
              );
              if (value != null) _finish(value);
            },
            errorBuilder: (context, error) => ColoredBox(
              color: c.window,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Text(
                    error.errorCode == MobileScannerErrorCode.permissionDenied
                        ? tr(
                            'O Spendle precisa de permissão para usar a câmera.\nLibere nas configurações do aparelho ou digite o código.',
                          )
                        : tr(
                            'Não foi possível abrir a câmera.\nVocê pode digitar o código.',
                          ),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: c.text, fontSize: 15, height: 1.5),
                  ),
                ),
              ),
            ),
          ),
          ScannerOverlay(
            kind: widget.kind,
            onClose: () => Navigator.of(context).pop(),
            onTorch: _controller.toggleTorch,
            onTypeCode: _typeCode,
            onZoom: _toggleZoom,
            zoomed: _zoomed,
            showHelp: _showHelp,
          ),
        ],
      ),
    );
  }
}

/// O código que vale entre os que a câmera achou: para produto, o primeiro
/// com o dígito verificador certo (só os números); para a nota, o primeiro
/// que não está vazio.
String? pickScannedCode(ScanKind kind, Iterable<String?> values) {
  for (final v in values) {
    if (v == null || v.isEmpty) continue;
    if (kind == ScanKind.receipt) return v;
    final code = productBarcode(v);
    if (code != null) return code;
  }
  return null;
}

/// Tudo o que fica por cima da câmera: o fundo do tema em volta da janela
/// de leitura, a moldura, a dica, o botão de digitar o código e os botões
/// de fechar e da lanterna. Segue a skin escolhida como o resto do app: o
/// mesmo fundo com manchas de cor da tela inicial, os botões redondos e as
/// pílulas do tema. Só a janela de leitura mostra a câmera.
class ScannerOverlay extends StatelessWidget {
  const ScannerOverlay({
    super.key,
    required this.kind,
    required this.onClose,
    required this.onTorch,
    required this.onTypeCode,
    this.onZoom,
    this.zoomed = false,
    this.showHelp = false,
  });

  final ScanKind kind;
  final VoidCallback onClose;
  final VoidCallback onTorch;
  final VoidCallback onTypeCode;

  /// Aproxima ou afasta a câmera (só no código de barras).
  final VoidCallback? onZoom;
  final bool zoomed;

  /// Mostra onde procurar o código quando a câmera demora a ler.
  final bool showHelp;

  /// Tamanho da janela de leitura numa tela de [screen].
  static Size windowFor(ScanKind kind, Size screen) => kind == ScanKind.barcode
      ? Size((screen.width * 0.8).clamp(0, 360), 150)
      : Size.square(
          math.min((screen.width * 0.7).clamp(0, 320), screen.height * 0.4),
        );

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final dark = c.brightness == Brightness.dark;
    final isBarcode = kind == ScanKind.barcode;
    final window = windowFor(kind, MediaQuery.sizeOf(context));

    return AnnotatedRegion<SystemUiOverlayStyle>(
      // Ícones da barra de status escuros nos temas claros, claros nos
      // escuros, como nas outras telas.
      value: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Fundo do tema com um recorte no meio: a janela de leitura.
          IgnorePointer(
            child: ClipPath(
              clipper: _OutsideWindow(window),
              child: const AmbientBackground(),
            ),
          ),
          IgnorePointer(
            child: CustomPaint(
              painter: _FramePainter(window, c.strong, c.window),
            ),
          ),
          // A dica e o botão de digitar ficam fora da janela de leitura: a
          // dica logo acima da moldura, o botão logo abaixo. As posições
          // saem do mesmo centro que o recorte usa, então nada atravessa a
          // borda, qualquer que seja o tamanho da tela.
          LayoutBuilder(
            builder: (context, box) {
              final center = box.maxHeight / 2;
              final top = center - window.height / 2;
              final bottom = center + window.height / 2;
              return Stack(
                children: [
                  Positioned(
                    left: 24,
                    right: 24,
                    bottom: box.maxHeight - top + 20,
                    child: Center(
                      child: Glass(
                        radius: 18,
                        blur: 0,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 10,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SpendleIcon(
                                isBarcode
                                    ? SpendleIcons.barcode
                                    : SpendleIcons.receipt,
                                color: c.strong,
                                size: 20,
                              ),
                              const SizedBox(width: 10),
                              Flexible(
                                child: Text(
                                  isBarcode
                                      ? tr(
                                          'Aponte para o código de barras do produto',
                                        )
                                      : tr(
                                          'Aponte para o QR Code no rodapé da nota fiscal',
                                        ),
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: SpendleColors.readableOn(
                                      c.text,
                                      c.window,
                                    ),
                                    fontSize: 14,
                                    height: 1.35,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 24,
                    right: 24,
                    top: bottom + 24,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IntrinsicWidth(
                          child: PillButton(
                            label: isBarcode
                                ? tr('Digitar o código')
                                : tr('Colar o link da nota'),
                            icon: SpendleIcons.pencil,
                            primary: false,
                            onPressed: onTypeCode,
                          ),
                        ),
                        if (isBarcode && showHelp) ...[
                          const SizedBox(height: 16),
                          _ScanHelp(color: c),
                        ],
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _RoundButton(
                    icon: SpendleIcon(
                      SpendleIcons.x,
                      color: c.icons1,
                      size: 28,
                    ),
                    tooltip: tr('Fechar'),
                    onTap: onClose,
                  ),
                  const Spacer(),
                  if (isBarcode && onZoom != null) ...[
                    _RoundButton(
                      icon: Icon(
                        zoomed ? Icons.zoom_out : Icons.zoom_in,
                        color: c.icons1,
                        size: 24,
                      ),
                      tooltip: zoomed ? tr('Afastar') : tr('Aproximar'),
                      onTap: onZoom!,
                    ),
                    const SizedBox(width: 12),
                  ],
                  _RoundButton(
                    icon: Icon(
                      Icons.flashlight_on_outlined,
                      color: c.icons1,
                      size: 22,
                    ),
                    tooltip: tr('Lanterna'),
                    onTap: onTorch,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Ajuda que aparece quando a câmera demora a ler: onde fica o código do
/// produto e o que fazer com código pequeno. Alguns tubos têm, no verso,
/// só um código curto da fábrica, sem números embaixo, que não é o do
/// produto.
class _ScanHelp extends StatelessWidget {
  const _ScanHelp({required this.color});

  final SpendleColors color;

  @override
  Widget build(BuildContext context) {
    final c = color;
    final style = TextStyle(
      color: SpendleColors.readableOn(c.text, c.window),
      fontSize: 13.5,
      height: 1.4,
    );
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 360),
      child: Glass(
        radius: 18,
        blur: 0,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                tr('Não está lendo?'),
                style: style.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              Text(
                tr(
                  'Procure o código com 13 números embaixo das barras. No Brasil ele começa com 789.',
                ),
                style: style,
              ),
              const SizedBox(height: 4),
              Text(
                tr(
                  'Código curto e sem números, como no verso de alguns tubos, não é o do produto: veja a caixa ou a ponta do tubo.',
                ),
                style: style,
              ),
              const SizedBox(height: 4),
              Text(
                tr(
                  'Código pequeno: afaste um pouco, use o botão de aproximar e toque na imagem para focar.',
                ),
                style: style,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Botão redondo do tema (o mesmo de [CircleIconButton]), aqui com 44 px e
/// aceitando um ícone do Material, porque a lanterna não tem SVG próprio.
class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.icon,
    required this.onTap,
    required this.tooltip,
  });

  final Widget icon;
  final VoidCallback onTap;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: c.mainButtons,
        shape: CircleBorder(side: c.edgeSide(c.mainButtons)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          hoverColor: c.mainButtonsHover,
          child: SizedBox(width: 44, height: 44, child: Center(child: icon)),
        ),
      ),
    );
  }
}

/// A tela toda menos a janela de leitura no centro.
class _OutsideWindow extends CustomClipper<Path> {
  _OutsideWindow(this.window);

  final Size window;

  @override
  Path getClip(Size size) => Path()
    ..addRect(Offset.zero & size)
    ..addRRect(_windowRRect(size, window))
    ..fillType = PathFillType.evenOdd;

  @override
  bool shouldReclip(covariant _OutsideWindow oldClipper) =>
      oldClipper.window != window;
}

RRect _windowRRect(Size screen, Size window) => RRect.fromRectAndRadius(
  Rect.fromCenter(
    center: screen.center(Offset.zero),
    width: window.width,
    height: window.height,
  ),
  const Radius.circular(22),
);

/// Moldura da janela de leitura, na cor forte do tema, com um filete na
/// cor da janela do lado de dentro: assim ela aparece tanto sobre um papel
/// branco quanto sobre uma embalagem escura.
class _FramePainter extends CustomPainter {
  _FramePainter(this.window, this.color, this.edge);

  final Size window;
  final Color color;
  final Color edge;

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = _windowRRect(size, window);
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = edge
        ..style = PaintingStyle.stroke
        ..strokeWidth = 8,
    );
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.5,
    );
  }

  @override
  bool shouldRepaint(covariant _FramePainter oldDelegate) =>
      oldDelegate.window != window ||
      oldDelegate.color != color ||
      oldDelegate.edge != edge;
}
