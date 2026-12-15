import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/models.dart';
import 'table_repository.dart';

/// Implementação com Supabase + Realtime.
///
/// As políticas RLS do banco garantem que cada usuário só lê e escreve as
/// próprias linhas, então não é preciso filtrar por `user_id` aqui.
class SupabaseTableRepository<T extends Entity> implements TableRepository<T> {
  SupabaseTableRepository({
    required this.client,
    required this.table,
    required this.fromMap,
    this.primaryKey = 'id',
  });

  final SupabaseClient client;
  final String table;
  final String primaryKey;
  final T Function(Map<String, dynamic>) fromMap;

  @override
  Stream<List<T>> watchAll() => client
      .from(table)
      .stream(primaryKey: [primaryKey])
      .map((rows) => rows.map(fromMap).toList());

  @override
  Future<void> upsert(T entity) => _write(
    entity.toMap(),
    (row) => client.from(table).upsert(row, onConflict: primaryKey),
  );

  @override
  Future<void> update(T entity) => _write(
    entity.toMap(),
    (row) => client.from(table).update(row).eq(primaryKey, entity.id),
  );

  /// Colunas de migrações recentes que o app grava só quando têm valor. Se
  /// o banco ainda não tem a coluna, grava sem ela em vez de dar erro: o
  /// app segue funcionando até a migração rodar.
  static const optionalColumns = {'total_cents', 'spent_on'};

  static Future<void> _write(
    Map<String, dynamic> row,
    Future<void> Function(Map<String, dynamic> row) run,
  ) async {
    try {
      await run(row);
    } on PostgrestException catch (e) {
      final missing = missingOptionalColumns(row, e.message);
      if (missing.isEmpty) rethrow;
      await run({...row}..removeWhere((k, _) => missing.contains(k)));
    }
  }

  /// Colunas opcionais de [row] que o erro [message] diz não existirem.
  @visibleForTesting
  static Set<String> missingOptionalColumns(
    Map<String, dynamic> row,
    String message,
  ) => {
    for (final c in optionalColumns)
      if (row.containsKey(c) &&
          message.contains("'$c'") &&
          message.contains('column'))
        c,
  };

  @override
  Future<void> delete(String id) =>
      client.from(table).delete().eq(primaryKey, id);
}
