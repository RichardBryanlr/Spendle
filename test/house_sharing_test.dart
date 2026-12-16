import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spendle/core/year_month.dart';
import 'package:spendle/data/models/models.dart';
import 'package:spendle/data/repositories/household_actions.dart';
import 'package:spendle/data/repositories/household_sharing.dart';
import 'package:spendle/data/repositories/spendle_repository.dart';

import 'usability_test.dart' show openPhone;

/// Escolher o que a casa vê (no banco, migração 0021; aqui, o modo em
/// memória segue as mesmas regras).
void main() {
  final now = YearMonth.now();

  group('levar para a casa e trazer de volta (em memória)', () {
    late SpendleRepository repo;
    late MemoryHouseholdActions actions;
    late String house;

    setUp(() async {
      repo = SpendleRepository.memory();
      actions = repo.householdActions as MemoryHouseholdActions;
      house = await _homeWithMom(repo);
    });

    test('o vale vai com os gastos e volta com os da mãe', () async {
      await repo.sharing.move(SharedKind.voucher, 'vr', house);
      expect((await repo.vouchers.watchAll().first).single.householdId, house);
      expect(
        (await repo.voucherExpenses.watchAll().first).map((e) => e.householdId),
        everyElement(house),
      );

      // A mãe usa o vale.
      await repo.voucherExpenses.upsert(
        VoucherExpense(
          id: 'gasto-mae',
          month: now,
          date: DateTime.now(),
          category: 'Mercado',
          name: 'Compra da mãe',
          amountCents: 5000,
          voucherId: 'vr',
          householdId: house,
          userId: 'mae',
        ),
      );

      // Só o dono tira da casa.
      actions.userId = 'mae';
      await expectLater(
        repo.sharing.move(SharedKind.voucher, 'vr', null),
        throwsA(isA<Exception>()),
      );
      actions.userId = 'local';

      await repo.sharing.move(SharedKind.voucher, 'vr', null);
      final spent = await repo.voucherExpenses.watchAll().first;
      expect(spent.map((e) => e.householdId), everyElement(isNull));
      expect(
        spent.singleWhere((e) => e.id == 'gasto-mae').userId,
        'local',
        reason: 'o gasto da mãe fica com o dono do vale',
      );
    });

    test('a lista vai com os itens e a conta do carro entra na casa', () async {
      await repo.sharing.move(SharedKind.market, 'atacadao', house);
      await repo.sharing.move(SharedKind.expense, 'seguro', house);
      expect(
        (await repo.shoppingItems.watchAll().first).map((i) => i.householdId),
        everyElement(house),
      );
      final bills = await repo.expenses.watchAll().first;
      expect(bills.singleWhere((e) => e.id == 'seguro').householdId, house);
      expect(
        bills.singleWhere((e) => e.id == 'academia').householdId,
        isNull,
        reason: 'o que não foi ligado continua pessoal',
      );
    });

    test('ninguém tira da casa a conta de outra pessoa', () async {
      await expectLater(
        repo.sharing.move(SharedKind.expense, 'luz', null),
        throwsA(isA<Exception>()),
      );
    });
  });

  testWidgets('"O que a casa vê" liga e desliga o que vai para a casa', (
    tester,
  ) async {
    final repo = await openPhone(tester);
    final house = await _homeWithMom(repo);

    await tester.tap(find.text('Ajustes'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Casas compartilhadas'),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await Scrollable.ensureVisible(
      tester.element(find.text('Casas compartilhadas')),
      alignment: 0.5,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Casas compartilhadas'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('O que a casa vê'),
      100,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.text('O que a casa vê'));
    await tester.pumpAndSettle();

    expect(find.textContaining('vê só o que estiver ligado'), findsOneWidget);
    expect(find.text('VR'), findsOneWidget);
    expect(find.text('Atacadão'), findsOneWidget);
    expect(find.text('Seguro do carro'), findsOneWidget);
    expect(find.text('Academia'), findsOneWidget);
    // A conta da mãe aparece ligada e travada.
    expect(find.textContaining('de Mãe'), findsOneWidget);
    final luz = tester.widget<Switch>(
      find.descendant(
        of: find.byKey(const ValueKey('share-luz')),
        matching: find.byType(Switch),
      ),
    );
    expect(luz.value, isTrue);
    expect(luz.onChanged, isNull);

    // Liga o vale: pergunta antes, porque os gastos vão junto.
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('share-vr')),
        matching: find.byType(Switch),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Compartilhar o vale "VR"?'), findsOneWidget);
    await tester.tap(find.text('Compartilhar'));
    await tester.pumpAndSettle();
    expect((await repo.vouchers.watchAll().first).single.householdId, house);

    // Liga a conta do carro: vai direto.
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('share-seguro')),
      100,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('share-seguro')),
        matching: find.byType(Switch),
      ),
    );
    await tester.pumpAndSettle();
    final bills = await repo.expenses.watchAll().first;
    expect(bills.singleWhere((e) => e.id == 'seguro').householdId, house);
    expect(bills.singleWhere((e) => e.id == 'academia').householdId, isNull);

    // Desliga o vale: volta a ser só meu.
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('share-vr')),
      -100,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('share-vr')),
        matching: find.byType(Switch),
      ),
    );
    await tester.pumpAndSettle();
    expect((await repo.vouchers.watchAll().first).single.householdId, isNull);
  });
}

/// Casa da pessoa do app ('local') com a mãe. O pessoal: vale com um gasto,
/// lista do Atacadão, seguro do carro e academia. Da mãe, na casa: a luz.
Future<String> _homeWithMom(SpendleRepository repo) async {
  final now = YearMonth.now();
  final house = await repo.householdActions.create('Casa', 'Richard');
  await repo.members.upsert(
    HouseholdMember(
      id: 'm-mae',
      householdId: house,
      userId: 'mae',
      displayName: 'Mãe',
    ),
  );
  await repo.vouchers.upsert(
    const Voucher(id: 'vr', name: 'VR', amountCents: 80000, createdBy: 'local'),
  );
  await repo.voucherExpenses.upsert(
    VoucherExpense(
      id: 'gasto-1',
      month: now,
      date: DateTime.now(),
      category: 'Mercado',
      name: 'Compra',
      amountCents: 15000,
      voucherId: 'vr',
    ),
  );
  await repo.markets.upsert(const Market(id: 'atacadao', name: 'Atacadão'));
  await repo.shoppingItems.upsert(
    ShoppingItem(id: 'arroz', month: now, name: 'Arroz', marketId: 'atacadao'),
  );
  for (final e in [
    Expense(
      id: 'seguro',
      name: 'Seguro do carro',
      amountCents: 30000,
      startMonth: now,
    ),
    Expense(
      id: 'academia',
      name: 'Academia',
      amountCents: 12000,
      startMonth: now,
    ),
    Expense(
      id: 'luz',
      name: 'Luz',
      amountCents: 18000,
      startMonth: now,
      householdId: house,
      createdBy: 'mae',
    ),
  ]) {
    await repo.expenses.upsert(e);
  }
  return house;
}
