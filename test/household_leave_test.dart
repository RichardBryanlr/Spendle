import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendle/core/year_month.dart';
import 'package:spendle/data/models/models.dart';
import 'package:spendle/data/repositories/household_actions.dart';
import 'package:spendle/data/repositories/memory_table_repository.dart';
import 'package:spendle/data/repositories/spendle_repository.dart';

import 'usability_test.dart' show openPhone;

/// Sair de uma casa sem perder as próprias contas (no banco, migração 0019;
/// aqui, o modo em memória segue as mesmas regras).
void main() {
  final now = YearMonth.now();

  group('padrão de cada conta ao sair', () {
    test('conta de outra pessoa fica na casa', () {
      expect(
        defaultLeaveChoice(mine: false, onMyCard: false, hasEnd: true),
        LeaveChoice.house,
      );
    });

    test('no meu cartão vai só comigo; com fim, nós dois; sem fim, casa', () {
      expect(
        defaultLeaveChoice(mine: true, onMyCard: true, hasEnd: true),
        LeaveChoice.mine,
      );
      expect(
        defaultLeaveChoice(mine: true, onMyCard: false, hasEnd: true),
        LeaveChoice.both,
      );
      expect(
        defaultLeaveChoice(mine: true, onMyCard: false, hasEnd: false),
        LeaveChoice.house,
      );
    });

    test('parcela que já terminou não está mais rolando', () {
      final old = Expense(
        id: 'x',
        name: 'Geladeira',
        amountCents: 100,
        startMonth: now.addMonths(-6),
        installments: 3,
      );
      final running = Expense(
        id: 'y',
        name: 'Sofá',
        amountCents: 100,
        startMonth: now.addMonths(-2),
        installments: 10,
      );
      expect(householdExpenseStillRunning(old, now), isFalse);
      expect(householdExpenseStillRunning(running, now), isTrue);
    });
  });

  group('sair da casa (em memória)', () {
    late MemoryTableRepository<Household> households;
    late MemoryTableRepository<HouseholdMember> members;
    late MemoryTableRepository<Expense> expenses;
    late MemoryTableRepository<OneOffExpense> oneOffs;
    late MemoryHouseholdActions actions;
    late String house;

    setUp(() async {
      households = MemoryTableRepository();
      members = MemoryTableRepository();
      expenses = MemoryTableRepository();
      oneOffs = MemoryTableRepository();
      actions = MemoryHouseholdActions(
        households: households,
        members: members,
        expenses: expenses,
        oneOffs: oneOffs,
        userId: 'lara',
      );
      house = await actions.create('Nosso apê', 'Lara');
      final code = (await households.watchAll().first).single.inviteCode;
      actions.userId = 'theo';
      await actions.join(code, 'Theo');
      actions.userId = 'lara';
      for (final e in [
        Expense(
          id: 'sofa',
          name: 'Sofá',
          amountCents: 30000,
          startMonth: now.addMonths(-2),
          installments: 10,
          cardId: 'cartao-lara',
          householdId: house,
          createdBy: 'lara',
        ),
        Expense(
          id: 'aluguel',
          name: 'Aluguel',
          amountCents: 200000,
          startMonth: now.addMonths(-12),
          householdId: house,
          createdBy: 'lara',
        ),
        Expense(
          id: 'tv',
          name: 'TV',
          amountCents: 25000,
          startMonth: now,
          installments: 12,
          cardId: 'cartao-theo',
          householdId: house,
          createdBy: 'theo',
        ),
      ]) {
        await expenses.upsert(e);
      }
      await oneOffs.upsert(
        OneOffExpense(
          id: 'mercado',
          month: now,
          name: 'Mercado',
          amountCents: 40000,
          householdId: house,
          createdBy: 'lara',
        ),
      );
    });

    Future<List<Expense>> named(String name) async =>
        (await expenses.watchAll().first).where((e) => e.name == name).toList();

    test(
      'sem escolher: leva cópia das parcelas; o resto fica na casa',
      () async {
        await actions.leave(house);
        final sofa = await named('Sofá');
        expect(sofa, hasLength(2));
        final mine = sofa.singleWhere((e) => e.householdId == null);
        expect(mine.createdBy, 'lara');
        expect(mine.cardId, 'cartao-lara');
        expect(mine.installments, 10);
        expect(
          sofa.singleWhere((e) => e.householdId == house).createdBy,
          'theo',
        );
        // Aluguel (sem fim) fica na casa, agora no nome do Theo.
        final aluguel = (await named('Aluguel')).single;
        expect(aluguel.householdId, house);
        expect(aluguel.createdBy, 'theo');
        // Avulso deste mês: cópia.
        final mercado = (await oneOffs.watchAll().first).where(
          (o) => o.householdId == null,
        );
        expect(mercado.single.createdBy, 'lara');
        // Conta do Theo: nada muda.
        expect((await named('TV')).single.householdId, house);
      },
    );

    test('escolhas: só comigo tira da casa; conta do outro só copia', () async {
      await actions.leave(
        house,
        choices: {
          'sofa': LeaveChoice.mine,
          'aluguel': LeaveChoice.both,
          'tv': LeaveChoice.mine,
          'mercado': LeaveChoice.house,
        },
      );
      final sofa = (await named('Sofá')).single;
      expect(sofa.householdId, isNull);
      expect(sofa.createdBy, 'lara');
      expect(await named('Aluguel'), hasLength(2));
      // A TV continua na casa (é do Theo) e a Lara leva uma cópia sem o
      // cartão dele.
      final tv = await named('TV');
      expect(tv, hasLength(2));
      expect(tv.singleWhere((e) => e.householdId == house).createdBy, 'theo');
      final copy = tv.singleWhere((e) => e.householdId == null);
      expect(copy.createdBy, 'lara');
      expect(copy.cardId, isNull);
      expect((await oneOffs.watchAll().first).single.householdId, house);
    });

    test('o último a sair fica com as contas, como pessoais', () async {
      await actions.leave(house);
      actions.userId = 'theo';
      await actions.leave(house);
      expect(await households.watchAll().first, isEmpty);
      final inHouses = (await expenses.watchAll().first).where(
        (e) => e.householdId != null,
      );
      expect(inHouses, isEmpty);
      expect(
        (await named('TV')).single.createdBy,
        'theo',
        reason: 'a TV fica com o Theo',
      );
    });
  });

  testWidgets('sair da casa pergunta o destino de cada conta que ainda rola', (
    tester,
  ) async {
    final repo = await openPhone(tester);
    final house = await _houseWithBills(repo, now);

    await tester.tap(find.text('Ajustes'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Casas compartilhadas'),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    // Traz a linha para o meio: na beirada de baixo ela fica atrás da
    // barra de abas.
    await Scrollable.ensureVisible(
      tester.element(find.text('Casas compartilhadas')),
      alignment: 0.5,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Casas compartilhadas'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Sair da casa'),
      100,
      scrollable: find.byType(Scrollable).last,
    );
    // No meio da tela, longe da beirada de baixo.
    await Scrollable.ensureVisible(
      tester.element(find.text('Sair da casa')),
      alignment: 0.5,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sair da casa'));
    await tester.pumpAndSettle();

    expect(find.text('Sair da casa "Nosso apê"?'), findsOneWidget);
    expect(find.text('Contas que você lançou'), findsOneWidget);
    expect(find.text('Contas dos outros'), findsOneWidget);
    // Parcela no meu cartão vai só comigo; o aluguel fica na casa; a conta
    // do outro fica na casa; a geladeira (já terminou) nem aparece.
    expect(find.text('Sofá'), findsOneWidget);
    expect(find.text('Geladeira'), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('leave-sofa')),
        matching: find.text('Só comigo'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('leave-tv')),
        matching: find.text('Fica na casa'),
      ),
      findsOneWidget,
    );
    expect(find.textContaining('lançada por Theo'), findsOneWidget);

    // Copia a TV do Theo para mim.
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('leave-tv')),
        matching: find.text('Fica na casa'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Copiar para mim').last);
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Sair'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sair'));
    await tester.pumpAndSettle();

    final all = await repo.expenses.watchAll().first;
    expect(
      all.singleWhere((e) => e.id == 'sofa').householdId,
      isNull,
      reason: 'o sofá saiu da casa comigo',
    );
    expect(
      all.where((e) => e.name == 'TV' && e.householdId == null),
      hasLength(1),
      reason: 'cópia da TV para mim',
    );
    expect(all.singleWhere((e) => e.id == 'tv').householdId, house);
    expect(all.singleWhere((e) => e.id == 'aluguel').householdId, house);
    expect(
      (await repo.members.watchAll().first).where((m) => m.userId == 'local'),
      isEmpty,
    );
  });
}

