import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/models.dart';
import '../repositories/table_repository.dart';
import 'offline_sync.dart';
import 'remote_rows.dart';

/// Uma tabela que continua funcionando sem internet.
///
/// Abre na hora com a última cópia salva no aparelho e se atualiza quando o
/// servidor responde. Sem conexão, as alterações vão para a fila do
/// [OfflineSync] e aparecem nas telas como se já estivessem salvas.
class OfflineTableRepository<T extends Entity> implements TableRepository<T> {
  OfflineTableRepository({
    required this.remote,
    required this.sync,
    required this.fromMap,
    this.reconnectDelays = const [
      Duration(seconds: 2),
      Duration(seconds: 5),
      Duration(seconds: 10),
      Duration(seconds: 30),
    ],
  }) {
    sync.register(remote);
  }

  final RemoteRows remote;
  final OfflineSync sync;
  final T Function(Map<String, dynamic>) fromMap;

  /// Espera entre as tentativas de voltar a ouvir o servidor sem conexão.
  final List<Duration> reconnectDelays;

  String get table => remote.table;

  @override
  Stream<List<T>> watchAll() {
    late final StreamController<List<T>> c;
    StreamSubscription<List<Map<String, dynamic>>>? local;
    StreamSubscription<List<Map<String, dynamic>>>? server;
    Timer? retry;
    var attempt = 0;

    void connect() {
      retry = null;
      if (c.isClosed) return;
      server = remote.watchRows().listen(
        (rows) {
          attempt = 0;
          sync.setServerRows(table, rows);
        },
        onError: (Object error, StackTrace stack) async {
          if (!isOfflineError(error)) {
            // Tabela que não existe, permissão... seguem como antes.
            c.addError(error, stack);
            return;
          }
          sync.reportOffline();
          await sync.ready;
          // Sem nada salvo no aparelho, a tela mostra "Tentar de novo".
          if (!sync.hasData(table) && !c.isClosed) c.addError(error, stack);
          final old = server;
          server = null;
          unawaited(old?.cancel());
          if (retry == null && !c.isClosed) {
            final delay =
                reconnectDelays[attempt
                    .clamp(0, reconnectDelays.length - 1)
                    .toInt()];
            attempt++;
            retry = Timer(delay, connect);
          }
        },
      );
    }

    c = StreamController<List<T>>(
      onListen: () {
        local = sync.watchView(table).listen((rows) => c.add(_parse(rows)));
        connect();
      },
      onCancel: () async {
        retry?.cancel();
        await local?.cancel();
        await server?.cancel();
      },
    );
    return c.stream;
  }

  List<T> _parse(List<Map<String, dynamic>> rows) {
    final out = <T>[];
    for (final r in rows) {
      try {
        out.add(fromMap(r));
      } catch (e) {
        debugPrint('Spendle: linha de $table ignorada: $e');
      }
    }
    return out;
  }

  @override
  Future<void> upsert(T entity) =>
      sync.write(table, WriteKind.upsert, entity.id, entity.toMap());

  @override
  Future<void> update(T entity) =>
      sync.write(table, WriteKind.update, entity.id, entity.toMap());

  @override
  Future<void> delete(String id) =>
      sync.write(table, WriteKind.delete, id, null);
}
