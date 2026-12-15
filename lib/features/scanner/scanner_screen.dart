import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../ui/platform/device_kind.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/glass.dart';
import '../../ui/widgets/spendle_widgets.dart';
import '../../core/i18n.dart';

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
    return code == null || code.isEmpty ? null : code;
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

class ScannerScreen extends StatefulWidget {
  const ScannerScreen({super.key, required this.kind});

  final ScanKind kind;

  @override
  State<ScannerScreen> createState() => _ScannerScreenState();
}

class _ScannerScreenState extends State<ScannerScreen> {
  late final MobileScannerController _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    formats: widget.kind == ScanKind.barcode
        ? const [
            BarcodeFormat.ean13,
            BarcodeFormat.ean8,
            BarcodeFormat.upcA,
            BarcodeFormat.upcE,
            BarcodeFormat.code128,
          ]
        : const [BarcodeFormat.qrCode],
  );
  bool _done = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _finish(String value) {
    if (_done) return;
    _done = true;
    HapticFeedback.mediumImpact();
    Navigator.of(context).pop(value);
  }

  Future<void> _typeCode() async {
    final code = await typeCode(context, widget.kind);
    if (code != null && code.isNotEmpty && mounted) _finish(code);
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
            onDetect: (capture) {
              final value = capture.barcodes
                  .map((b) => b.rawValue)
                  .whereType<String>()
                  .firstOrNull;
              if (value != null && value.isNotEmpty) _finish(value);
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
          ),
        ],
      ),
    );
  }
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
  });

  final ScanKind kind;
  final VoidCallback onClose;
  final VoidCallback onTorch;
  final VoidCallback onTypeCode;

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
                    child: Center(
                      child: IntrinsicWidth(
                        child: PillButton(
                          label: isBarcode
                              ? tr('Digitar o código')
                              : tr('Colar o link da nota'),
                          icon: SpendleIcons.pencil,
                          primary: false,
                          onPressed: onTypeCode,
                        ),
                      ),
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
