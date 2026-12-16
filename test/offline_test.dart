import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' show ClientException;
import 'package:material_ui/material_ui.dart';
import 'package:spendle/core/year_month.dart';
import 'package:spendle/data/models/models.dart';
import 'package:spendle/data/offline/offline_store.dart';
import 'package:spendle/data/offline/offline_sync.dart';
import 'package:spendle/data/offline/offline_table_repository.dart';
import 'package:spendle/data/offline/remote_rows.dart';
import 'package:spendle/data/repositories/spendle_repository.dart';
import 'package:spendle/data/repositories/table_repository.dart';
import 'package:spendle/features/offline/offline_status.dart';
import 'package:spendle/state/providers.dart';
import 'package:spendle/ui/theme/spendle_theme.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// ---------------------------------------------------------------------------
// Servidor de mentira: guarda linhas com updated_at e pode ficar sem rede.
// ---------------------------------------------------------------------------

class FakeServer {
  bool online = true;
  int _tick = 0;
  final tables = <String, FakeRemoteRows>{};

  String stamp() => DateTime.utc(
    2026,
    12,
    15,
    12,
  ).add(Duration(microseconds: ++_tick * 1001)).toIso8601String();

  FakeRemoteRows table(String name, {String primaryKey = 'id'}) =>
      tables[name] ??= FakeRemoteRows(this, name, primaryKey: primaryKey);

  void goOffline() {
    online = false;
    for (final t in tables.values) {
      t.dropConnections();
    }
  }

  void goOnline() => online = true;
}

class FakeRemoteRows implements RemoteRows {
  FakeRemoteRows(this.server, this.table, {this.primaryKey = 'id'});

  final FakeServer server;
  @override
  final String table;
  @override
  final String primaryKey;

  final rows = <String, Map<String, dynamic>>{};
  final _watchers = <StreamController<List<Map<String, dynamic>>>>[];
  final applied = <PendingWrite>[];

  /// Próxima gravação recusada pelo servidor com este erro.
  Object? rejectNext;

  List<Map<String, dynamic>> get _snapshot => [
    for (final r in rows.values) {...r},
  ];

  @override
  Stream<List<Map<String, dynamic>>> watchRows() {
    late final StreamController<List<Map<String, dynamic>>> c;
    c = StreamController(
      onListen: () {
        if (server.online) {
          c.add(_snapshot);
        } else {
          c.addError(ClientException('Failed host lookup'));
        }
      },
      onCancel: () => _watchers.remove(c),
    );
    _watchers.add(c);
    return c.stream;
  }

  /// Buscas comuns (sem Realtime) que chegaram ao servidor.
  int fetches = 0;

  @override
  Future<List<Map<String, dynamic>>> fetchRows() async {
    if (!server.online) throw ClientException('Failed host lookup');
    fetches++;
    return _snapshot;
  }

  /// Só a conexão em tempo real cai; a internet continua funcionando.
  void dropRealtime([
    RealtimeSubscribeStatus status = RealtimeSubscribeStatus.channelError,
  ]) {
    for (final c in [..._watchers]) {
      c.addError(RealtimeSubscribeException(status));
    }
  }

  void dropConnections() {
    for (final c in [..._watchers]) {
      c.addError(
        const RealtimeSubscribeException(RealtimeSubscribeStatus.channelError),
      );
    }
  }

  void _broadcast() {
    if (!server.online) return;
    for (final c in [..._watchers]) {
      c.add(_snapshot);
    }
  }

  /// Outra pessoa da casa grava direto no servidor.
  void othersWrite(Map<String, dynamic> row, {bool notify = true}) {
    final id = '${row[primaryKey]}';
    rows[id] = {...?rows[id], ...row, 'updated_at': server.stamp()};
    if (notify) _broadcast();
  }

  void othersDelete(String id, {bool notify = true}) {
    rows.remove(id);
    if (notify) _broadcast();
  }

  @override
  Future<RemoteWriteResult> apply(PendingWrite w) async {
    if (!server.online) throw ClientException('Failed host lookup');
    final reject = rejectNext;
    if (reject != null) {
      rejectNext = null;
      throw reject;
    }
    applied.add(w);
    final current = rows[w.rowId];
    final base = w.baseUpdatedAt;
    final matches = base == null || current?['updated_at'] == base;
    RemoteWriteResult result;
    if (w.kind == WriteKind.delete) {
      if (current == null || matches) {
        rows.remove(w.rowId);
        result = const RemoteWriteResult(WriteOutcome.applied);
      } else {
        result = RemoteWriteResult(WriteOutcome.conflict, {...current});
      }
    } else if (current == null &&
        (w.kind == WriteKind.update || base != null)) {
      result = const RemoteWriteResult(WriteOutcome.gone);
    } else if (!matches) {
      result = RemoteWriteResult(WriteOutcome.conflict, {...current!});
    } else {
      rows[w.rowId] = {...?current, ...w.row!, 'updated_at': server.stamp()};
      result = RemoteWriteResult(WriteOutcome.applied, {...rows[w.rowId]!});
    }
    _broadcast();
    return result;
  }
}

