import 'dart:async';
import 'dart:io' show HandshakeException, SocketException;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' show ClientException;
import 'package:material_ui/material_ui.dart';
import 'package:spendle/data/friendly_error.dart';
import 'package:spendle/data/models/models.dart';
import 'package:spendle/data/repositories/spendle_repository.dart';
import 'package:spendle/data/repositories/table_repository.dart';
import 'package:spendle/features/scanner/scanner_screen.dart';
import 'package:spendle/state/providers.dart';
import 'package:spendle/ui/platform/device_kind.dart';
import 'package:spendle/ui/theme/spendle_theme.dart';
import 'package:spendle/ui/widgets/spendle_widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Tabela cujo stream é controlado pelo teste (dados, erros, nova conexão).
class _Controlled<T extends Entity> implements TableRepository<T> {
  final controllers = <StreamController<List<T>>>[];

  StreamController<List<T>> get last => controllers.last;

  @override
  Stream<List<T>> watchAll() {
    final c = StreamController<List<T>>();
    controllers.add(c);
    return c.stream;
  }

  @override
  Future<void> upsert(T entity) async {}

  @override
  Future<void> update(T entity) async {}

  @override
  Future<void> delete(String id) async {}
}

SpendleRepository _repo({
  TableRepository<Expense>? expenses,
  TableRepository<Company>? companies,
}) {
  final mem = SpendleRepository.memory();
  return SpendleRepository(
    settings: mem.settings,
    expenses: expenses ?? mem.expenses,
    oneOffs: mem.oneOffs,
    vouchers: mem.vouchers,
    voucherExpenses: mem.voucherExpenses,
    shoppingItems: mem.shoppingItems,
    extraIncomes: mem.extraIncomes,
    cards: mem.cards,
    households: mem.households,
    members: mem.members,
    products: mem.products,
    financings: mem.financings,
    companies: companies ?? mem.companies,
    markets: mem.markets,
    householdActions: mem.householdActions,
  );
}

/// Espera os streams entregarem os dados (até 1 segundo).
Future<void> _settle([bool Function()? until]) async {
  for (var i = 0; i < 50; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
    if (until == null ? i >= 2 : until()) return;
  }
}

