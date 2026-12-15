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
  Future<void> upsert(T entity) =>
      client.from(table).upsert(entity.toMap(), onConflict: primaryKey);

  @override
  Future<void> update(T entity) =>
      client.from(table).update(entity.toMap()).eq(primaryKey, entity.id);

  @override
  Future<void> delete(String id) =>
      client.from(table).delete().eq(primaryKey, id);
}
