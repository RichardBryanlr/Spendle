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

  /// Só atualiza uma linha que já existe. Use nas tabelas em que o app não
  /// pode criar linhas direto (casas e membros: quem cria é o servidor), já
  /// que [upsert] precisa da permissão de criar mesmo quando só altera.
  Future<void> update(T entity) => upsert(entity);

  Future<void> delete(String id);
}