Future<void> _pumpFew(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

const _company = Company(id: 'co', name: 'Minha Empresa');

const _missingTable = PostgrestException(
  message: "Could not find the table 'public.companies' in the schema cache",
  code: 'PGRST205',
);

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  group('tabela que falta x queda de conexão', () {
    test('só "tabela não existe" conta como parte não ativada', () {
      expect(isMissingTableError(_missingTable), isTrue);
      expect(
        isMissingTableError(
          const PostgrestException(message: 'x', code: '42P01'),
        ),
        isTrue,
      );
      expect(
        isMissingTableError(
          Exception('relation "public.companies" does not exist'),
        ),
        isTrue,
      );
      expect(isMissingTableError(ClientException('sem rede')), isFalse);
      expect(isMissingTableError(TimeoutException('x')), isFalse);
      expect(isMissingTableError(Exception('channelError')), isFalse);
      expect(
        isMissingTableError(
          const PostgrestException(message: 'denied', code: '42501'),
        ),
        isFalse,
      );
    });

    test(
      'queda de internet não esconde as empresas nem trava o botão',
      () async {
        final companies = _Controlled<Company>();
        final container = ProviderContainer(
          overrides: [
            repositoryProvider.overrideWithValue(_repo(companies: companies)),
          ],
        );
        addTearDown(container.dispose);
        final sub = container.listen(spendleDataProvider, (_, _) {});
        addTearDown(sub.close);
        await _settle();

        companies.last.add(const [_company]);
        await _settle();
        expect(container.read(spendleDataProvider).value!.companies, [
          _company,
        ]);

        // A conexão em tempo real cai (como o Supabase avisa num timeout).
        companies.last.addError(
          Exception('RealtimeSubscribeException timedOut'),
        );
        await _settle();
        expect(container.read(companiesUnavailableProvider), isFalse);
        final data = container.read(spendleDataProvider);
        expect(data.hasValue, isTrue);
        expect(data.value!.companies, [_company]);

        // Volta a conexão: os dados chegam de novo.
        companies.last.add(const [_company]);
        await _settle();
        expect(container.read(spendleDataProvider).value!.companies, [
          _company,
        ]);
        expect(container.read(companiesUnavailableProvider), isFalse);
      },
    );

    test(
      'tabela que falta avisa, e o aviso some quando a tabela aparece',
      () async {
        final companies = _Controlled<Company>();
        final container = ProviderContainer(
          overrides: [
            repositoryProvider.overrideWithValue(_repo(companies: companies)),
          ],
        );
        addTearDown(container.dispose);
        final sub = container.listen(spendleDataProvider, (_, _) {});
        addTearDown(sub.close);
        await _settle();

        companies.last.addError(_missingTable);
        await _settle();
        expect(container.read(companiesUnavailableProvider), isTrue);
        expect(container.read(spendleDataProvider).value!.companies, isEmpty);

        // A migração foi rodada e os dados chegam.
        companies.last.add(const [_company]);
        await _settle();
        expect(container.read(companiesUnavailableProvider), isFalse);
        expect(container.read(spendleDataProvider).value!.companies, [
          _company,
        ]);
      },
    );
  });

  group('conexão fraca ou sem internet', () {
    const noInternet = 'Sem conexão com a internet';

    test('a lista em tempo real que não entra a tempo é falta de internet', () {
      // Foi o que apareceu no 3G fraco: o Supabase desiste da conexão em
      // tempo real antes de os dados chegarem.
      const timedOut = RealtimeSubscribeException(
        RealtimeSubscribeStatus.timedOut,
      );
      expect(isConnectionError(timedOut), isTrue);
      expect(friendlyError(timedOut), contains(noInternet));
    });

    test('conexão em tempo real que cai ou não abre é falta de internet', () {
      for (final details in <Object?>[
        null,
        const SocketException('Failed host lookup'),
        const HandshakeException('Connection terminated during handshake'),
        ClientException('Connection closed'),
        const RealtimeCloseEvent(code: 1006, reason: null),
      ]) {
        final e = RealtimeSubscribeException(
          RealtimeSubscribeStatus.channelError,
          details,
        );
        expect(friendlyError(e), contains(noInternet), reason: '$details');
      }
    });

    test('recusa do servidor na conexão em tempo real não é internet', () {
      final refused = RealtimeSubscribeException(
        RealtimeSubscribeStatus.channelError,
        Exception('"Unauthorized"'),
      );
      expect(isConnectionError(refused), isFalse);
      expect(friendlyError(refused), isNot(contains(noInternet)));
      expect(friendlyError(refused), isNot(contains('Unauthorized')));
    });

    test('login sem rede é internet, não sessão expirada', () {
      final offline = AuthRetryableFetchException(
        message: 'ClientException with SocketException: Failed host lookup',
      );
      expect(friendlyError(offline), contains(noInternet));

      final serverDown = AuthRetryableFetchException(
        message: 'Bad gateway',
        statusCode: '502',
      );
      expect(friendlyError(serverDown), isNot(contains(noInternet)));
      expect(friendlyError(serverDown), isNot(contains('sessão')));
    });

    test('erros de rede do celular e do Windows', () {
      expect(friendlyError(const SocketException('x')), contains(noInternet));
      expect(
        friendlyError(const HandshakeException('x')),
        contains(noInternet),
      );
      expect(friendlyError(TimeoutException('x')), contains(noInternet));
      // Na web, o pacote http avisa a falta de rede assim.
      expect(
        friendlyError(ClientException('XMLHttpRequest error.')),
        contains(noInternet),
      );
    });

    test('tempo real que não entra não conta como tabela que falta', () {
      expect(
        isMissingTableError(
          const RealtimeSubscribeException(RealtimeSubscribeStatus.timedOut),
        ),
        isFalse,
      );
    });
  });

  group('tela de erro', () {
    Widget app(SpendleRepository repo) => ProviderScope(
      overrides: [repositoryProvider.overrideWithValue(repo)],
      child: MaterialApp(
        theme: SpendleColors.byId('musgo_lima').toThemeData(),
        home: Scaffold(
          body: Consumer(
            builder: (context, ref, _) => AsyncBody(
              value: ref.watch(spendleDataProvider),
              builder: (d) => Text('despesas: ${d.expenses.length}'),
            ),
          ),
        ),
      ),
    );

    testWidgets('sem internet ao abrir: botão Tentar de novo carrega', (
      tester,
    ) async {
      final expenses = _Controlled<Expense>();
      await tester.pumpWidget(app(_repo(expenses: expenses)));
      await tester.pump();

      expenses.last.addError(ClientException('sem rede'));
      await _pumpFew(tester);
      expect(find.textContaining('Sem conexão com a internet'), findsOneWidget);
      expect(find.text('Tentar de novo'), findsOneWidget);

      // O botão assina a tabela de novo na hora.
      final before = expenses.controllers.length;
      await tester.tap(find.text('Tentar de novo'));
      await tester.pump();
      expect(expenses.controllers.length, greaterThan(before));
      expenses.last.add(const []);
      await _pumpFew(tester);
      expect(find.text('despesas: 0'), findsOneWidget);
      expect(find.text('Tentar de novo'), findsNothing);
    });

    testWidgets(
      '3G fraco ao abrir: avisa sem internet, não "algo deu errado"',
      (tester) async {
        final expenses = _Controlled<Expense>();
        await tester.pumpWidget(app(_repo(expenses: expenses)));
        await tester.pump();

        expenses.last.addError(
          const RealtimeSubscribeException(RealtimeSubscribeStatus.timedOut),
        );
        await _pumpFew(tester);
        expect(
          find.textContaining('Sem conexão com a internet'),
          findsOneWidget,
        );
        expect(find.textContaining('Algo deu errado'), findsNothing);
        expect(find.text('Tentar de novo'), findsOneWidget);
      },
    );

    testWidgets('queda depois de carregar mantém a tela', (tester) async {
      final expenses = _Controlled<Expense>();
      await tester.pumpWidget(app(_repo(expenses: expenses)));
      await tester.pump();
      expenses.last.add(const []);
      await _pumpFew(tester);
      expect(find.text('despesas: 0'), findsOneWidget);

      expenses.last.addError(Exception('channelError'));
      await _pumpFew(tester);
      expect(find.text('despesas: 0'), findsOneWidget);
      expect(find.text('Tentar de novo'), findsNothing);
    });
  });

  group('câmera', () {
    test('Windows e Linux não têm leitor pela câmera', () {
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      expect(hasCameraScanner, isFalse);
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      expect(hasCameraScanner, isFalse);
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      expect(hasCameraScanner, isTrue);
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      expect(hasCameraScanner, isTrue);
    });

    testWidgets('no Windows o código é digitado, sem abrir a câmera', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      String? result;
      await tester.pumpWidget(
        MaterialApp(
          theme: SpendleColors.byId('musgo_lima').toThemeData(),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async =>
                    result = await scanCode(context, ScanKind.barcode),
                child: const Text('ler'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('ler'));
      await tester.pumpAndSettle();
      expect(find.byType(ScannerScreen), findsNothing);
      expect(find.text('Número do código de barras:'), findsOneWidget);

      await tester.enterText(find.byType(EditableText), '7891000100103');
      await tester.tap(find.text('Usar'));
      await tester.pumpAndSettle();
      expect(result, '7891000100103');
      debugDefaultTargetPlatformOverride = null;
    });
  });
}