/// Casa com a pessoa do app ('local') e o Theo, e contas dos dois.
Future<String> _houseWithBills(SpendleRepository repo, YearMonth now) async {
  final house = await repo.householdActions.create('Nosso apê', 'Eu');
  await repo.members.upsert(
    HouseholdMember(
      id: 'm-theo',
      householdId: house,
      userId: 'theo',
      displayName: 'Theo',
    ),
  );
  await repo.cards.upsert(const SpendleCard(id: 'meu-cartao', name: 'Meu'));
  for (final e in [
    Expense(
      id: 'sofa',
      name: 'Sofá',
      amountCents: 30000,
      startMonth: now.addMonths(-2),
      installments: 10,
      cardId: 'meu-cartao',
      householdId: house,
    ),
    Expense(
      id: 'aluguel',
      name: 'Aluguel da casa',
      amountCents: 200000,
      startMonth: now.addMonths(-12),
      householdId: house,
    ),
    Expense(
      id: 'geladeira',
      name: 'Geladeira',
      amountCents: 50000,
      startMonth: now.addMonths(-8),
      installments: 3,
      householdId: house,
    ),
    Expense(
      id: 'tv',
      name: 'TV',
      amountCents: 25000,
      startMonth: now,
      installments: 12,
      householdId: house,
      createdBy: 'theo',
    ),
  ]) {
    await repo.expenses.upsert(e);
  }
  return house;
}
