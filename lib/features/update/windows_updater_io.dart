import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../../core/i18n.dart';
import '../../ui/platform/desktop_window.dart';
import 'apk_download.dart';
import 'update_info.dart';

/// Atualização do app do Windows, sem instalador.
///
/// O app publicado é uma pasta (o `spendle-windows.zip` da Release) que a
/// pessoa colocou onde quis. Para trocar de versão:
///
/// 1. Em segundo plano, o app baixa o .zip da versão nova para a pasta de
///    dados dele (`%APPDATA%\...\updates`), confere a impressão digital
///    (SHA-256 publicada ao lado do .zip) e descompacta lá.
/// 2. Ao atualizar, copia a versão nova para uma pasta ao lado da atual
///    (`Spendle.nova`) e abre o `spendle.exe` da versão nova, que fica na
///    pasta de dados, com [updateHelperFlag]. Aí a janela fecha.
/// 3. Esse segundo Spendle não abre janela: espera o primeiro fechar (o
///    Windows não deixa renomear a pasta de um programa aberto), troca as
///    pastas com dois "renomear" (`Spendle` vira `Spendle.antiga` e
///    `Spendle.nova` vira `Spendle`) e abre o Spendle de novo.
/// 4. A versão nova, ao abrir, apaga a pasta antiga e o que sobrou do
///    download.
///
/// Se algo falhar antes da troca, nada na pasta do app mudou. Se o segundo
/// "renomear" falhar, a pasta antiga volta para o lugar. Os dados do app
/// (conta, cópia offline, ajustes) ficam na pasta de dados do Windows, fora
/// da pasta do programa, e não são tocados.
///
/// Os arquivos baixados pelo próprio app não ganham a marca "veio da
/// internet" que o navegador põe, por isso o SmartScreen não pergunta nada
/// ao abrir a versão nova.

/// Argumento que faz o Spendle trocar as pastas em vez de abrir a janela.
///
/// Quem abre o ajudante é a versão de antes, e o ajudante é a versão nova:
/// este nome e a ordem dos argumentos (veja [parseHelperArgs]) não podem
/// mudar de uma versão para outra.
const updateHelperFlag = '--spendle-atualizar';

const windowsExeName = 'spendle.exe';

/// Marca gravada quando a versão baixada está inteira e conferida.
const _readyMarker = 'pronta';

/// Resultado da troca, gravado pelo ajudante para a próxima abertura.
const _resultFile = 'resultado-troca.json';

String _join(String a, String b) => '$a${Platform.pathSeparator}$b';

/// Nome do arquivo ou pasta (o último pedaço do caminho).
String _nameOf(FileSystemEntity entity) =>
    entity.path.split(RegExp(r'[\\/]')).lastWhere((s) => s.isNotEmpty);

/// Pasta das atualizações (e das anotações do atualizador) no Windows.
Future<Directory> windowsUpdatesDir() async =>
    Directory(_join((await getApplicationSupportDirectory()).path, 'updates'));

/// A pasta onde o Spendle que está aberto mora.
Directory installedAppDir() => File(Platform.resolvedExecutable).parent;

Directory _buildDir(Directory updates, int build) =>
    Directory(_join(updates.path, 'windows-$build'));

/// Pasta do app da versão [build] já baixada, descompactada e conferida,
/// ou null.
Future<String?> stagedWindowsApp(int build, {Directory? updates}) async {
  final dir = _buildDir(updates ?? await windowsUpdatesDir(), build);
  if (!await File(_join(dir.path, _readyMarker)).exists()) return null;
  final app = await _findApp(dir);
  return app?.path;
}

/// Baixa o .zip da versão [build], confere com [sha256] e descompacta.
/// Devolve a pasta do app pronta para a troca. Continua um download
/// interrompido. Um .zip diferente do publicado é apagado e lança
/// [ApkChecksumException].
Future<String> downloadWindowsUpdate(
  Uri zip,
  int build, {
  required String sha256,
  void Function(int received, int? total)? onProgress,
  Directory? updates,
  http.Client? client,
}) async {
  final root = updates ?? await windowsUpdatesDir();
  await root.create(recursive: true);
  final file = await downloadResumable(
    zip,
    File(_join(root.path, 'spendle-windows-$build.zip')),
    client: client,
    onProgress: onProgress,
  );
  await verifyApk(file, sha256);
  final dir = _buildDir(root, build);
  if (await dir.exists()) await dir.delete(recursive: true);
  try {
    await extractZipSafely(file, dir);
  } on FormatException {
    // O arquivo bateu com a impressão digital e mesmo assim não abre: não
    // adianta baixar o mesmo de novo.
    await file.delete();
    rethrow;
  }
  final app = await _findApp(dir);
  if (app == null) {
    await dir.delete(recursive: true);
    await file.delete();
    throw const FormatException('o .zip não tem o spendle.exe');
  }
  await File(_join(dir.path, _readyMarker)).writeAsString('$build');
  await file.delete();
  return app.path;
}

