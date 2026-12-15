import 'package:flutter/foundation.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:path_provider/path_provider.dart';

/// Onde o modo offline guarda, neste aparelho, a última cópia das tabelas e
/// a fila do que foi lançado sem internet. Cada valor é um texto (JSON).
abstract class OfflineStore {
  Future<String?> read(String key);
  Future<Map<String, String>> readAll();
  Future<void> write(String key, String value);
  Future<void> delete(String key);

  /// Apaga tudo deste usuário (ao sair da conta).
  Future<void> clear();
}

/// Em memória: testes e prévias.
class MemoryOfflineStore implements OfflineStore {
  MemoryOfflineStore([Map<String, String>? initial]) : data = {...?initial};

  final Map<String, String> data;

  @override
  Future<String?> read(String key) async => data[key];

  @override
  Future<Map<String, String>> readAll() async => {...data};

  @override
  Future<void> write(String key, String value) async => data[key] = value;

  @override
  Future<void> delete(String key) async => data.remove(key);

  @override
  Future<void> clear() async => data.clear();
}

/// Guardado com o Hive (hive_ce): no Android e no Windows vira um arquivo na
/// pasta de dados do app; na web fica no IndexedDB do navegador.
///
/// Cada conta tem a sua caixa, para os dados de uma pessoa nunca aparecerem
/// para outra que entrar no mesmo aparelho.
class HiveOfflineStore implements OfflineStore {
  HiveOfflineStore(this.userId);

  final String userId;
  Future<Box<String>>? _box;

  static Future<void>? _init;

  static String boxName(String userId) =>
      'spendle_offline_${userId.replaceAll(RegExp('[^A-Za-z0-9_-]'), '')}';

  static Future<void> _initHive() => _init ??= () async {
    if (kIsWeb) return; // Na web o Hive usa o IndexedDB e não precisa de pasta.
    final dir = await getApplicationSupportDirectory();
    Hive.init('${dir.path}/spendle_offline');
  }();

  Future<Box<String>> get _open => _box ??= () async {
    await _initHive();
    return Hive.openBox<String>(boxName(userId));
  }();

  @override
  Future<String?> read(String key) async => (await _open).get(key);

  @override
  Future<Map<String, String>> readAll() async {
    final box = await _open;
    return {for (final k in box.keys) k.toString(): ?box.get(k)};
  }

  @override
  Future<void> write(String key, String value) async =>
      (await _open).put(key, value);

  @override
  Future<void> delete(String key) async => (await _open).delete(key);

  @override
  Future<void> clear() async => (await _open).clear();

  /// Apaga a caixa de um usuário que saiu da conta, aberta ou não.
  static Future<void> deleteFor(String userId) async {
    try {
      await _initHive();
      await Hive.deleteBoxFromDisk(boxName(userId));
    } catch (e) {
      debugPrint('Spendle: não consegui apagar os dados offline: $e');
    }
  }
}
