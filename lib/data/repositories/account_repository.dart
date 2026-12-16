import 'package:supabase_flutter/supabase_flutter.dart';

/// Palavra que a pessoa digita para confirmar a exclusão da conta. O
/// servidor confere a mesma palavra (migração 0015).
const deleteAccountWord = 'EXCLUIR';

/// Direitos da LGPD sobre a própria conta: baixar os dados e excluir tudo.
abstract class AccountRepository {
  /// Tudo o que a conta lançou, num mapa que vira um arquivo JSON.
  Future<Map<String, dynamic>> exportData();

  /// Apaga a conta e os dados dela. O que foi lançado numa casa
  /// compartilhada fica com quem cuida da casa.
  Future<void> deleteAccount();
}

class SupabaseAccountRepository implements AccountRepository {
  SupabaseAccountRepository(this.client);

  final SupabaseClient client;

  @override
  Future<Map<String, dynamic>> exportData() async {
    final result = await client.rpc('export_my_data');
    if (result is! Map) {
      throw StateError('Resposta inesperada ao baixar os dados.');
    }
    return Map<String, dynamic>.from(result);
  }

  @override
  Future<void> deleteAccount() async {
    await client.rpc(
      'delete_my_account',
      params: {'p_confirm': deleteAccountWord},
    );
  }
}

/// Modo demonstração: os dados vêm das tabelas na memória e não há conta
/// para excluir.
class MemoryAccountRepository implements AccountRepository {
  MemoryAccountRepository(this.collect);

  final Future<Map<String, dynamic>> Function() collect;

  @override
  Future<Map<String, dynamic>> exportData() => collect();

  @override
  Future<void> deleteAccount() async =>
      throw StateError('No modo demonstração não há conta para excluir.');
}
