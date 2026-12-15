import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'offline_store.dart';
import 'remote_rows.dart';

/// Por que uma alteração feita sem internet não ficou como a pessoa deixou.
enum SyncNoticeKind {
  /// Outra pessoa mudou a linha depois; a versão dela ficou.
  keptTheirs,

  /// A pessoa apagou, mas outra pessoa mudou a linha depois; a linha ficou.
  notDeleted,

  /// Outra pessoa apagou a linha; a mudança feita offline não tinha onde
  /// ficar.
  deletedElsewhere,

  /// O servidor recusou (permissão, item repetido...).
  rejected,
}

class SyncNotice {
  const SyncNotice({
    required this.kind,
    required this.table,
    required this.label,
    required this.at,
    this.error,
  });

  final SyncNoticeKind kind;
  final String table;

  /// Nome do item (null quando a linha não tem nome).
  final String? label;
  final DateTime at;
  final Object? error;
}

/// O coração do modo offline.
///
/// * Guarda neste aparelho a última cópia de cada tabela que chegou do
///   servidor, para o app abrir e mostrar os dados sem internet.
/// * Guarda numa fila o que a pessoa criou, mudou ou apagou sem internet, e
///   mostra isso na hora nas telas (como se já tivesse sido salvo).
/// * Quando a conexão volta, envia a fila na ordem em que foi feita.
///
/// **Regra de conflito** (os dados de uma casa são de várias pessoas): cada
/// alteração da fila lembra o `updated_at` que a linha tinha quando a pessoa
/// mexeu nela. Se, ao enviar, a linha no servidor já tiver mudado (alguém
/// da casa editou depois), a versão do servidor fica e a pessoa é avisada.
/// Se ninguém mexeu, a alteração offline vale (a última escrita ganha).
/// Linhas novas criadas offline sempre sobem.
class OfflineSync extends ChangeNotifier {
  OfflineSync({
    required this.store,
    this.writeTimeout = const Duration(seconds: 10),
    this.retryDelays = const [
      Duration(seconds: 5),
      Duration(seconds: 15),
      Duration(seconds: 30),
      Duration(seconds: 60),
    ],
    this.saveDelay = const Duration(milliseconds: 400),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now {
    ready = _load();
  }

  final OfflineStore store;

  /// Quanto esperar uma gravação antes de dar a internet como fora.
  final Duration writeTimeout;

  /// Intervalos entre as tentativas de enviar a fila sem conexão.
  final List<Duration> retryDelays;

  /// Espera antes de gravar a cópia de uma tabela no aparelho (junta várias
  /// mudanças seguidas numa gravação só).
  final Duration saveDelay;
  final DateTime Function() _clock;

  static const _queueKey = 'queue';
  static const _rowsPrefix = 'rows.';
  static const _syncedKey = 'synced_at';
  static const _maxNotices = 5;

  late final Future<void> ready;
  bool _loaded = false;

  final Map<String, RemoteRows> _remotes = {};
  final Map<String, LinkedHashMap<String, Map<String, dynamic>>> _server = {};
  final List<PendingWrite> _queue = [];
  final List<SyncNotice> _notices = [];
  final Map<String, Set<void Function()>> _watchers = {};
  final Map<String, Timer> _saveTimers = {};
  Future<void> _saving = Future.value();
  Timer? _retryTimer;
  int _retryAttempt = 0;
  int _seq = 0;
  bool _online = true;
  bool _flushing = false;
  bool _disposed = false;
  DateTime? _syncedAt;

  // -------------------------------------------------------------------------
  // Estado para as telas
  // -------------------------------------------------------------------------

  /// false depois que o servidor não respondeu por falta de conexão; volta a
  /// true quando os dados chegam de novo.
  bool get online => _online;

  /// Alterações esperando para subir.
  int get pendingCount => _queue.length;

  /// true enquanto envia a fila.
  bool get syncing => _flushing;

  /// Quando os dados chegaram do servidor pela última vez.
  DateTime? get syncedAt => _syncedAt;

  /// Avisos de alterações offline que não ficaram como a pessoa deixou.
  List<SyncNotice> get notices => List.unmodifiable(_notices);

  /// Ids das linhas de [table] com alteração esperando para subir.
  Set<String> pendingIds(String table) => {
    for (final w in _queue)
      if (w.table == table) w.rowId,
  };

  bool isPending(String table, String id) =>
      _queue.any((w) => w.table == table && w.rowId == id);

  /// true quando [table] já tem dados (salvos no aparelho ou do servidor).
  bool hasData(String table) => _server.containsKey(table);

  void dismissNotice(SyncNotice notice) {
    if (_notices.remove(notice)) _notify();
  }

  void dismissAllNotices() {
    if (_notices.isEmpty) return;
    _notices.clear();
    _notify();
  }

  // -------------------------------------------------------------------------
  // Tabelas
  // -------------------------------------------------------------------------

  void register(RemoteRows remote) => _remotes[remote.table] = remote;

  /// Linhas de [table] como as telas devem ver: a última cópia do servidor
  /// com a fila aplicada por cima.
  List<Map<String, dynamic>> view(String table) {
    final out = LinkedHashMap<String, Map<String, dynamic>>.of(
      _server[table] ?? const {},
    );
    for (final w in _queue) {
      if (w.table != table) continue;
      if (w.kind == WriteKind.delete) {
        out.remove(w.rowId);
      } else {
        out[w.rowId] = {...?out[w.rowId], ...?w.row};
      }
    }
    return out.values.toList();
  }

  /// [view] de novo a cada mudança. Só emite depois que a tabela tem dados.
  Stream<List<Map<String, dynamic>>> watchView(String table) {
    late final StreamController<List<Map<String, dynamic>>> c;
    void push() {
      if (_loaded && !c.isClosed && hasData(table)) c.add(view(table));
    }

    c = StreamController(
      onListen: () {
        _watchers.putIfAbsent(table, () => {}).add(push);
        ready.then((_) => push());
      },
      onCancel: () => _watchers[table]?.remove(push),
    );
    return c.stream;
  }

  /// A tabela inteira chegou do servidor: vira a nova cópia salva.
  void setServerRows(String table, List<Map<String, dynamic>> rows) {
    final pk = _remotes[table]?.primaryKey ?? 'id';
    _server[table] = LinkedHashMap.of({for (final r in rows) '${r[pk]}': r});
    _syncedAt = _clock();
    _changed(table);
    _scheduleSave(table);
    reportOnline();
  }

  String? _serverUpdatedAt(String table, String id) =>
      _server[table]?[id]?['updated_at']?.toString();

  // -------------------------------------------------------------------------
  // Gravações
  // -------------------------------------------------------------------------

  /// Cria, muda ou apaga uma linha.
  ///
  /// Com internet, grava direto no servidor (e um erro do servidor sai como
  /// exceção, como antes). Sem internet, guarda na fila, mostra na hora nas
  /// telas e envia quando a conexão voltar.
  Future<void> write(
    String table,
    WriteKind kind,
    String id,
    Map<String, dynamic>? row,
  ) async {
    await ready;
    final remote = _remotes[table];
    if (remote == null) throw StateError('Tabela não registrada: $table');
    final w = PendingWrite(
      seq: ++_seq,
      table: table,
      rowId: id,
      kind: kind,
      row: row,
      baseUpdatedAt: _serverUpdatedAt(table, id),
      createdAt: _clock(),
    );
    if (_online && _queue.isEmpty && !_flushing) {
      try {
        // Online, a última escrita ganha (como sempre foi): a pessoa está
        // vendo os dados ao vivo.
        final result = await remote
            .apply(w.withBase(null))
            .timeout(writeTimeout);
        _applyResult(w, result);
        return;
      } catch (e) {
        if (!isOfflineError(e)) rethrow;
        _setOffline();
      }
    }
    _enqueue(w);
    if (_online) unawaited(flush());
  }

  void _enqueue(PendingWrite w) {
    final sameRow = _queue.where(
      (q) => q.table == w.table && q.rowId == w.rowId,
    );
    final createdOffline =
        sameRow.isNotEmpty &&
        !(_server[w.table]?.containsKey(w.rowId) ?? false);
    if (w.kind == WriteKind.delete && createdOffline) {
      // Criada e apagada sem internet: o servidor nunca precisa saber.
      _queue.removeWhere((q) => q.table == w.table && q.rowId == w.rowId);
    } else {
      _queue.add(w);
    }
    _saveQueue();
    _changed(w.table);
    _notify();
    _scheduleRetry();
  }

  /// Envia a fila, na ordem em que foi feita. Para na primeira falta de
  /// conexão e tenta de novo depois.
  Future<void> flush() async {
    await ready;
    if (_flushing || _queue.isEmpty || _disposed) return;
    _flushing = true;
    _notify();
    try {
      while (_queue.isNotEmpty && !_disposed) {
        final w = _queue.first;
        final remote = _remotes[w.table];
        if (remote == null) {
          _queue.removeAt(0);
          continue;
        }
        final RemoteWriteResult result;
        try {
          result = await remote.apply(w).timeout(writeTimeout);
        } catch (e) {
          if (isOfflineError(e)) {
            _setOffline();
            return;
          }
          // O servidor recusou: sair da fila, para não travar o resto.
          debugPrint('Spendle: alteração offline recusada: $e');
          _queue.removeAt(0);
          _notice(SyncNoticeKind.rejected, w, error: e);
          _saveQueue();
          _changed(w.table);
          continue;
        }
        _retryAttempt = 0;
        if (!_online) {
          _online = true;
          _notify();
        }
        _queue.removeAt(0);
        _applyResult(w, result);
        _saveQueue();
      }
    } finally {
      _flushing = false;
      _notify();
    }
  }

  void _applyResult(PendingWrite w, RemoteWriteResult result) {
    var outcome = result.outcome;
    if (outcome == WriteOutcome.conflict &&
        w.kind != WriteKind.delete &&
        _sameValues(w.row, result.row)) {
      // A linha do servidor já está como a pessoa deixou (a gravação chegou
      // lá antes, mesmo sem resposta): não é conflito.
      outcome = WriteOutcome.applied;
    }
    final rows = _server[w.table];
    switch (outcome) {
      case WriteOutcome.applied:
        if (w.kind == WriteKind.delete) {
          rows?.remove(w.rowId);
        } else if (result.row != null) {
          (_server[w.table] ??= LinkedHashMap())[w.rowId] = result.row!;
        }
        // As próximas alterações da mesma linha partem da versão que acabou
        // de ser gravada (senão dariam conflito com a própria pessoa).
        final base = result.row?['updated_at']?.toString();
        for (var i = 0; i < _queue.length; i++) {
          final q = _queue[i];
          if (q.table == w.table && q.rowId == w.rowId) {
            _queue[i] = q.withBase(base);
          }
        }
      case WriteOutcome.conflict:
        final label = _label(w);
        _dropRow(w);
        (_server[w.table] ??= LinkedHashMap())[w.rowId] = result.row!;
        _notice(
          w.kind == WriteKind.delete
              ? SyncNoticeKind.notDeleted
              : SyncNoticeKind.keptTheirs,
          w,
          label: label,
        );
      case WriteOutcome.gone:
        final label = _label(w);
        _dropRow(w);
        rows?.remove(w.rowId);
        if (w.kind != WriteKind.delete) {
          _notice(SyncNoticeKind.deletedElsewhere, w, label: label);
        }
    }
    _changed(w.table);
    _scheduleSave(w.table);
  }

  /// Tira da fila tudo o que falta da mesma linha (todas partiam da mesma
  /// versão, que não vale mais).
  void _dropRow(PendingWrite w) =>
      _queue.removeWhere((q) => q.table == w.table && q.rowId == w.rowId);

  static bool _sameValues(
    Map<String, dynamic>? mine,
    Map<String, dynamic>? theirs,
  ) {
    if (mine == null || theirs == null) return false;
    for (final e in mine.entries) {
      final a = e.value;
      final b = theirs[e.key];
      if (a is num && b is num) {
        if (a != b) return false;
      } else if (jsonEncode(a) != jsonEncode(b)) {
        return false;
      }
    }
    return true;
  }

  String? _label(PendingWrite w) {
    final row = {...?_server[w.table]?[w.rowId], ...?w.row};
    for (final k in const ['name', 'display_name', 'description', 'title']) {
      final v = row[k];
      if (v is String && v.trim().isNotEmpty) return v.trim();
    }
    return null;
  }

  void _notice(
    SyncNoticeKind kind,
    PendingWrite w, {
    String? label,
    Object? error,
  }) {
    _notices.add(
      SyncNotice(
        kind: kind,
        table: w.table,
        label: label ?? _label(w),
        at: _clock(),
        error: error,
      ),
    );
    while (_notices.length > _maxNotices) {
      _notices.removeAt(0);
    }
    _notify();
  }

  // -------------------------------------------------------------------------
  // Conexão
  // -------------------------------------------------------------------------

  /// O servidor respondeu: a conexão voltou. Envia a fila, se houver.
  void reportOnline() {
    _retryAttempt = 0;
    if (!_online) {
      _online = true;
      _notify();
    }
    if (_queue.isNotEmpty) unawaited(flush());
  }

  /// O servidor não respondeu por falta de conexão.
  void reportOffline() => _setOffline();

  void _setOffline() {
    if (_online) {
      _online = false;
      _notify();
    }
    _scheduleRetry();
  }

  void _scheduleRetry() {
    if (_disposed || _queue.isEmpty || _retryTimer?.isActive == true) return;
    if (_online && !_flushing) return;
    final delay =
        retryDelays[_retryAttempt.clamp(0, retryDelays.length - 1).toInt()];
    _retryAttempt++;
    _retryTimer = Timer(delay, () {
      _retryTimer = null;
      unawaited(flush());
    });
  }

  // -------------------------------------------------------------------------
  // Guardar no aparelho
  // -------------------------------------------------------------------------

  Future<void> _load() async {
    try {
      final all = await store.readAll();
      for (final MapEntry(:key, :value) in all.entries) {
        if (key.startsWith(_rowsPrefix)) {
          final table = key.substring(_rowsPrefix.length);
          final rows = (jsonDecode(value) as Map).cast<String, dynamic>();
          _server[table] = LinkedHashMap.of({
            for (final e in rows.entries)
              e.key: (e.value as Map).cast<String, dynamic>(),
          });
        } else if (key == _queueKey) {
          for (final j in jsonDecode(value) as List) {
            _queue.add(PendingWrite.fromJson((j as Map).cast()));
          }
        } else if (key == _syncedKey) {
          _syncedAt = DateTime.tryParse(value);
        }
      }
      for (final w in _queue) {
        if (w.seq > _seq) _seq = w.seq;
      }
    } catch (e) {
      // Cópia estragada: começa do zero (os dados continuam no servidor).
      debugPrint('Spendle: cópia offline ilegível, descartada: $e');
      _server.clear();
      _queue.clear();
    }
    _loaded = true;
    if (_queue.isNotEmpty) _notify();
  }

  void _scheduleSave(String table) {
    _saveTimers[table]?.cancel();
    _saveTimers[table] = Timer(saveDelay, () => _saveRows(table));
  }

  void _saveRows(String table) {
    _saveTimers.remove(table)?.cancel();
    final rows = _server[table];
    final synced = _syncedAt;
    _enqueueSave(() async {
      if (rows == null) return;
      await store.write('$_rowsPrefix$table', jsonEncode(rows));
      if (synced != null) {
        await store.write(_syncedKey, synced.toIso8601String());
      }
    });
  }

  void _saveQueue() {
    final json = jsonEncode([for (final w in _queue) w.toJson()]);
    _enqueueSave(() => store.write(_queueKey, json));
  }

  void _enqueueSave(Future<void> Function() save) {
    _saving = _saving.then((_) => save()).catchError((Object e) {
      debugPrint('Spendle: não consegui guardar os dados offline: $e');
    });
  }

  /// Grava agora o que estava esperando (testes e antes de sair da conta).
  Future<void> saveNow() async {
    for (final table in _saveTimers.keys.toList()) {
      _saveRows(table);
    }
    await _saving;
  }

  /// Apaga tudo deste aparelho (ao sair da conta).
  Future<void> clearDevice() async {
    for (final t in _saveTimers.values) {
      t.cancel();
    }
    _saveTimers.clear();
    _queue.clear();
    _server.clear();
    await _saving;
    await store.clear();
    _notify();
  }

  // -------------------------------------------------------------------------

  void _changed(String table) {
    for (final push in [...?_watchers[table]]) {
      push();
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _retryTimer?.cancel();
    for (final t in _saveTimers.values) {
      t.cancel();
    }
    super.dispose();
  }
}
