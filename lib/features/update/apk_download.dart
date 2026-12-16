import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;
import 'package:http/http.dart' as http;

import 'update_info.dart';

/// Baixa [uri] para [target], continuando de onde parou.
///
/// O arquivo vai sendo gravado em `<target>.part`. Se o app fechar no meio
/// (ou a internet cair), a próxima tentativa pede só o que falta (cabeçalho
/// `Range`), em vez de começar os ~36 MB do zero. Só quando está inteiro ele
/// ganha o nome final. [onProgress] recebe bytes recebidos e o total (quando
/// o servidor informa).
Future<File> downloadResumable(
  Uri uri,
  File target, {
  http.Client? client,
  void Function(int received, int? total)? onProgress,
  Duration stallTimeout = const Duration(seconds: 60),
}) async {
  if (await target.exists() && await target.length() > 0) return target;
  final part = File('${target.path}.part');
  final own = client == null;
  final http.Client c = client ?? http.Client();
  try {
    var have = await part.exists() ? await part.length() : 0;
    final request = http.Request('GET', uri);
    if (have > 0) request.headers['Range'] = 'bytes=$have-';
    final res = await c.send(request).timeout(const Duration(seconds: 30));

    int? total;
    if (res.statusCode == 206 && have > 0) {
      // O servidor continuou de onde parou.
      final range = res.headers['content-range'];
      final size = range == null ? null : int.tryParse(range.split('/').last);
      total =
          size ??
          (res.contentLength == null ? null : have + res.contentLength!);
    } else if (res.statusCode == 200) {
      // Começa do zero (o servidor não aceita continuar, ou não havia nada).
      have = 0;
      total = res.contentLength;
    } else if (res.statusCode == 416 && have > 0) {
      // O pedaço guardado já é maior que o arquivo: descarta e tenta de novo.
      await part.delete();
      throw HttpException('Download recomeçado', uri: uri);
    } else {
      throw HttpException('HTTP ${res.statusCode}', uri: uri);
    }

    final sink = part.openWrite(
      mode: have > 0 ? FileMode.writeOnlyAppend : FileMode.writeOnly,
    );
    var received = have;
    onProgress?.call(received, total);
    try {
      await for (final chunk in res.stream.timeout(stallTimeout)) {
        received += chunk.length;
        sink.add(chunk);
        onProgress?.call(received, total);
      }
    } finally {
      await sink.close();
    }
    if (received == 0 || (total != null && total != received)) {
      throw HttpException('Download incompleto', uri: uri);
    }
    return await part.rename(target.path);
  } finally {
    if (own) c.close();
  }
}

/// SHA-256 do arquivo, em hexadecimal minúsculo, lendo aos pedaços.
Future<String> sha256OfFile(File file) async =>
    (await crypto.sha256.bind(file.openRead()).first).toString();

/// Confere [file] com [expected]. Se não bater, apaga o arquivo (para o
/// próximo download começar do zero) e lança [ApkChecksumException]. Sem
/// [expected] não há o que conferir.
Future<void> verifyApk(File file, String? expected) async {
  if (expected == null) return;
  if (await sha256OfFile(file) == expected) return;
  if (await file.exists()) await file.delete();
  throw const ApkChecksumException();
}
