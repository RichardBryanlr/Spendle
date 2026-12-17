import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import 'apk_download.dart';
import 'install_failure.dart';
import 'update_info.dart';
import 'windows_updater_io.dart' show windowsUpdatesDir;

/// Canal com android/app/src/main/kotlin/.../UpdateInstaller.kt.
const _channel = MethodChannel('spendle/updater');

/// Resultado da instalação em andamento, avisado pelo código nativo.
Completer<InstallFailure?>? _pending;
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
      pending.complete(
        InstallFailure(
          (args['message'] as String?) ?? 'Falha ao instalar',
          code: (args['code'] as num?)?.toInt(),
        ),
      );
    } else {
      // success: o app é fechado pelo Android logo em seguida.
      // pending_user_action: o Android mostra a tela de confirmação dele.
      pending.complete(null);
    }
  });
}

Future<Directory> _updatesDir() async {
  // No Windows não há o código nativo do Android: as anotações ficam junto
  // dos downloads da versão nova.
  if (Platform.isWindows) {
    final dir = await windowsUpdatesDir();
    await dir.create(recursive: true);
    return dir;
  }
  final path = await _channel.invokeMethod<String>('updatesDir');
  return Directory(path!);
}

/// Baixa o APK para a pasta de atualizações do app e devolve o caminho.
/// Continua um download interrompido e reaproveita um APK já baixado.
/// Com [sha256], confere o arquivo e descarta um APK diferente do publicado
/// ([ApkChecksumException]).
Future<String> downloadApk(
  Uri uri,
  String fileName, {
  void Function(int received, int? total)? onProgress,
  String? sha256,
}) async {
  final dir = await _updatesDir();
  final file = await downloadResumable(
    uri,
    File('${dir.path}/$fileName'),
    onProgress: onProgress,
  );
  await verifyApk(file, sha256);
  return file.path;
}

/// Caminho do APK já baixado inteiro da build [build], ou null. Um APK
/// guardado que não bate com [sha256] é apagado e conta como não baixado.
Future<String?> downloadedApk(int build, {String? sha256}) async {
  final dir = await _updatesDir();
  final file = File('${dir.path}/${apkFileName(build)}');
  if (!await file.exists() || await file.length() == 0) return null;
  try {
    await verifyApk(file, sha256);
  } on ApkChecksumException {
    return null;
  }
  return file.path;
}

/// Pequeno arquivo de anotações do atualizador (última verificação, último
/// erro, se a instalação automática já foi tentada), para sobreviver ao app
/// fechar.
Future<String?> readUpdaterNotes() async {
  try {
    final file = File('${(await _updatesDir()).path}/notes.json');
    return await file.exists() ? await file.readAsString() : null;
  } catch (_) {
    return null;
  }
}

Future<void> writeUpdaterNotes(String json) async {
  try {
    await File('${(await _updatesDir()).path}/notes.json').writeAsString(json);
  } catch (_) {}
}

/// Apaga APKs baixados antes, menos o da build [keepBuild].
Future<void> deleteOldApks({int? keepBuild}) async {
  final dir = await _updatesDir();
  if (!await dir.exists()) return;
  await for (final entity in dir.list()) {
    if (entity is! File) continue;
    final name = entity.uri.pathSegments.last;
    // Um download pela metade da build atual fica, para continuar dele.
    final build = buildFromApkFileName(
      name.replaceFirst(RegExp(r'\.part$'), ''),
    );
    if (build != null && build != keepBuild) {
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
/// dele) e o motivo quando falhou.
Future<InstallFailure?> installApk(String path) async {
  _listen();
  final pending = _pending = Completer<InstallFailure?>();
  try {
    await _channel.invokeMethod<void>('install', {'path': path});
  } on PlatformException catch (e) {
    return InstallFailure(e.message ?? 'Falha ao instalar');
  }
  return pending.future.timeout(
    const Duration(minutes: 2),
    onTimeout: () => null,
  );
}
