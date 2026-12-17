import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spendle/app.dart';
import 'package:spendle/core/goals.dart';
import 'package:spendle/core/money.dart';
import 'package:spendle/core/year_month.dart';
import 'package:spendle/data/models/models.dart';
import 'package:spendle/features/goals/goals_screen.dart';
import 'package:spendle/data/repositories/goal_actions.dart';
import 'package:spendle/data/repositories/memory_table_repository.dart';
import 'package:spendle/data/repositories/spendle_repository.dart';
import 'package:spendle/data/repositories/table_repository.dart';
import 'package:spendle/state/goals_providers.dart';
import 'package:spendle/state/providers.dart';

/// Tabela que ainda não existe no banco (migração 0008 não aplicada).
class _MissingTable<T extends Entity> implements TableRepository<T> {
  @override
  Stream<List<T>> watchAll() =>
      Stream.error(Exception('relation "public.goals" does not exist'));

  @override
  Future<void> upsert(T entity) async => throw UnimplementedError();

  @override
  Future<void> update(T entity) async => throw UnimplementedError();

  @override
  Future<void> delete(String id) async => throw UnimplementedError();
}

/// Tabela que existe, mas cuja leitura falha uma vez por outro motivo (a
/// conexão em tempo real caiu, por exemplo) e depois volta a mandar dados.
class _FlakyTable<T extends Entity> implements TableRepository<T> {
  _FlakyTable(this.rows);

  final List<T> rows;
  final controller = StreamController<List<T>>.broadcast();

  var _failed = false;

  @override
  Stream<List<T>> watchAll() {
    if (!_failed) {
      _failed = true;
      scheduleMicrotask(
        () => controller.addError(Exception('Realtime channel timed out')),
      );
    }
    return controller.stream;
  }

  @override
  Future<void> upsert(T entity) async => throw UnimplementedError();

  @override
  Future<void> update(T entity) async => throw UnimplementedError();

  @override
  Future<void> delete(String id) async => throw UnimplementedError();
}

Future<void> openApp(
  WidgetTester tester,
  SpendleRepository repo, {
  String theme = 'musgo_lima',
}) async {
  tester.view.physicalSize = const Size(390, 844) * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  await repo.settings.upsert(UserSettings(id: 'local', themeName: theme));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [repositoryProvider.overrideWithValue(repo)],
      child: const SpendleApp(),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Planejar'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Metas'));
  await tester.pumpAndSettle();
}

Finder field(String hintOrText) => find.byWidgetPredicate(
  (w) =>
      w is TextField &&
      (w.decoration?.hintText == hintOrText ||
          w.controller?.text == hintOrText),
);

