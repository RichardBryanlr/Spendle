/// Câmera da etiqueta de preço, ao vivo: lê o texto quadro a quadro no
/// próprio celular (sem internet) e mostra o preço grande quando ele aparece
/// igual em alguns quadros seguidos. Um toque confirma.
library;

import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/i18n.dart';
import '../../core/money.dart';
import 'price_tag.dart';

/// Abre a câmera e devolve a etiqueta confirmada (null = fechou). Com
/// [autoUse], o preço achado vale sozinho, sem tocar em Usar: é o caso logo
/// depois de ler o código de barras, com o produto na mão.
Future<PriceTag?> scanPriceTag(BuildContext context, {bool autoUse = false}) =>
    Navigator.of(context).push<PriceTag>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => PriceTagScanner(autoUse: autoUse),
      ),
    );

/// Quanto o preço achado fica na tela antes de valer sozinho ([autoUse]).
const priceTagAutoUseDelay = Duration(milliseconds: 900);

/// Zoom (vezes) com que a câmera da etiqueta abre. A etiqueta é maior que o
/// código de barras, então pede menos que ele.
const priceTagStartZoom = 1.5;

/// O zoom inicial dentro do que a câmera aceita; null quando ela não tem
/// zoom.
double? priceTagZoomLevel(double min, double max) =>
    max <= min ? null : priceTagStartZoom.clamp(min, max).toDouble();

/// Quantos quadros seguidos com o mesmo preço até mostrar.
const _sameFrames = 3;

class PriceTagScanner extends StatefulWidget {
  const PriceTagScanner({
    super.key,
    this.autoUse = false,
    @visibleForTesting this.startCamera = true,
  });

  final bool autoUse;

  /// Os testes abrem a tela sem câmera e entregam a leitura com
  /// [PriceTagScannerState.debugRead].
  final bool startCamera;

  @override
  State<PriceTagScanner> createState() => PriceTagScannerState();
}

class PriceTagScannerState extends State<PriceTagScanner> {
  TextRecognizer? _reader;
  CameraController? _cam;
  bool _busy = false;
  bool _failed = false;
  int? _last;
  int _hits = 0;
  PriceTag? _ready;
  Timer? _autoUse;

  /// A tela já foi fechada (Usar, X, voltar ou o preço que vale sozinho).
  /// Fechar duas vezes tirava também a tela de baixo, e o app ficava todo
  /// preto: o preço valia sozinho logo depois de a pessoa tocar em Usar.
  bool _closed = false;

  @override
  void initState() {
    super.initState();
    if (widget.startCamera) _start();
  }

  /// Fecha a tela uma vez só, devolvendo [tag]. Para a câmera na hora, sem
  /// esperar a animação da tela acabar.
  void _close([PriceTag? tag]) {
    if (_closed || !mounted) return;
    _closed = true;
    _autoUse?.cancel();
    _stopCamera();
    Navigator.of(context).pop(tag);
  }

  void _stopCamera() {
    final cam = _cam;
    if (cam != null && cam.value.isStreamingImages) {
      cam.stopImageStream().catchError((_) {});
    }
  }

  /// Entrega uma leitura como se viesse da câmera (só nos testes).
  @visibleForTesting
  void debugRead(PriceTag tag) => _track(tag);

  // Um pouco de zoom para ler a etiqueta da prateleira sem encostar.
  Future<void> _zoomIn(CameraController cam) async {
    try {
      final level = priceTagZoomLevel(
        await cam.getMinZoomLevel(),
        await cam.getMaxZoomLevel(),
      );
      if (level != null) await cam.setZoomLevel(level);
    } catch (_) {
      // Câmera sem zoom: lê como está.
    }
  }

