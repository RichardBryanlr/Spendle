import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Um arquivo da fatura: o nome e o conteúdo.
class PickedFile {
  const PickedFile(this.name, this.bytes, {this.tooBig = false});

  final String name;
  final Uint8List bytes;

  /// Grande demais para ser uma fatura (nem foi lido).
  final bool tooBig;
}

/// Arquivos maiores que isso não são uma fatura (o CSV de um ano inteiro
/// tem poucas dezenas de KB).
const maxBillFileBytes = 5 * 1024 * 1024;

/// Abre o seletor de arquivos do sistema (todas as plataformas). Devolve
/// null se o usuário cancelar.
Future<PickedFile?> pickBillFile() async {
  // Android e iOS não conhecem bem a extensão .ofx: lá dá para escolher
  // qualquer arquivo, e o leitor diz se não for uma fatura.
  final filtered =
      kIsWeb ||
      const {
        TargetPlatform.windows,
        TargetPlatform.linux,
        TargetPlatform.macOS,
      }.contains(defaultTargetPlatform);
  final file = await FilePicker.pickFile(
    type: filtered ? FileType.custom : FileType.any,
    allowedExtensions: filtered
        ? const ['csv', 'ofx', 'qfx', 'txt', 'xlsx', 'xls', 'pdf']
        : null,
  );
  if (file == null) return null;
  final size = await file.length();
  if (size != null && size > maxBillFileBytes) {
    return PickedFile(file.name, Uint8List(0), tooBig: true);
  }
  final bytes = await file.readAsBytes();
  return PickedFile(file.name, bytes);
}

/// Arquivos mandados ao Spendle pelo "Compartilhar" ou "Abrir com" do
/// Android (MainActivity.kt). Fora do Android não chega nada.
abstract class SharedFileBridge {
  bool get supported;

  /// O arquivo que abriu o app, se houver (só é entregue uma vez).
  Future<PickedFile?> take();

  /// Arquivos que chegam com o app já aberto.
  Stream<PickedFile> get incoming;
}

class _NoSharedFiles implements SharedFileBridge {
  const _NoSharedFiles();

  @override
  bool get supported => false;

  @override
  Future<PickedFile?> take() async => null;

  @override
  Stream<PickedFile> get incoming => const Stream.empty();
}

class _AndroidSharedFiles implements SharedFileBridge {
  _AndroidSharedFiles() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'fileShared') {
        final file = _fromMap(call.arguments);
        if (file != null) _controller.add(file);
      }
    });
  }

  static const _channel = MethodChannel('spendle/shared_file');
  final _controller = StreamController<PickedFile>.broadcast();

  static PickedFile? _fromMap(Object? args) {
    if (args is! Map) return null;
    final bytes = args['bytes'];
    if (bytes is! Uint8List || bytes.isEmpty) return null;
    return PickedFile((args['name'] as String?) ?? 'fatura', bytes);
  }

  @override
  bool get supported => true;

  @override
  Future<PickedFile?> take() async {
    try {
      return _fromMap(await _channel.invokeMethod<Object?>('take'));
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Stream<PickedFile> get incoming => _controller.stream;
}

final sharedFileBridgeProvider = Provider<SharedFileBridge>(
  (ref) => !kIsWeb && defaultTargetPlatform == TargetPlatform.android
      ? _AndroidSharedFiles()
      : const _NoSharedFiles(),
);
