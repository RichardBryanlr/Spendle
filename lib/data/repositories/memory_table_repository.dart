import 'dart:async';

import '../models/models.dart';
import 'table_repository.dart';

/// Implementação em memória.
///
/// Usada nos testes e no "modo demonstração" (quando o app roda sem as chaves
/// do Supabase). Os dados somem ao fechar o app.
class MemoryTableRepository<T extends Entity> implements TableRepository<T> {
  MemoryTableRepository([Iterable<T> initial = const []]) {
    for (final e in initial) {
      _items[e.id] = e;
    }
  }

  final Map<String, T> _items = {};
  final StreamController<List<T>> _controller = StreamController.broadcast();

  List<T> get _snapshot => List.unmodifiable(_items.values);

  @override
  Stream<List<T>> watchAll() async* {
    yield _snapshot;
    yield* _controller.stream;
  }

  @override
  Future<void> upsert(T entity) async {
    _items[entity.id] = entity;
    _controller.add(_snapshot);
  }

  @override
  Future<void> update(T entity) => upsert(entity);

  @override
  Future<void> delete(String id) async {
    _items.remove(id);
    _controller.add(_snapshot);
  }
}
