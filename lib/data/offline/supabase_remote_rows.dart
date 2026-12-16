import 'package:supabase_flutter/supabase_flutter.dart';

import '../repositories/supabase_table_repository.dart';
import 'remote_rows.dart';

/// [RemoteRows] de uma tabela do Supabase.
class SupabaseRemoteRows implements RemoteRows {
  SupabaseRemoteRows({
    required this.client,
    required this.table,
    this.primaryKey = 'id',
    this.ownerId,
  });

  final SupabaseClient client;
  @override
  final String table;
  @override
  final String primaryKey;

  /// Só nas tabelas pessoais: ver [watchTable].
  final String? ownerId;

  @override
  Stream<List<Map<String, dynamic>>> watchRows() =>
      watchTable(client, table, primaryKey, ownerId: ownerId);

  @override
  Future<List<Map<String, dynamic>>> fetchRows() {
    final query = client.from(table).select();
    final owner = ownerId;
    return owner == null ? query : query.eq('user_id', owner);
  }

  @override
  Future<RemoteWriteResult> apply(PendingWrite w) async {
    final base = w.baseUpdatedAt;
    switch (w.kind) {
      case WriteKind.delete:
        var q = client.from(table).delete().eq(primaryKey, w.rowId);
        if (base != null) q = q.eq('updated_at', base);
        final deleted = await q.select();
        if (deleted.isNotEmpty || base == null) {
          return const RemoteWriteResult(WriteOutcome.applied);
        }
        // Nada apagado: ou alguém já apagou (tudo certo) ou mudou a linha
        // depois que este aparelho a viu (a versão dessa pessoa fica).
        final current = await _current(w.rowId);
        return current == null
            ? const RemoteWriteResult(WriteOutcome.applied)
            : RemoteWriteResult(WriteOutcome.conflict, current);
      case WriteKind.upsert:
        if (base == null) {
          final rows = await _tolerant(
            w.row!,
            (row) =>
                client.from(table).upsert(row, onConflict: primaryKey).select(),
          );
          return RemoteWriteResult(WriteOutcome.applied, rows.firstOrNull);
        }
        return _conditionalUpdate(w, base);
      case WriteKind.update:
        if (base == null) {
          final rows = await _tolerant(
            w.row!,
            (row) =>
                client.from(table).update(row).eq(primaryKey, w.rowId).select(),
          );
          return rows.isEmpty
              ? const RemoteWriteResult(WriteOutcome.gone)
              : RemoteWriteResult(WriteOutcome.applied, rows.first);
        }
        return _conditionalUpdate(w, base);
    }
  }

  Future<RemoteWriteResult> _conditionalUpdate(
    PendingWrite w,
    String base,
  ) async {
    final rows = await _tolerant(
      w.row!,
      (row) => client
          .from(table)
          .update(row)
          .eq(primaryKey, w.rowId)
          .eq('updated_at', base)
          .select(),
    );
    if (rows.isNotEmpty) {
      return RemoteWriteResult(WriteOutcome.applied, rows.first);
    }
    final current = await _current(w.rowId);
    return current == null
        ? const RemoteWriteResult(WriteOutcome.gone)
        : RemoteWriteResult(WriteOutcome.conflict, current);
  }

  Future<Map<String, dynamic>?> _current(String id) =>
      client.from(table).select().eq(primaryKey, id).maybeSingle();

  /// Grava sem as colunas opcionais que o banco ainda não tem (igual ao
  /// [SupabaseTableRepository]).
  static Future<List<Map<String, dynamic>>> _tolerant(
    Map<String, dynamic> row,
    Future<List<Map<String, dynamic>>> Function(Map<String, dynamic> row) run,
  ) async {
    try {
      return await run(row);
    } on PostgrestException catch (e) {
      final missing = SupabaseTableRepository.missingOptionalColumns(
        row,
        e.message,
      );
      if (missing.isEmpty) rethrow;
      return run({...row}..removeWhere((k, _) => missing.contains(k)));
    }
  }
}
