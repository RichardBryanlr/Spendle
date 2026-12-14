import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import 'update_info.dart';

/// Canal com android/app/src/main/kotlin/.../UpdateInstaller.kt.
const _channel = MethodChannel('spendle/updater');

/// Resultado da instalação em andamento, avisado pelo código nativo.
Completer<String?>? _pending;
bool _listening = false;

void _listen() {
  if (_listening) return;
  _listening = true;
  _channel.setMethodCallHandler((call) async {
    if (call.method != 'installStatus') return;
    final args = (call.arguments as Map?) ?? const {};
    final status = args['status'];
    final pending = _pending;
    if (pending == null || pending.isCompleted) return;
    if (status == 'failure') {
      pending.complete((args['message'] as String?) ?? 'Falha ao instalar');
    } else {
      // success: o app é fechado pelo Android logo em seguida.
      // pending_user_action: o Android mostra a tela de confirmação dele.
      pending.complete(null);
    }
  });
}

Future<Directory> _updatesDir() async {
  final path = await _channel.invokeMethod<String>('updatesDir');
  return Directory(path!);
}

/// Baixa o APK para a pasta de atualizações do app e devolve o caminho.
/// Se a mesma build já foi baixada inteira antes, usa o arquivo que existe.
Future<String> downloadApk(Uri uri, String fileName) async {
  final dir = await _updatesDir();
  final target = File('${dir.path}/$fileName');
  if (await target.exists() && await target.length() > 0) return target.path;

  final part = File('${target.path}.part');
  final client = http.Client();
  try {
    final res = await client
        .send(http.Request('GET', uri))
        .timeout(const Duration(seconds: 30));
    if (res.statusCode != 200) {
      throw HttpException('HTTP ${res.statusCode}', uri: uri);
    }
    final sink = part.openWrite();
    var received = 0;
    try {
      await for (final chunk in res.stream.timeout(
        const Duration(seconds: 60),
      )) {
        received += chunk.length;
        sink.add(chunk);
      }
    } finally {
      await sink.close();
    }
    final expected = res.contentLength;
    if (received == 0 || (expected != null && expected != received)) {
      throw HttpException('Download incompleto', uri: uri);
    }
    // Só ganha o nome final quando está inteiro.
    await part.rename(target.path);
    return target.path;
  } catch (_) {
    if (await part.exists()) await part.delete();
    rethrow;
  } finally {
    client.close();
  }
}

/// Apaga APKs baixados antes, menos o da build [keepBuild].
Future<void> deleteOldApks({int? keepBuild}) async {
  final dir = await _updatesDir();
  if (!await dir.exists()) return;
  await for (final entity in dir.list()) {
    if (entity is! File) continue;
    final name = entity.uri.pathSegments.last;
    final build = buildFromApkFileName(name);
    final leftover = name.endsWith('.part');
    if (leftover || (build != null && build != keepBuild)) {
      await entity.delete();
    }
  }
}

Future<void> deleteApk(String path) async {
  final file = File(path);
  if (await file.exists()) await file.delete();
}

/// O usuário já liberou o Spendle para instalar apps?
Future<bool> canInstallUpdates() async =>
    await _channel.invokeMethod<bool>('canInstall') ?? false;

/// Abre a tela do Android para liberar o Spendle a instalar atualizações.
Future<void> openInstallPermission() =>
    _channel.invokeMethod<void>('openInstallPermission');

/// Entrega o APK ao instalador do Android. Devolve `null` quando a
/// instalação seguiu (o app fecha para atualizar, ou o Android mostra a tela
/// dele) e uma mensagem quando falhou.
Future<String?> installApk(String path) async {
  _listen();
  final pending = _pending = Completer<String?>();
  try {
    await _channel.invokeMethod<void>('install', {'path': path});
  } on PlatformException catch (e) {
    return e.message ?? 'Falha ao instalar';
  }
  return pending.future.timeout(
    const Duration(minutes: 2),
    onTimeout: () => null,
  );
}