void main() {
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await initializeDateFormatting('pt_BR');
  });

  final now = YearMonth(2026, 12);

  group('contas da meta', () {
    test('soma depósitos e retiradas e divide por pessoa', () {
      final p = GoalProgress.compute(
        targetCents: 10000000,
        movements: const [
          (userId: 'richard', amountCents: 500000),
          (userId: 'ana', amountCents: 300000),
          (userId: 'richard', amountCents: 200000),
          (userId: 'ana', amountCents: -100000),
        ],
        members: const ['richard', 'ana'],
        today: now,
      );
      expect(p.savedCents, 900000);
      expect(p.remainingCents, 9100000);
      expect(p.percent, 9);
      expect(p.savedBy('richard'), 700000);
      expect(p.savedBy('ana'), 200000);
      expect(p.shares.map((s) => s.userId), ['richard', 'ana']);
      expect(p.shares.first.fraction, closeTo(7 / 9, 1e-9));
      expect(p.reached, isFalse);
      expect(p.monthlyNeededCents, isNull);
    });

    test('quem já saiu continua com o que guardou, no fim da lista', () {
      final p = GoalProgress.compute(
        targetCents: 1000,
        movements: const [
          (userId: 'saiu', amountCents: 300),
          (userId: 'eu', amountCents: 100),
        ],
        members: const ['eu'],
        today: now,
      );
      expect(p.shares.map((s) => s.userId), ['eu', 'saiu']);
      expect(p.savedCents, 400);
    });

    test('quanto guardar por mês até o prazo, contando este mês', () {
      final p = GoalProgress.compute(
        targetCents: 1300000,
        movements: const [],
        targetMonth: YearMonth(2027, 12),
        today: now,
      );
      // De dez/2026 a dez/2027 são 13 depósitos.
      expect(p.monthsLeft, 12);
      expect(p.monthlyNeededCents, 100000);

      final thisMonth = GoalProgress.compute(
        targetCents: 1001,
        movements: const [(userId: 'a', amountCents: 1)],
        targetMonth: now,
        today: now,
      );
      expect(thisMonth.monthlyNeededCents, 1000);

      final rounding = GoalProgress.compute(
        targetCents: 1000,
        movements: const [],
        targetMonth: now.addMonths(2),
        today: now,
      );
      // 1000 / 3 = 333,33: arredonda para cima para não faltar.
      expect(rounding.monthlyNeededCents, 334);
    });

    test('prazo vencido, meta alcançada e meta sem valor', () {
      final late = GoalProgress.compute(
        targetCents: 1000,
        movements: const [(userId: 'a', amountCents: 400)],
        targetMonth: now.previous,
        today: now,
      );
      expect(late.overdue, isTrue);
      expect(late.monthlyNeededCents, isNull);

      final done = GoalProgress.compute(
        targetCents: 1000,
        movements: const [(userId: 'a', amountCents: 1200)],
        targetMonth: now.previous,
        today: now,
      );
      expect(done.reached, isTrue);
      expect(done.overdue, isFalse);
      expect(done.fraction, 1.0);
      expect(done.percent, 100);
      expect(done.remainingCents, 0);

      final almost = GoalProgress.compute(
        targetCents: 1000,
        movements: const [(userId: 'a', amountCents: 999)],
        today: now,
      );
      expect(almost.percent, 99);

      final noTarget = GoalProgress.compute(
        targetCents: 0,
        movements: const [],
        today: now,
      );
      expect(noTarget.fraction, 0);
      expect(noTarget.reached, isFalse);
    });

    test('retirada maior que o guardado não deixa a barra negativa', () {
      final p = GoalProgress.compute(
        targetCents: 1000,
        movements: const [(userId: 'a', amountCents: -500)],
        members: const ['a'],
        today: now,
      );
      expect(p.savedCents, -500);
      expect(p.fraction, 0);
      expect(p.shares.single.fraction, 0);
    });
  });

  group('meta conjunta (em memória)', () {
    test('criar, entrar pelo código, sair e passar a meta adiante', () async {
      final repo = SpendleRepository.memory();
      final actions = repo.goalActions as MemoryGoalActions;
      actions.userId = 'richard';
      final id = await actions.create(
        name: ' Apartamento ',
        targetCents: 30000000,
        targetMonth: YearMonth(2028, 6),
        displayName: 'Richard',
      );
      var goal = (await repo.goals.watchAll().first).single;
      expect(goal.id, id);
      expect(goal.name, 'Apartamento');
      expect(goal.createdBy, 'richard');
      expect(goal.inviteCode, matches(RegExp(r'^[A-HJ-NP-Z2-9]{10}$')));

      actions.userId = 'ana';
      await expectLater(
        actions.join('ZZZZZZZZZZ', 'Ana'),
        throwsA(isA<Exception>()),
      );
      expect(await actions.join(goal.inviteCode.toLowerCase(), 'Ana'), id);
      // Entrar de novo não duplica a pessoa.
      await actions.join(goal.inviteCode, 'Ana');
      var members = await repo.goalMembers.watchAll().first;
      expect(members.map((m) => m.userId).toSet(), {'richard', 'ana'});
      expect(members, hasLength(2));

      await repo.goalContributions.upsert(
        GoalContribution(
          id: 'c1',
          goalId: id,
          userId: 'ana',
          amountCents: 50000,
          date: DateTime(2026, 12, 10),
        ),
      );

      // Quem criou sai: a meta fica com a Ana, que passa a poder excluir.
      actions.userId = 'richard';
      await actions.leave(id);
      goal = (await repo.goals.watchAll().first).single;
      expect(goal.createdBy, 'ana');
      members = await repo.goalMembers.watchAll().first;
      expect(members.single.userId, 'ana');

      // A última pessoa sai: a meta some.
      actions.userId = 'ana';
      await actions.leave(id);
      expect(await repo.goals.watchAll().first, isEmpty);
    });

    test('o mapa da meta vai e volta igual', () {
      final g = Goal(
        id: 'g',
        name: 'Viagem',
        targetCents: 800000,
        targetMonth: YearMonth(2027, 7),
        inviteCode: 'ABC123',
        createdBy: 'u',
      );
      final back = Goal.fromMap({
        ...g.toMap(),
        'invite_code': 'ABC123',
        'created_by': 'u',
      });
      expect(back.targetMonth, YearMonth(2027, 7));
      expect(back.targetCents, 800000);
      expect(g.toMap().containsKey('invite_code'), isFalse);
      expect(
        Goal.fromMap({...g.toMap(), 'target_month': null}).targetMonth,
        isNull,
      );

      final c = GoalContribution(
        id: 'c',
        goalId: 'g',
        userId: 'u',
        amountCents: -2500,
        date: DateTime(2026, 12, 15),
        note: 'Conserto',
      );
      final cBack = GoalContribution.fromMap(c.toMap());
      expect(cBack.amountCents, -2500);
      expect(cBack.isWithdrawal, isTrue);
      expect(cBack.date, DateTime(2026, 12, 15));
      expect(cBack.note, 'Conserto');
    });
  });

  group('tela de metas', () {
    testWidgets('criar uma meta, guardar, ver a parte de cada um e retirar', (
      tester,
    ) async {
      final repo = SpendleRepository.memory();
      await openApp(tester, repo);
      expect(find.text('Guarde dinheiro para um objetivo'), findsOneWidget);

      await tester.tap(find.text('Nova meta'));
      await tester.pumpAndSettle();
      await tester.enterText(field('Apartamento'), 'Apê com a Ana');
      await tester.enterText(
        field(formatCents(0)),
        '${formatCents(0)}10000000',
      );
      final deadline = YearMonth.now().addMonths(9);
      await tester.enterText(
        field('mm/aaaa'),
        '${deadline.month.toString().padLeft(2, '0')}${deadline.year}',
      );
      await tester.pumpAndSettle();
      expect(
        find.textContaining('guarde cerca de ${formatCents(1000000)} por mês'),
        findsOneWidget,
      );
      await tester.tap(find.text('Criar'));
      await tester.pumpAndSettle();

      // Abre direto na tela da meta.
      expect(find.text('Nenhum valor guardado ainda.'), findsOneWidget);
      expect(find.text('Guardar junto com alguém'), findsOneWidget);
      final goal = (await repo.goals.watchAll().first).single;

      await tester.tap(find.text('Guardar dinheiro'));
      await tester.pumpAndSettle();
      await tester.enterText(field(formatCents(0)), '${formatCents(0)}250000');
      await tester.enterText(field('Ex.: 13º salário'), 'Salário');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.text('+ ${formatCents(250000)}'), findsOneWidget);
      expect(find.text('Salário'), findsOneWidget);
      expect(find.text('de ${formatCents(10000000)} · 2%'), findsOneWidget);

      // A namorada entra e guarda pelo celular dela.
      await repo.goalMembers.upsert(
        GoalMember(
          id: 'm-ana',
          goalId: goal.id,
          userId: 'ana',
          displayName: 'Ana',
        ),
      );
      await repo.goalContributions.upsert(
        GoalContribution(
          id: 'c-ana',
          goalId: goal.id,
          userId: 'ana',
          amountCents: 750000,
          date: DateTime.now(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Com Ana'), findsOneWidget);
      expect(find.text('de ${formatCents(10000000)} · 10%'), findsOneWidget);
      expect(find.text('Quanto cada um guardou'), findsOneWidget);
      expect(find.text(formatCents(750000)), findsOneWidget);
      expect(find.text('Guardar junto com alguém'), findsNothing);
      expect(
        find.textContaining('vocês chegam lá em ${deadline.longLabel()}'),
        findsOneWidget,
      );

      // O valor da Ana não abre para edição; só o que é seu.
      await tester.ensureVisible(find.text('+ ${formatCents(750000)}'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('+ ${formatCents(750000)}'));
      await tester.pumpAndSettle();
      expect(find.text('Editar valor'), findsNothing);

      // Retirar fica no menu.
      await tester.tap(find.byTooltip('Mais opções'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Retirar dinheiro'));
      await tester.pumpAndSettle();
      expect(find.text('Retirar de Apê com a Ana'), findsOneWidget);
      await tester.enterText(field(formatCents(0)), '${formatCents(0)}50000');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      final saved = await repo.goalContributions.watchAll().first;
      expect(saved.where((c) => c.amountCents == -50000), hasLength(1));
      expect(find.text('de ${formatCents(10000000)} · 9%'), findsOneWidget);

      // Com mais de três valores, os antigos ficam em "Ver todos".
      await repo.goalContributions.upsert(
        GoalContribution(
          id: 'c-velho',
          goalId: goal.id,
          userId: 'local',
          amountCents: 100,
          date: DateTime(2020),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('+ ${formatCents(100)}'), findsNothing);
      await tester.ensureVisible(find.text('Ver todos (4)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ver todos (4)'));
      await tester.pumpAndSettle();
      expect(find.text('+ ${formatCents(100)}'), findsOneWidget);

      // Apagar a retirada: toque no valor, depois em "Apagar este valor".
      final withdrawal = find.text('− ${formatCents(50000)}');
      await tester.ensureVisible(withdrawal);
      await tester.pumpAndSettle();
      await tester.tap(withdrawal);
      await tester.pumpAndSettle();
      expect(find.text('Editar valor'), findsOneWidget);
      await tester.tap(find.text('Apagar este valor'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Excluir').last);
      await tester.pumpAndSettle();
      expect(
        (await repo.goalContributions.watchAll().first).map((c) => c.id),
        unorderedEquals([isNot('c-ana'), 'c-ana', 'c-velho']),
      );
      expect(find.text('− ${formatCents(50000)}'), findsNothing);

      // Na lista, a meta aparece só com o essencial.
      await tester.tap(find.byTooltip('Voltar').last);
      await tester.pumpAndSettle();
      expect(find.text('Apê com a Ana'), findsOneWidget);
      expect(find.text('10%'), findsOneWidget);
      expect(
        find.text(
          '${formatCents(1000100)} de ${formatCents(10000000)}',
          findRichText: true,
        ),
        findsOneWidget,
      );
      expect(find.text('Guardar dinheiro'), findsNothing);

      // Tocar no cartão abre a meta de novo.
      await tester.tap(find.text('Apê com a Ana'));
      await tester.pumpAndSettle();
      expect(find.text('Quanto cada um guardou'), findsOneWidget);
    });

    testWidgets('meta com outra pessoa mostra o código, sem precisar de casa', (
      tester,
    ) async {
      final repo = SpendleRepository.memory();
      await openApp(tester, repo);
      expect(find.textContaining('mesmo sem morar junto'), findsOneWidget);

      await tester.tap(find.text('Nova meta'));
      await tester.pumpAndSettle();
      await tester.enterText(field('Apartamento'), 'Viagem com o Theo');
      await tester.enterText(field(formatCents(0)), '${formatCents(0)}1500000');
      expect(find.text('Só eu'), findsOneWidget);
      await tester.tap(find.text('Com outra pessoa'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Ela vê só esta meta, não as suas despesas.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Criar'));
      await tester.pumpAndSettle();

      // Logo depois de criar, aparece o código para mandar ao Theo.
      final goal = (await repo.goals.watchAll().first).single;
      expect(find.text('Convidar alguém'), findsOneWidget);
      expect(find.text(goal.inviteCode), findsOneWidget);
      expect(find.text(goalPrivacyText()), findsOneWidget);
      expect(await repo.households.watchAll().first, isEmpty);
      await tester.tap(find.text('Fechar'));
      await tester.pumpAndSettle();
      expect(find.text('Nenhum valor guardado ainda.'), findsOneWidget);

      // Quem entra com código fica sabendo o que passa a ver.
      await tester.tap(find.byTooltip('Voltar').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Entrar com código'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('As despesas de cada um continuam separadas.'),
        findsOneWidget,
      );
    });

    testWidgets('quem não mora junto é levado das casas para as metas', (
      tester,
    ) async {
      final repo = SpendleRepository.memory();
      tester.view.physicalSize = const Size(390, 844) * 2;
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await repo.settings.upsert(
        UserSettings(id: 'local', themeName: 'musgo_lima'),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [repositoryProvider.overrideWithValue(repo)],
          child: const SpendleApp(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ajustes'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Casas compartilhadas'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Não moram juntos?'), findsOneWidget);
      await tester.tap(find.text('Abrir metas'));
      await tester.pumpAndSettle();
      expect(find.text('Nova meta'), findsOneWidget);
    });

    testWidgets('meta só minha abre direto, sem convite', (tester) async {
      final repo = SpendleRepository.memory();
      await openApp(tester, repo);
      await tester.tap(find.text('Nova meta'));
      await tester.pumpAndSettle();
      await tester.enterText(field(formatCents(0)), '${formatCents(0)}100000');
      await tester.tap(find.text('Criar'));
      await tester.pumpAndSettle();
      expect(find.text('Copiar código'), findsNothing);
      expect(find.text('Nenhum valor guardado ainda.'), findsOneWidget);
    });

    testWidgets('tema escuro e meta alcançada', (tester) async {
      final repo = SpendleRepository.memory();
      final id = await repo.goalActions.create(
        name: 'Viagem',
        targetCents: 500000,
        displayName: 'Richard',
      );
      await repo.goalContributions.upsert(
        GoalContribution(
          id: 'c',
          goalId: id,
          userId: 'local',
          amountCents: 500000,
          date: DateTime.now(),
        ),
      );
      await openApp(tester, repo, theme: 'darkmode');
      expect(find.text('Viagem'), findsOneWidget);
      expect(find.text('Alcançada'), findsOneWidget);
      await tester.tap(find.text('Viagem'));
      await tester.pumpAndSettle();
      expect(
        find.text('de ${formatCents(500000)} · alcançada'),
        findsOneWidget,
      );
      expect(find.text('Você chegou lá! Parabéns.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('sem a migração 0008 a tela avisa em vez de travar', (
      tester,
    ) async {
      final mem = SpendleRepository.memory();
      final repo = SpendleRepository(
        settings: mem.settings,
        expenses: mem.expenses,
        oneOffs: mem.oneOffs,
        vouchers: mem.vouchers,
        voucherExpenses: mem.voucherExpenses,
        shoppingItems: mem.shoppingItems,
        extraIncomes: mem.extraIncomes,
        cards: mem.cards,
        households: mem.households,
        members: mem.members,
        products: mem.products,
        financings: MemoryTableRepository(),
        householdActions: mem.householdActions,
        goals: _MissingTable(),
        goalMembers: _MissingTable(),
        goalContributions: _MissingTable(),
      );
      await openApp(tester, repo);
      expect(find.text('Metas ainda não ativadas'), findsOneWidget);
      await tester.tap(find.text('Nova meta'));
      await tester.pumpAndSettle();
      expect(
        find.text('As metas ainda não foram ativadas no servidor do Spendle.'),
        findsOneWidget,
      );
      expect(find.text('Quanto quer juntar:'), findsNothing);
    });

    testWidgets('um erro que não é de tabela faltando não diz que as metas '
        'não foram ativadas', (tester) async {
      final mem = SpendleRepository.memory();
      final goals = _FlakyTable<Goal>(const [
        Goal(id: 'g', name: 'Apê', targetCents: 100000, inviteCode: 'ABC'),
      ]);
      final members = _FlakyTable<GoalMember>(const [
        GoalMember(id: 'm', goalId: 'g', userId: 'local', displayName: 'Eu'),
      ]);
      final contributions = _FlakyTable<GoalContribution>(const []);
      final repo = SpendleRepository(
        settings: mem.settings,
        expenses: mem.expenses,
        oneOffs: mem.oneOffs,
        vouchers: mem.vouchers,
        voucherExpenses: mem.voucherExpenses,
        shoppingItems: mem.shoppingItems,
        extraIncomes: mem.extraIncomes,
        cards: mem.cards,
        households: mem.households,
        members: mem.members,
        products: mem.products,
        financings: MemoryTableRepository(),
        householdActions: mem.householdActions,
        goals: goals,
        goalMembers: members,
        goalContributions: contributions,
      );
      await openApp(tester, repo);
      expect(find.text('Metas ainda não ativadas'), findsNothing);
      expect(find.text('Tentar de novo'), findsOneWidget);

      goals.controller.add(goals.rows);
      members.controller.add(members.rows);
      contributions.controller.add(contributions.rows);
      await tester.pumpAndSettle();
      expect(find.text('Metas ainda não ativadas'), findsNothing);
      expect(find.text('Apê'), findsOneWidget);
    });

    test('a visão da meta junta participantes e valores', () {
      final view = buildGoalView(
        const Goal(id: 'g', name: 'Apê', targetCents: 1000),
        const [
          GoalMember(id: '1', goalId: 'g', userId: 'b', displayName: 'Bia'),
          GoalMember(id: '2', goalId: 'g', userId: 'a', displayName: 'Ana'),
          GoalMember(id: '3', goalId: 'outra', userId: 'c'),
        ],
        [
          GoalContribution(
            id: 'x',
            goalId: 'g',
            userId: 'a',
            amountCents: 300,
            date: DateTime(2026, 12, 1),
          ),
          GoalContribution(
            id: 'y',
            goalId: 'outra',
            userId: 'c',
            amountCents: 999,
            date: DateTime(2026, 12, 1),
          ),
        ],
        today: now,
      );
      expect(view.isJoint, isTrue);
      expect(view.members.map((m) => m.displayName), ['Ana', 'Bia']);
      expect(view.progress.savedCents, 300);
      expect(view.nameOf('a'), 'Ana');
      expect(view.hasMember('c'), isFalse);
    });
  });
}