// ---------------------------------------------------------------------------

const _month = YearMonth(2026, 12);

OneOffExpense _oneOff(String id, String name, int cents) =>
    OneOffExpense(id: id, month: _month, name: name, amountCents: cents);

Map<String, dynamic> _row(String id, String name, int cents) =>
    _oneOff(id, name, cents).toMap();

const _fast = [Duration(milliseconds: 10)];

OfflineSync _sync(OfflineStore store) => OfflineSync(
  store: store,
  retryDelays: _fast,
  saveDelay: Duration.zero,
  writeTimeout: const Duration(seconds: 2),
);

OfflineTableRepository<OneOffExpense> _table(
  FakeServer server,
  OfflineSync sync,
) => OfflineTableRepository<OneOffExpense>(
  remote: server.table('one_off_expenses'),
  sync: sync,
  fromMap: OneOffExpense.fromMap,
  reconnectDelays: _fast,
);

/// Espera os streams e as tentativas de reenvio andarem.
Future<void> _pumpFew(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _settle([bool Function()? until]) async {
  for (var i = 0; i < 100; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 15));
    if (until == null ? i >= 3 : until()) return;
  }
}

/// Liga a tabela e guarda a última lista que chegou.
class _Watch {
  _Watch(TableRepository<OneOffExpense> repo) {
    sub = repo.watchAll().listen(
      (v) => last = v,
      onError: (Object e) => error = e,
    );
  }

  late final StreamSubscription<List<OneOffExpense>> sub;
  List<OneOffExpense>? last;
  Object? error;

  Map<String, String> get names => {
    for (final e in last ?? const <OneOffExpense>[]) e.id: e.name,
  };
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  group('cópia no aparelho', () {
    test('abre sem internet com os dados da última vez', () async {
      final server = FakeServer();
      server.table('one_off_expenses').othersWrite(_row('a', 'Padaria', 1890));
      final store = MemoryOfflineStore();

      // 1ª vez, com internet: os dados chegam e ficam guardados.
      final first = _sync(store);
      final w1 = _Watch(_table(server, first));
      await _settle(() => w1.last != null);
      expect(w1.names, {'a': 'Padaria'});
      await first.saveNow();
      await w1.sub.cancel();
      first.dispose();
      expect(store.data.keys, contains('rows.one_off_expenses'));

      // Abre de novo sem internet.
      server.goOffline();
      final second = _sync(store);
      addTearDown(second.dispose);
      final w2 = _Watch(_table(server, second));
      addTearDown(w2.sub.cancel);
      await _settle(() => w2.last != null && !second.online);
      expect(w2.names, {'a': 'Padaria'});
      expect(w2.error, isNull, reason: 'com cópia salva, não mostra erro');
      expect(second.online, isFalse);
    });

    test('sem internet e sem nada salvo, a tela mostra o erro', () async {
      final server = FakeServer()..goOffline();
      final sync = _sync(MemoryOfflineStore());
      addTearDown(sync.dispose);
      final w = _Watch(_table(server, sync));
      addTearDown(w.sub.cancel);
      await _settle(() => w.error != null);
      expect(w.error, isA<ClientException>());
      expect(w.last, isNull);

      // A conexão volta: os dados chegam sozinhos.
      server.goOnline();
      server.table('one_off_expenses').rows['a'] = {
        ..._row('a', 'Uber', 2350),
        'updated_at': server.stamp(),
      };
      await _settle(() => w.last != null);
      expect(w.names, {'a': 'Uber'});
      expect(sync.online, isTrue);
    });

    test(
      'tabela que não existe segue como erro (não é falta de rede)',
      () async {
        final server = FakeServer();
        final remote = server.table('one_off_expenses');
        final sync = _sync(MemoryOfflineStore());
        addTearDown(sync.dispose);
        final w = _Watch(_table(server, sync));
        addTearDown(w.sub.cancel);
        await _settle(() => w.last != null);
        remote._watchers.first.addError(
          const PostgrestException(message: 'no table', code: 'PGRST205'),
        );
        await _settle(() => w.error != null);
        expect(w.error, isA<PostgrestException>());
        expect(sync.online, isTrue);
      },
    );

    test('só a conexão em tempo real caiu: não diz "sem internet"', () async {
      // Era o aviso que aparecia toda hora: a conexão em tempo real cai
      // ou demora a entrar com a internet funcionando.
      final server = FakeServer();
      final remote = server.table('one_off_expenses')
        ..othersWrite(_row('a', 'Padaria', 1890));
      final sync = _sync(MemoryOfflineStore());
      addTearDown(sync.dispose);
      final w = _Watch(_table(server, sync));
      addTearDown(w.sub.cancel);
      await _settle(() => w.last != null);

      var wentOffline = false;
      sync.addListener(() {
        if (!sync.online) wentOffline = true;
      });
      // Alguém muda a linha enquanto a conexão em tempo real está caindo.
      remote.othersWrite(_row('a', 'Mercado', 2500), notify: false);
      remote.dropRealtime(RealtimeSubscribeStatus.timedOut);
      await _settle(() => w.names['a'] == 'Mercado');

      expect(wentOffline, isFalse);
      expect(sync.online, isTrue);
      expect(w.error, isNull);
      expect(remote.fetches, greaterThan(0));
      // E volta a ouvir o servidor.
      remote.othersWrite(_row('a', 'Feira', 3100));
      await _settle(() => w.names['a'] == 'Feira');
      expect(w.names, {'a': 'Feira'});
    });

    test('cópia estragada é descartada sem travar', () async {
      final store = MemoryOfflineStore({'rows.one_off_expenses': '{oops'});
      final sync = _sync(store);
      addTearDown(sync.dispose);
      await sync.ready;
      expect(sync.hasData('one_off_expenses'), isFalse);
    });
  });

