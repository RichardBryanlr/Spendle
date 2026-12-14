import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../ui/widgets/spendle_widgets.dart';

enum ScanKind {
  /// Código de barras de produto (EAN).
  barcode,

  /// QR Code da nota fiscal (NFC-e).
  receipt,
}

/// Abre a câmera e devolve o código lido (ou null se cancelar).
Future<String?> scanCode(BuildContext context, ScanKind kind) =>
    Navigator.of(context).push<String>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => ScannerScreen(kind: kind),
      ),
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
    final code = await showTextDialog(
      context,
      title: widget.kind == ScanKind.barcode
          ? 'Número do código de barras:'
          : 'Link da nota fiscal:',
      okLabel: 'Usar',
    );
    if (code != null && code.isNotEmpty && mounted) _finish(code);
  }

  @override
  Widget build(BuildContext context) {
    final isBarcode = widget.kind == ScanKind.barcode;
    final size = MediaQuery.sizeOf(context);
    final window = isBarcode
        ? Size((size.width * 0.8).clamp(0, 360), 150)
        : Size.square((size.width * 0.7).clamp(0, 320));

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
                      ? 'O Spendle precisa de permissão para usar a câmera.\n'
                            'Libere nas configurações do aparelho ou digite o código.'
                      : 'Não foi possível abrir a câmera.\nVocê pode digitar o código.',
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
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  Row(
                    children: [
                      _RoundButton(
                        icon: Icons.close,
                        tooltip: 'Fechar',
                        onTap: () => Navigator.of(context).pop(),
                      ),
                      const Spacer(),
                      _RoundButton(
                        icon: Icons.flashlight_on_outlined,
                        tooltip: 'Lanterna',
                        onTap: _controller.toggleTorch,
                      ),
                    ],
                  ),
                  const Spacer(),
                  Text(
                    isBarcode
                        ? 'Aponte para o código de barras do produto'
                        : 'Aponte para o QR Code no rodapé da nota fiscal',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  SizedBox(height: window.height / 2 + size.height * 0.12),
                  TextButton(
                    onPressed: _typeCode,
                    child: Text(
                      isBarcode ? 'Digitar o código' : 'Colar o link da nota',
                      style: const TextStyle(
                        color: Colors.white,
                        decoration: TextDecoration.underline,
                      ),
                    ),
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
    message: tooltip,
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