  Future<void> _start() async {
    try {
      final cams = await availableCameras();
      final back = cams.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cams.first,
      );
      final cam = CameraController(
        back,
        // Em 720p o nome da etiqueta, a um palmo, saía com poucos pixels.
        ResolutionPreset.veryHigh,
        enableAudio: false,
        imageFormatGroup: defaultTargetPlatform == TargetPlatform.android
            ? ImageFormatGroup.nv21
            : ImageFormatGroup.bgra8888,
      );
      await cam.initialize();
      if (!mounted || _closed) return await cam.dispose();
      await _zoomIn(cam);
      _reader = TextRecognizer();
      await cam.startImageStream(_onFrame);
      setState(() => _cam = cam);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  // Um quadro por vez: os que chegam enquanto o anterior é lido são pulados.
  Future<void> _onFrame(CameraImage image) async {
    final reader = _reader;
    if (_busy || _closed || !mounted || reader == null) return;
    final input = _input(image);
    if (input == null) return;
    _busy = true;
    try {
      final text = await reader.processImage(input);
      _track(
        readPriceTag([
          for (final block in text.blocks)
            for (final line in block.lines)
              TagLine(
                line.text,
                height: line.boundingBox.height,
                top: line.boundingBox.top,
                // A coluna de cada preço: varejo de um lado, atacado do
                // outro.
                left: line.boundingBox.left,
                width: line.boundingBox.width,
              ),
        ]),
      );
    } catch (_) {
      // Um quadro ruim não para a câmera.
    } finally {
      _busy = false;
    }
  }

  void _track(PriceTag tag) {
    final price = tag.priceCents;
    if (price == null) return;
    _hits = price == _last ? _hits + 1 : 1;
    _last = price;
    if (_hits < _sameFrames || _closed || !mounted) return;
    setState(
      () => _ready = PriceTag(
        priceCents: price,
        name: tag.name ?? _ready?.name,
        barcode: tag.barcode ?? _ready?.barcode,
        // Os preços por quantidade vêm em letra menor e nem todo quadro os
        // lê: fica o último que leu.
        tiers: tag.tiers.isNotEmpty ? tag.tiers : _ready?.tiers ?? const [],
      ),
    );
    if (widget.autoUse && _autoUse == null) {
      HapticFeedback.mediumImpact();
      _autoUse = Timer(priceTagAutoUseDelay, () => _close(_ready));
    }
  }

  InputImage? _input(CameraImage image) {
    final cam = _cam;
    if (cam == null || image.planes.length != 1) return null;
    final rotation = InputImageRotationValue.fromRawValue(
      cam.description.sensorOrientation,
    );
    final format = InputImageFormatValue.fromRawValue(image.format.raw as int);
    if (rotation == null || format == null) return null;
    final plane = image.planes.first;
    return InputImage.fromBytes(
      bytes: plane.bytes,
      metadata: InputImageMetadata(
        size: Size(image.width.toDouble(), image.height.toDouble()),
        rotation: rotation,
        format: format,
        bytesPerRow: plane.bytesPerRow,
      ),
    );
  }

  @override
  void dispose() {
    _closed = true;
    _autoUse?.cancel();
    final cam = _cam;
    if (cam != null) {
      (cam.value.isStreamingImages
              ? cam.stopImageStream().catchError((_) {})
              : Future<void>.value())
          .whenComplete(cam.dispose);
    }
    _reader?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cam = _cam;
    final ready = _ready;
    final screen = Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (cam != null) Center(child: CameraPreview(cam)),
          if (_failed)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                  tr('Sem acesso à câmera.'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 16),
                ),
              ),
            ),
          SafeArea(
            child: Align(
              alignment: Alignment.topLeft,
              child: IconButton(
                tooltip: tr('Fechar'),
                icon: const Icon(Icons.close, color: Colors.white),
                onPressed: _close,
              ),
            ),
          ),
          if (!_failed)
            SafeArea(
              child: Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                  child: ready == null
                      ? Text(
                          tr('Aponte para a etiqueta'),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                          ),
                        )
                      : _Found(tag: ready, onUse: () => _close(ready)),
                ),
              ),
            ),
        ],
      ),
    );
    // Voltar pelo gesto ou pelo botão do aparelho também conta como fechar:
    // o preço não vale sozinho depois disso.
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) return;
        _closed = true;
        _autoUse?.cancel();
        _stopCamera();
      },
      child: screen,
    );
  }
}

/// O preço achado, grande, e o botão que confirma.
class _Found extends StatelessWidget {
  const _Found({required this.tag, required this.onUse});

  final PriceTag tag;
  final VoidCallback onUse;

  @override
  Widget build(BuildContext context) => Container(
    key: const ValueKey('price-tag-found'),
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: Colors.black.withValues(alpha: 0.75),
      borderRadius: BorderRadius.circular(24),
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          formatCents(tag.priceCents!),
          style: const TextStyle(
            color: Colors.white,
            fontSize: 44,
            fontWeight: FontWeight.w700,
          ),
        ),
        for (final t in tag.tiers)
          Text(
            tr('A partir de {0}: {1} cada', [
              t.minQuantity,
              formatCents(t.unitCents),
            ]),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
        if (tag.name != null)
          Text(
            tag.name!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white70, fontSize: 14),
          ),
        const SizedBox(height: 14),
        SizedBox(
          width: double.infinity,
          child: FilledButton(onPressed: onUse, child: Text(tr('Usar'))),
        ),
      ],
    ),
  );
}