  group('lançar sem internet', () {
    late FakeServer server;
    late FakeRemoteRows remote;
    late MemoryOfflineStore store;
    late OfflineSync sync;
    late OfflineTableRepository<OneOffExpense> repo;
    late _Watch watch;

    setUp(() async {
      server = FakeServer();
      remote = server.table('one_off_expenses');
      remote.othersWrite(_row('a', 'Padaria', 1890));
      remote.othersWrite(_row('b', 'Farmácia', 4590));
      store = MemoryOfflineStore();
      sync = _sync(store);
      repo = _table(server, sync);
      watch = _Watch(repo);
      await _settle(() => watch.last?.length == 2);
    });

    tearDown(() async {
      await watch.sub.cancel();
      sync.dispose();
    });

    test('com internet grava direto, sem fila', () async {
      await repo.upsert(_oneOff('c', 'Uber', 2350));
      expect(sync.pendingCount, 0);
      expect(remote.rows['c']?['name'], 'Uber');
      await _settle(() => watch.names.containsKey('c'));
    });

    test('erro do servidor com internet aparece como antes', () async {
      remote.rejectNext = const PostgrestException(
        message: 'denied',
        code: '42501',
      );
      await expectLater(
        repo.upsert(_oneOff('c', 'Uber', 2350)),
        throwsA(isA<PostgrestException>()),
      );
      expect(sync.pendingCount, 0);
    });

    test(
      'aparece na hora, fica pendente e sobe quando a internet volta',
      () async {
        server.goOffline();
        await _settle(() => !sync.online);

        await repo.upsert(_oneOff('c', 'Uber', 2350));
        await repo.upsert(_oneOff('a', 'Padaria do Zé', 1890));
        await repo.delete('b');
        await _settle();

        expect(watch.names, {'a': 'Padaria do Zé', 'c': 'Uber'});
        expect(sync.pendingCount, 3);
        expect(sync.pendingIds('one_off_expenses'), {'a', 'b', 'c'});
        expect(remote.rows.keys, {'a', 'b'}, reason: 'nada chegou ao servidor');

        // A fila fica guardada no aparelho (sobrevive a fechar o app).
        await sync.saveNow();
        final queue = jsonDecode(store.data['queue']!) as List;
        expect(queue, hasLength(3));

        server.goOnline();
        await _settle(() => sync.pendingCount == 0);
        expect(remote.rows.keys.toSet(), {'a', 'c'});
        expect(remote.rows['a']!['name'], 'Padaria do Zé');
        expect(sync.notices, isEmpty);
        expect(sync.online, isTrue);
        await _settle(() => watch.names.length == 2);
        expect(watch.names, {'a': 'Padaria do Zé', 'c': 'Uber'});
      },
    );

    test('a fila sobe mesmo depois de fechar e abrir o app', () async {
      server.goOffline();
      await _settle(() => !sync.online);
      await repo.upsert(_oneOff('c', 'Uber', 2350));
      await sync.saveNow();
      await watch.sub.cancel();
      sync.dispose();

      // Abre de novo, já com internet.
      server.goOnline();
      sync = _sync(store);
      repo = _table(server, sync);
      watch = _Watch(repo);
      await _settle(() => sync.pendingCount == 0 && remote.rows['c'] != null);
      expect(remote.rows['c']!['name'], 'Uber');
    });

    test('duas mudanças seguidas na mesma linha não brigam entre si', () async {
      server.goOffline();
      await _settle(() => !sync.online);
      await repo.upsert(_oneOff('a', 'Padaria 1', 1890));
      await repo.upsert(_oneOff('a', 'Padaria 2', 2000));
      server.goOnline();
      await _settle(() => sync.pendingCount == 0);
      expect(remote.rows['a']!['name'], 'Padaria 2');
      expect(remote.rows['a']!['amount_cents'], 2000);
      expect(sync.notices, isEmpty);
    });

    test(
      'criado e apagado sem internet: o servidor nem fica sabendo',
      () async {
        server.goOffline();
        await _settle(() => !sync.online);
        await repo.upsert(_oneOff('c', 'Uber', 2350));
        await repo.delete('c');
        expect(sync.pendingCount, 0);
        server.goOnline();
        await _settle();
        expect(remote.applied, isEmpty);
      },
    );

    test('outra pessoa mudou depois: fica a versão dela, com aviso', () async {
      server.goOffline();
      await _settle(() => !sync.online);
      await repo.upsert(_oneOff('a', 'Padaria (eu)', 1890));
      expect(watch.names['a'], isNot('Padaria (outra)'));

      // Enquanto isso, outra pessoa da casa muda a mesma linha.
      remote.othersWrite(_row('a', 'Padaria (outra)', 2500), notify: false);

      server.goOnline();
      await _settle(() => sync.pendingCount == 0);
      expect(remote.rows['a']!['name'], 'Padaria (outra)');
      expect(sync.notices.single.kind, SyncNoticeKind.keptTheirs);
      expect(sync.notices.single.label, 'Padaria (eu)');
      await _settle(() => watch.names['a'] == 'Padaria (outra)');
      expect(noticeText(sync.notices.single), contains('Ficou a versão de lá'));
    });

    test('apagou sem internet, mas outra pessoa mudou: a linha fica', () async {
      server.goOffline();
      await _settle(() => !sync.online);
      await repo.delete('a');
      expect(watch.last, isNotNull);
      await _settle(() => !watch.names.containsKey('a'));

      remote.othersWrite(_row('a', 'Padaria nova', 1890), notify: false);

      server.goOnline();
      await _settle(() => sync.pendingCount == 0);
      expect(remote.rows.containsKey('a'), isTrue);
      expect(sync.notices.single.kind, SyncNoticeKind.notDeleted);
      await _settle(() => watch.names.containsKey('a'));
    });

    test(
      'mudou sem internet, mas outra pessoa apagou: aviso, nada volta',
      () async {
        server.goOffline();
        await _settle(() => !sync.online);
        await repo.upsert(_oneOff('b', 'Farmácia (eu)', 4590));

        remote.othersDelete('b', notify: false);

        server.goOnline();
        await _settle(() => sync.pendingCount == 0);
        expect(remote.rows.containsKey('b'), isFalse);
        expect(sync.notices.single.kind, SyncNoticeKind.deletedElsewhere);
        await _settle(() => !watch.names.containsKey('b'));
      },
    );

    test('ninguém mexeu: a mudança offline vale', () async {
      server.goOffline();
      await _settle(() => !sync.online);
      await repo.upsert(_oneOff('b', 'Remédio', 4590));
      server.goOnline();
      await _settle(() => sync.pendingCount == 0);
      expect(remote.rows['b']!['name'], 'Remédio');
      expect(sync.notices, isEmpty);
    });

    test('servidor recusa: sai da fila, avisa e o resto segue', () async {
      server.goOffline();
      await _settle(() => !sync.online);
      await repo.upsert(_oneOff('c', 'Uber', 2350));
      await repo.upsert(_oneOff('d', 'Táxi', 3000));
      remote.rejectNext = const PostgrestException(
        message: 'denied',
        code: '42501',
      );
      server.goOnline();
      await _settle(() => sync.pendingCount == 0);
      expect(remote.rows.containsKey('c'), isFalse);
      expect(remote.rows['d']!['name'], 'Táxi');
      expect(sync.notices.single.kind, SyncNoticeKind.rejected);
      expect(noticeText(sync.notices.single), contains('"Uber"'));
      sync.dismissNotice(sync.notices.single);
      expect(sync.notices, isEmpty);
    });

    test('sair da conta apaga a cópia do aparelho', () async {
      server.goOffline();
      await _settle(() => !sync.online);
      await repo.upsert(_oneOff('c', 'Uber', 2350));
      await sync.saveNow();
      expect(store.data, isNotEmpty);
      await sync.clearDevice();
      expect(store.data, isEmpty);
      expect(sync.pendingCount, 0);
    });
  });

