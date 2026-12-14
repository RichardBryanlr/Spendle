import '../models/models.dart';

/// Acesso a uma tabela, independente de onde os dados ficam.
///
/// [watchAll] devolve um stream que emite a lista inteira sempre que algo
/// muda — inclusive mudanças feitas em **outro dispositivo**, que chegam pelo
/// Supabase Realtime. É isso que mantém celular, computador e web iguais.
abstract class TableRepository<T extends Entity> {
  Stream<List<T>> watchAll();

  /// Cria ou atualiza.
  Future<void> upsert(T entity);

  Future<void> delete(String id);
}
