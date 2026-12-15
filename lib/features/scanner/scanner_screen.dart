import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../ui/platform/device_kind.dart';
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
    final isBarcode = widget.kind == ScanKind.barcode;
    final size = MediaQuery.sizeOf(context);
    final window = isBarcode
        ? Size((size.width * 0.8).clamp(0, 360), 150)
        : Size.square(
            math.min((size.width * 0.7).clamp(0, 320), size.height * 0.4),
          );

    return Scaffold(
      backgroundColor: Colors.black,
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
            errorBuilder: (context, error) => Center(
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
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    height: 1.5,
                  ),
                ),
              ),
            ),
          ),
          // Máscara escura com a janela de leitura.
          IgnorePointer(child: CustomPaint(painter: _MaskPainter(window))),
          // A dica e o botão de digitar ficam fora da janela de leitura: a
          // dica logo acima da moldura, o botão logo abaixo. As posições
          // saem do mesmo centro que a máscara usa, então nada atravessa a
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
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.55),
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              isBarcode
                                  ? Icons.qr_code_scanner
                                  : Icons.receipt_long_outlined,
                              color: const Color(0xFFC6F432),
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
                                style: const TextStyle(
                                  color: Colors.white,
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
                  Positioned(
                    left: 24,
                    right: 24,
                    top: bottom + 24,
                    child: Center(
                      child: TextButton.icon(
                        onPressed: _typeCode,
                        icon: Icon(
                          isBarcode ? Icons.keyboard_alt_outlined : Icons.link,
                          color: Colors.white,
                          size: 18,
                        ),
                        label: Text(
                          isBarcode
                              ? tr('Digitar o código')
                              : tr('Colar o link da nota'),
                          style: const TextStyle(color: Colors.white),
                        ),
                        style: TextButton.styleFrom(
                          backgroundColor: Colors.white.withValues(alpha: 0.16),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 12,
                          ),
                          shape: const StadiumBorder(),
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
                    icon: Icons.close,
                    tooltip: tr('Fechar'),
                    onTap: () => Navigator.of(context).pop(),
                  ),
                  const Spacer(),
                  _RoundButton(
                    icon: Icons.flashlight_on_outlined,
                    tooltip: tr('Lanterna'),
                    onTap: _controller.toggleTorch,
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

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.icon,
    required this.onTap,
    required this.tooltip,
  });

  final IconData icon;
  final VoidCallback onTap;
  final String tooltip;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tr(tooltip),
    child: Material(
      color: Colors.white.withValues(alpha: 0.18),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Icon(icon, color: Colors.white),
        ),
      ),
    ),
  );
}

class _MaskPainter extends CustomPainter {
  _MaskPainter(this.window);

  final Size window;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromCenter(
      center: size.center(Offset.zero),
      width: window.width,
      height: window.height,
    );
    final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(22));
    final mask = Path()
      ..addRect(Offset.zero & size)
      ..addRRect(rrect)
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(
      mask,
      Paint()..color = Colors.black.withValues(alpha: 0.55),
    );
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = const Color(0xFFC6F432)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3,
    );
  }

  @override
  bool shouldRepaint(covariant _MaskPainter oldDelegate) =>
      oldDelegate.window != window;
}