  test('toda tabela volta igual da cópia (toMap -> fromMap)', () {
    final entities = <Entity Function(Map<String, dynamic>), Entity>{
      UserSettings.fromMap: const UserSettings(id: 'u'),
      Expense.fromMap: Expense(
        id: 'e',
        name: 'Luz',
        amountCents: 100,
        startMonth: _month,
        installments: 3,
        purchaseDate: DateTime(2026, 12, 1),
        paidMonths: const {'2026-12'},
      ),
      OneOffExpense.fromMap: _oneOff('o', 'Uber', 2350),
      ExtraIncome.fromMap: const ExtraIncome(
        id: 'x',
        month: _month,
        amountCents: 5,
      ),
    };
    for (final MapEntry(key: fromMap, value: e) in entities.entries) {
      final back = fromMap(
        jsonDecode(jsonEncode(e.toMap())) as Map<String, dynamic>,
      );
      expect(back.toMap(), e.toMap(), reason: e.runtimeType.toString());
    }
  });

  group('na tela', () {
    SpendleRepository repoWith(
      OfflineSync sync,
      TableRepository<OneOffExpense> oneOffs,
    ) {
      final mem = SpendleRepository.memory();
      return SpendleRepository(
        settings: mem.settings,
        expenses: mem.expenses,
        oneOffs: oneOffs,
        vouchers: mem.vouchers,
        voucherExpenses: mem.voucherExpenses,
        shoppingItems: mem.shoppingItems,
        extraIncomes: mem.extraIncomes,
        cards: mem.cards,
        households: mem.households,
        members: mem.members,
        products: mem.products,
        householdActions: mem.householdActions,
        offline: sync,
      );
    }

    testWidgets('faixa "sem internet" e marca de pendente', (tester) async {
      final server = FakeServer();
      server.table('one_off_expenses').othersWrite(_row('a', 'Padaria', 1890));
      final sync = OfflineSync(
        store: MemoryOfflineStore(),
        retryDelays: const [Duration(hours: 1)],
        saveDelay: Duration.zero,
      );
      final table = OfflineTableRepository<OneOffExpense>(
        remote: server.table('one_off_expenses'),
        sync: sync,
        fromMap: OneOffExpense.fromMap,
        reconnectDelays: const [Duration(hours: 1)],
      );
      final repo = repoWith(sync, table);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [repositoryProvider.overrideWithValue(repo)],
          child: MaterialApp(
            theme: SpendleColors.byId('musgo_lima').toThemeData(),
            home: OfflineStrip(
              child: Scaffold(
                body: Consumer(
                  builder: (context, ref, _) {
                    final items = ref.watch(oneOffsProvider).value ?? [];
                    return Column(
                      children: [
                        for (final i in items)
                          Row(
                            children: [
                              Text(i.name),
                              PendingMark(table: 'one_off_expenses', id: i.id),
                            ],
                          ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await _pumpFew(tester);
      expect(find.text('Padaria'), findsOneWidget);
      expect(find.byKey(const ValueKey('offline-strip')), findsNothing);

      server.goOffline();
      await _pumpFew(tester);
      expect(sync.online, isFalse);
      await table.upsert(_oneOff('c', 'Uber', 2350));
      await _pumpFew(tester);
      expect(find.text('Uber'), findsOneWidget);
      expect(find.byKey(const ValueKey('pending-c')), findsOneWidget);
      expect(find.byKey(const ValueKey('pending-a')), findsNothing);
      expect(
        find.text('Sem internet. 1 alteração esperando a conexão.'),
        findsOneWidget,
      );

      await tester.pumpWidget(const SizedBox());
      sync.dispose();
      await tester.pump(const Duration(hours: 2));
    });
  });
}