/// O app dentro do .zip fica numa pasta `Spendle`; aceita também os
/// arquivos soltos. Confere que estão lá o executável, a biblioteca do
/// Flutter e a pasta `data`.
Future<Directory?> _findApp(Directory dir) async {
  for (final candidate in [Directory(_join(dir.path, 'Spendle')), dir]) {
    if (await isCompleteWindowsApp(candidate)) return candidate;
  }
  return null;
}

@visibleForTesting
Future<bool> isCompleteWindowsApp(Directory dir) async =>
    await File(_join(dir.path, windowsExeName)).exists() &&
    await File(_join(dir.path, 'flutter_windows.dll')).exists() &&
    await Directory(_join(dir.path, 'data')).exists();

/// Descompacta [zip] em [target], recusando nomes que sairiam da pasta
/// (`..`, caminho absoluto, letra de unidade) e atalhos (symlinks).
@visibleForTesting
Future<void> extractZipSafely(File zip, Directory target) async {
  final input = InputFileStream(zip.path);
  try {
    final archive = ZipDecoder().decodeStream(input);
    await target.create(recursive: true);
    for (final entry in archive) {
      final parts = safeZipEntryParts(entry.name);
      if (parts == null) {
        throw FormatException('caminho inválido no .zip: ${entry.name}');
      }
      if (parts.isEmpty) continue;
      if (entry.isSymbolicLink) {
        throw FormatException('atalho no .zip: ${entry.name}');
      }
      final path = parts.fold(target.path, _join);
      if (!entry.isFile) {
        await Directory(path).create(recursive: true);
        continue;
      }
      await File(path).parent.create(recursive: true);
      final out = OutputFileStream(path);
      try {
        entry.writeContent(out);
      } finally {
        await out.close();
      }
    }
  } on FormatException {
    rethrow;
  } on Exception catch (e) {
    throw FormatException('o .zip não abriu ($e)');
  } finally {
    await input.close();
  }
}

