import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendle/app.dart';
import 'package:spendle/core/year_month.dart';
import 'package:spendle/data/models/models.dart';
import 'package:spendle/data/repositories/account_repository.dart';
import 'package:spendle/data/repositories/spendle_repository.dart';
import 'package:spendle/features/notifications/notification_bridge.dart';
import 'package:spendle/features/notifications/notification_purchases.dart';
import 'package:spendle/features/settings/privacy.dart';
import 'package:spendle/state/providers.dart';

class _Bridge implements NotificationBridge {
  _Bridge({this.broken = false});

  final bool broken;
  bool? enabled;
  int drained = 0;

  @override
  bool get supported => true;

  @override
  Future<bool> hasAccess() async => true;

  @override
  Future<void> openAccessSettings() async {}

  @override
  Future<void> configure({
    required bool enabled,
    required List<String> packages,
  }) async {
    if (broken) throw StateError('canal fechado');
    this.enabled = enabled;
  }

  @override
  Future<List<RawNotification>> drain() async {
    drained++;
    return const [];
  }
}

void main() {
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await initializeDateFormatting('pt_BR');
  });
  setUp(
    () => SharedPreferences.setMockInitialValues({
      'tutorial.welcome_seen': true,
      'tutorial.about_you_seen': true,
      'tutorial.intros_seen': [
        'home',
        'shopping',
        'vouchers',
        'settings',
        'plan',
        'goals',
        'households',
        'financing',
        'cards',
        'billImport',
      ],
    }),
  );

  test('endereços da política e dos termos saem do site publicado', () {
    expect(privacyPolicyUrl(''), '');
    expect(termsUrl(''), '');
    expect(
      privacyPolicyUrl('https://exemplo.github.io/Spendle/'),
      'https://exemplo.github.io/Spendle/privacidade.html',
    );
    expect(
      termsUrl('https://exemplo.github.io/Spendle'),
      'https://exemplo.github.io/Spendle/termos.html',
    );
  });

  test('nome do arquivo leva a data', () {
    expect(
      exportFileName(DateTime(2027, 3, 9)),
      'spendle-dados-2027-03-09.json',
    );
  });

  test('o arquivo junta a conta e o que só existe no aparelho', () {
    final text = buildExportJson(
      {
        'formato': 'spendle-dados-v1',
        'expenses': [
          {'name': 'Luz'},
        ],
      },
      [
        {'name': 'PADARIA'},
      ],
    );
    final data = jsonDecode(text) as Map<String, dynamic>;
    expect(data['expenses'], hasLength(1));
    expect(data['aparelho']['compras_das_notificacoes'][0]['name'], 'PADARIA');
  });

  test('modo demonstração: exporta as tabelas e não exclui conta', () async {
    final repo = SpendleRepository.memory();
    await repo.expenses.upsert(
      const Expense(
        id: 'luz',
        name: 'Luz',
        amountCents: 15000,
        startMonth: YearMonth(2026, 12),
      ),
    );
    final data = await repo.account.exportData();
    expect(data['formato'], 'spendle-dados-v1');
    expect((data['expenses'] as List).single['name'], 'Luz');
    expect(data['cards'], isEmpty);
    // O arquivo inteiro vira JSON sem erro.
    expect(() => jsonEncode(data), returnsNormally);
    expect(repo.account.deleteAccount, throwsStateError);
  });

  test('sair da conta apaga as compras das notificações do aparelho', () async {
    SharedPreferences.setMockInitialValues({
      'notifications.enabled': true,
      'notifications.purchases': jsonEncode([
        {
          'id': 'p1',
          'key': 'k1',
          'bank': 'Nubank',
          'name': 'PADARIA',
          'total': 1000,
          'date': DateTime(2026, 12).millisecondsSinceEpoch,
        },
      ]),
      'notifications.seen': '{"k1": 1}',
      'idioma': 'pt',
    });
    final bridge = _Bridge();
    final container = ProviderContainer(
      overrides: [
        repositoryProvider.overrideWithValue(SpendleRepository.memory()),
        notificationBridgeProvider.overrideWithValue(bridge),
      ],
    );
    addTearDown(container.dispose);
    final store = container.read(notificationPurchasesProvider.notifier);
    expect(await store.exportDevice(), hasLength(1));

    await store.clearDevice();

    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getKeys().where((k) => k.startsWith('notifications.')),
      isEmpty,
    );
    expect(prefs.getString('idioma'), 'pt', reason: 'o resto fica');
    expect(container.read(notificationPurchasesProvider).items, isEmpty);
    expect(container.read(notificationPurchasesProvider).enabled, isFalse);
    expect(bridge.enabled, isFalse);
    expect(bridge.drained, 1);
  });

  test('a limpeza segue mesmo quando um passo falha', () async {
    final ran = <String>[];
    await runCleanup([
      () async => ran.add('a'),
      () async => throw StateError('disco cheio'),
      () async => ran.add('sair'),
    ]);
    expect(ran, ['a', 'sair']);
  });

  test(
    'apagar as compras do aparelho funciona sem o estado e com erro na ponte',
    () async {
      SharedPreferences.setMockInitialValues({
        'notifications.purchases': '[]',
        'notifications.enabled': true,
        'idioma': 'pt',
      });
      await NotificationPurchases.forgetDevice(_Bridge(broken: true));
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getKeys().where((k) => k.startsWith('notifications.')),
        isEmpty,
      );
      expect(prefs.getString('idioma'), 'pt');
    },
  );

  testWidgets('Ajustes mostra a parte de privacidade', (tester) async {
    tester.view.physicalSize = const Size(390, 844) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          repositoryProvider.overrideWithValue(SpendleRepository.memory()),
        ],
        child: const SpendleApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ajustes'));
    await tester.pumpAndSettle();
    for (final label in ['Privacidade', 'Seus dados e a conta']) {
      await tester.scrollUntilVisible(
        find.text(label),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text(label), findsOneWidget, reason: label);
    }
    await tester.tap(find.text('Seus dados e a conta'));
    await tester.pumpAndSettle();
    expect(find.text('Baixar meus dados'), findsOneWidget);
    expect(find.text('Ajudar a melhorar o Spendle'), findsOneWidget);
    // Sem login (modo demonstração) não há conta para excluir, e sem o
    // endereço do site não há links para a política.
    expect(find.text('Excluir a conta'), findsNothing);
    expect(find.text('Política de privacidade'), findsNothing);
  });

  testWidgets('excluir a conta só confirma com a palavra digitada', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          repositoryProvider.overrideWithValue(SpendleRepository.memory()),
        ],
        child: const SpendleApp(),
      ),
    );
    await tester.pumpAndSettle();
    final answer = confirmDeleteAccount(tester.element(find.text('Ajustes')));
    await tester.pumpAndSettle();
    expect(find.text('Excluir a conta?'), findsOneWidget);
    final ok = find.text('Excluir a conta');
    await tester.tap(ok);
    await tester.pumpAndSettle();
    expect(
      find.text('Excluir a conta?'),
      findsOneWidget,
      reason: 'sem a palavra, nada',
    );
    await tester.enterText(find.byType(TextField), 'excluir');
    await tester.pumpAndSettle();
    await tester.tap(ok);
    await tester.pumpAndSettle();
    expect(await answer, isTrue);
  });

  testWidgets('cancelar não exclui', (tester) async {
    tester.view.physicalSize = const Size(390, 844) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          repositoryProvider.overrideWithValue(SpendleRepository.memory()),
        ],
        child: const SpendleApp(),
      ),
    );
    await tester.pumpAndSettle();
    final answer = confirmDeleteAccount(tester.element(find.text('Ajustes')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'EXCLUIR');
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(await answer, isFalse);
  });

  test('as páginas de privacidade vão para o site e se ligam', () {
    for (final name in ['privacidade', 'termos', 'excluir-conta']) {
      final html = File('web/$name.html').readAsStringSync();
      expect(html, contains('lang="pt-BR"'), reason: name);
      // Publicadas: sem aviso de rascunho, sem lacunas entre colchetes e
      // abertas aos buscadores.
      expect(html, isNot(contains('RASCUNHO')), reason: name);
      expect(html, isNot(contains('noindex')), reason: name);
      expect(html, isNot(matches(RegExp(r'\[[A-ZÀ-Ú ,]+'))), reason: name);
    }
    final policy = File('web/privacidade.html').readAsStringSync();
    expect(policy, contains('sa-east-1'));
    expect(policy, contains('href="termos.html"'));
    expect(
      File('web/excluir-conta.html').readAsStringSync(),
      contains(deleteAccountWord),
    );
  });

  test('a palavra de confirmação é a mesma do servidor', () {
    expect(deleteAccountWord, 'EXCLUIR');
  });
}
