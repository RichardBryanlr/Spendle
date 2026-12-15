import 'dart:async';

import 'package:http/http.dart' show ClientException;
import 'package:supabase_flutter/supabase_flutter.dart';

/// Tipo de alteração guardada na fila.
enum WriteKind { upsert, update, delete }

/// Uma alteração feita sem internet, esperando para subir.
///
/// [baseUpdatedAt] é o `updated_at` da linha como este aparelho a viu quando
/// a pessoa mexeu nela (null numa linha nova). Na hora de enviar, a alteração
/// só vale se a linha no servidor ainda for essa: se alguém da casa mudou a
/// linha depois, a versão dessa pessoa fica.
class PendingWrite {
  const PendingWrite({
    required this.seq,
    required this.table,
    required this.rowId,
    required this.kind,
    this.row,
    this.baseUpdatedAt,
    required this.createdAt,
  });

  factory PendingWrite.fromJson(Map<String, dynamic> j) => PendingWrite(
    seq: (j['seq'] as num).toInt(),
    table: j['table'] as String,
    rowId: j['row_id'] as String,
    kind: WriteKind.values.byName(j['kind'] as String),
    row: (j['row'] as Map?)?.cast<String, dynamic>(),
    baseUpdatedAt: j['base'] as String?,
    createdAt: DateTime.parse(j['at'] as String),
  );

  final int seq;
  final String table;
  final String rowId;
  final WriteKind kind;

  /// A linha inteira (null quando é para apagar).
  final Map<String, dynamic>? row;
  final String? baseUpdatedAt;
  final DateTime createdAt;

  PendingWrite withBase(String? base) => PendingWrite(
    seq: seq,
    table: table,
    rowId: rowId,
    kind: kind,
    row: row,
    baseUpdatedAt: base,
    createdAt: createdAt,
  );

  Map<String, dynamic> toJson() => {
    'seq': seq,
    'table': table,
    'row_id': rowId,
    'kind': kind.name,
    'row': row,
    'base': baseUpdatedAt,
    'at': createdAt.toIso8601String(),
  };
}

/// O que aconteceu ao enviar uma [PendingWrite].
enum WriteOutcome {
  /// Gravou. [RemoteWriteResult.row] é a linha como ficou no servidor (null
  /// quando foi apagada).
  applied,

  /// Outra pessoa mudou a linha depois que este aparelho a viu: nada foi
  /// gravado e [RemoteWriteResult.row] é a versão do servidor.
  conflict,

  /// A linha não existe mais no servidor (outra pessoa apagou).
  gone,
}

class RemoteWriteResult {
  const RemoteWriteResult(this.outcome, [this.row]);

  final WriteOutcome outcome;
  final Map<String, dynamic>? row;
}

/// Uma tabela do servidor vista como linhas cruas (mapas), que é o que o modo
/// offline guarda no aparelho.
abstract class RemoteRows {
  String get table;
  String get primaryKey;

  /// A tabela inteira, de novo a cada mudança (Realtime).
  Stream<List<Map<String, dynamic>>> watchRows();

  /// Envia uma alteração. Com [PendingWrite.baseUpdatedAt], só grava se a
  /// linha do servidor ainda tiver esse `updated_at`. Erros (sem internet,
  /// servidor recusou) saem como exceção.
  Future<RemoteWriteResult> apply(PendingWrite write);
}

/// true quando o erro é falta de conexão (e não o servidor recusando algo).
/// Nesses casos o modo offline guarda a alteração e mostra os dados salvos.
bool isOfflineError(Object error) {
  if (error is ClientException ||
      error is TimeoutException ||
      error is RealtimeSubscribeException ||
      error is AuthRetryableFetchException) {
    return true;
  }
  // SocketException e HttpException são de dart:io, que não existe na web;
  // por isso o tipo é conferido pelo nome.
  final type = error.runtimeType.toString();
  if (type == 'SocketException' ||
      type == 'HttpException' ||
      type == 'WebSocketChannelException') {
    return true;
  }
  if (error is PostgrestException) {
    // O postgrest às vezes embrulha a falha de rede numa PostgrestException
    // sem código.
    final text = '${error.message} ${error.details}'.toLowerCase();
    return error.code == null &&
        (text.contains('socketexception') ||
            text.contains('failed host lookup') ||
            text.contains('connection') ||
            text.contains('xmlhttprequest') ||
            text.contains('failed to fetch'));
  }
  return false;
}