/// Partes do caminho de um item do .zip, ou null quando ele sairia da
/// pasta de destino.
@visibleForTesting
List<String>? safeZipEntryParts(String name) {
  final normalized = name.replaceAll(r'\', '/');
  if (normalized.startsWith('/') || normalized.contains(':')) return null;
  final parts = <String>[];
  for (final part in normalized.split('/')) {
    if (part.isEmpty || part == '.') continue;
    if (part == '..') return null;
    parts.add(part);
  }
  return parts;
}

/// Apaga downloads e versões descompactadas, menos a da build [keepBuild].
/// A pasta de uma build cujo programa ainda está aberto (o ajudante
/// terminando) fica para a próxima vez.
Future<void> deleteOldWindowsUpdates({
  int? keepBuild,
  Directory? updates,
}) async {
  final root = updates ?? await windowsUpdatesDir();
  if (!await root.exists()) return;
  final pattern = RegExp(
    r'^(?:windows-|spendle-windows-)(\d+)(?:\.zip(?:\.part)?)?$',
  );
  await for (final entity in root.list()) {
    final name = _nameOf(entity);
    final match = pattern.firstMatch(name);
    if (match == null) continue;
    final build = int.parse(match.group(1)!);
    if (build == keepBuild) continue;
    try {
      await entity.delete(recursive: true);
    } on FileSystemException {
      // Em uso; sai na próxima.
    }
  }
}

/// Por que este Spendle não consegue se trocar sozinho, ou null quando
/// consegue. Precisa poder criar pastas ao lado da pasta do app.
Future<String?> windowsReplaceProblem({
  Directory? install,
  Directory? updates,
}) async {
  final dir = install ?? installedAppDir();
  final root = updates ?? await windowsUpdatesDir();
  if (dir.parent.path == dir.path) {
    return tr(
      'O Spendle está na raiz do disco e não consegue se trocar sozinho. Coloque a pasta dele dentro de outra pasta.',
    );
  }
  if (_isInside(dir.path, root.path)) {
    return tr(
      'Este Spendle está aberto da pasta de atualizações. Abra o Spendle pela pasta de sempre.',
    );
  }
  if (!await File(_join(dir.path, windowsExeName)).exists()) {
    return tr(
      'O programa não se chama spendle.exe, então o Spendle não consegue se trocar sozinho.',
    );
  }
  final probe = Directory('${dir.path}.teste-$pid');
  try {
    await probe.create();
    await probe.delete();
  } on FileSystemException {
    return tr(
      'O Windows não deixa o Spendle mexer na pasta onde ele está. Mova a pasta do Spendle para Documentos ou para a Área de Trabalho, ou baixe a versão nova pelo navegador.',
    );
  }
  return null;
}

bool _isInside(String path, String folder) {
  final p = path.toLowerCase().replaceAll(r'\', '/');
  final f = folder.toLowerCase().replaceAll(r'\', '/');
  return p == f || p.startsWith(f.endsWith('/') ? f : '$f/');
}

/// Pasta com a versão nova, ao lado da atual, antes da troca.
Directory nextDirFor(Directory install) => Directory('${install.path}.nova');

/// Pasta antiga, guardada até a versão nova abrir.
Directory backupDirFor(Directory install) =>
    Directory('${install.path}.antiga');

/// Copia a versão nova [staged] para ao lado da pasta atual, abre o
/// ajudante e fecha esta janela. Devolve a explicação quando não deu (e
/// nada na pasta do app mudou).
Future<String?> applyWindowsUpdate(String staged, int build) async {
  final install = installedAppDir();
  final next = nextDirFor(install);
  final updates = await windowsUpdatesDir();
  try {
    await prepareNextDir(Directory(staged), install, next);
    await Process.start(
      _join(staged, windowsExeName),
      [
        updateHelperFlag,
        install.path,
        next.path,
        _join(updates.path, _resultFile),
        '$build',
      ],
      mode: ProcessStartMode.detached,
      workingDirectory: staged,
    );
  } catch (e) {
    try {
      if (await next.exists()) await next.delete(recursive: true);
    } catch (_) {}
    return tr(
      'Não deu para preparar a versão nova ({0}). Toque em Atualizar agora para tentar de novo.',
      [e],
    );
  }
  // Fecha como o X da janela. Se em alguns segundos ainda estiver aberto,
  // sai de vez, para o ajudante conseguir trocar a pasta.
  closeDesktopWindow();
  Timer(const Duration(seconds: 8), () => exit(0));
  return null;
}

/// Monta a pasta [next] com a versão nova e leva junto o que a pessoa
/// tenha guardado na pasta do app e não faz parte do Spendle (para nada
/// sumir com a troca).
@visibleForTesting
Future<void> prepareNextDir(
  Directory staged,
  Directory install,
  Directory next,
) async {
  if (await next.exists()) await next.delete(recursive: true);
  await copyDirectory(staged, next);
  await for (final entity in install.list()) {
    final name = _nameOf(entity);
    final target = _join(next.path, name);
    if (await FileSystemEntity.type(target) != FileSystemEntityType.notFound) {
      continue;
    }
    if (entity is File) {
      await entity.copy(target);
    } else if (entity is Directory) {
      await copyDirectory(entity, Directory(target));
    }
  }
  if (!await isCompleteWindowsApp(next)) {
    throw const FileSystemException('a cópia da versão nova ficou incompleta');
  }
}

@visibleForTesting
Future<void> copyDirectory(Directory from, Directory to) async {
  await to.create(recursive: true);
  await for (final entity in from.list(followLinks: false)) {
    final name = _nameOf(entity);
    final target = _join(to.path, name);
    if (entity is Directory) {
      await copyDirectory(entity, Directory(target));
    } else if (entity is File) {
      await entity.copy(target);
    }
  }
}

enum SwapResult {
  /// Versão nova no lugar.
  ok,

  /// A pasta do app continuou em uso (o Spendle antigo não fechou, ou outro
  /// programa estava com ela aberta). Nada mudou.
  busy,

  /// A versão nova não entrou no lugar e a antiga voltou. Nada mudou.
  rolledBack,

  /// Nem a nova entrou nem a antiga voltou: a antiga está em
  /// `<pasta>.antiga`.
  broken,
}

/// Troca a pasta [install] pela [next], guardando a antiga em [backup].
/// Espera até [wait] o Spendle antigo fechar.
@visibleForTesting
Future<SwapResult> swapFolders(
  Directory install,
  Directory next,
  Directory backup, {
  Duration wait = const Duration(seconds: 90),
  Duration step = const Duration(milliseconds: 500),
  Duration settle = const Duration(seconds: 15),
  Future<void> Function(Directory from, String to)? rename,
}) async {
  final move = rename ?? (from, to) => from.rename(to);
  Future<bool> tryFor(Duration limit, Directory from, String to) async {
    final until = DateTime.now().add(limit);
    while (true) {
      try {
        await move(from, to);
        return true;
      } on FileSystemException {
        if (DateTime.now().isAfter(until)) return false;
        await Future<void>.delayed(step);
      }
    }
  }

  if (await backup.exists()) {
    try {
      await backup.delete(recursive: true);
    } on FileSystemException {
      return SwapResult.busy;
    }
  }
  // Enquanto o Spendle antigo está aberto, o Windows não deixa renomear a
  // pasta dele: tentar de novo é o jeito de esperar ele fechar.
  if (!await tryFor(wait, install, backup.path)) return SwapResult.busy;
  // Um antivírus olhando os arquivos novos pode segurar a pasta por um
  // instante.
  if (await tryFor(settle, next, install.path)) {
    return SwapResult.ok;
  }
  if (await tryFor(settle, backup, install.path)) {
    return SwapResult.rolledBack;
  }
  return SwapResult.broken;
}

/// Argumentos do ajudante, ou null quando este Spendle foi aberto normal.
@visibleForTesting
({String install, String next, String result, int build})? parseHelperArgs(
  List<String> args,
) {
  if (args.length != 5 || args[0] != updateHelperFlag) return null;
  final build = int.tryParse(args[4]);
  if (build == null) return null;
  return (install: args[1], next: args[2], result: args[3], build: build);
}

/// Chamado no começo do `main`. Aberto como ajudante, troca as pastas,
/// abre o Spendle e encerra este processo (não volta). Aberto normal, não
/// faz nada.
Future<void> runUpdateHelperIfAsked(List<String> args) async {
  final job = parseHelperArgs(args);
  if (job == null) return;
  final install = Directory(job.install);
  final backup = backupDirFor(install);
  SwapResult result;
  try {
    result = await swapFolders(install, Directory(job.next), backup);
  } catch (_) {
    result = SwapResult.rolledBack;
  }
  try {
    await File(job.result)
        .writeAsString(jsonEncode({'result': result.name, 'build': job.build}));
  } catch (_) {}
  if (result != SwapResult.ok) {
    try {
      final next = Directory(job.next);
      if (await next.exists()) await next.delete(recursive: true);
    } catch (_) {}
  }
  final open = result == SwapResult.broken ? backup : install;
  try {
    await Process.start(
      _join(open.path, windowsExeName),
      const [],
      mode: ProcessStartMode.detached,
      workingDirectory: open.path,
    );
  } catch (_) {}
  exit(0);
}

/// Na abertura depois de uma troca: lê o resultado que o ajudante deixou,
/// apaga a pasta antiga e os arquivos baixados. Devolve a explicação de um
/// problema, para Ajustes > Atualizações, ou null.
Future<String?> finishWindowsUpdate({
  Directory? install,
  Directory? updates,
}) async {
  final dir = install ?? installedAppDir();
  final root = updates ?? await windowsUpdatesDir();
  final file = File(_join(root.path, _resultFile));
  String? message;
  if (await file.exists()) {
    try {
      final map = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      message = swapResultMessage(
        SwapResult.values.asNameMap()[map['result']],
        // Quando a troca parou no meio, quem abriu foi a versão de antes,
        // da pasta guardada.
        backup: dir.path,
      );
    } catch (_) {}
    try {
      await file.delete();
    } catch (_) {}
  }
  // Sobras de uma troca: nunca a pasta de onde este Spendle está aberto.
  for (final leftover in [backupDirFor(dir), nextDirFor(dir)]) {
    if (_isInside(dir.path, leftover.path)) continue;
    try {
      if (await leftover.exists()) await leftover.delete(recursive: true);
    } catch (_) {}
  }
  return message;
}

@visibleForTesting
String? swapResultMessage(SwapResult? result, {required String backup}) =>
    switch (result) {
      SwapResult.busy => tr(
        'O Spendle não conseguiu trocar a pasta dele: outro programa estava usando a pasta. Feche janelas abertas nela e toque em Atualizar agora.',
      ),
      SwapResult.rolledBack => tr(
        'O Windows não deixou colocar a versão nova no lugar, e a versão de antes continuou. Toque em Atualizar agora para tentar de novo.',
      ),
      SwapResult.broken => tr(
        'A troca parou no meio e este Spendle abriu da pasta {0}. Renomeie a pasta de volta, ou baixe a versão nova pelo navegador.',
        [backup],
      ),
      _ => null,
    };
