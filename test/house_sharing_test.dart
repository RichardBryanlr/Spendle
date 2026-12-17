import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spendle/core/year_month.dart';
import 'package:spendle/data/models/models.dart';
import 'package:spendle/data/repositories/household_actions.dart';
import 'package:spendle/data/repositories/household_sharing.dart';
import 'package:spendle/data/repositories/spendle_repository.dart';
import 'package:spendle/state/providers.dart';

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

  group('casa sem divisão', () {
    test('casa nova começa sem divisão', () async {
      final repo = SpendleRepository.memory();
      final id = await repo.householdActions.create('Casa', 'Richard');
      final h = (await repo.households.watchAll().first).singleWhere(
        (h) => h.id == id,
      );
      expect(h.splitMode, SplitMode.none);
    });

    test('cada um paga o que lançou na casa', () {
      const casa = Household(
        id: 'h',
        name: 'Casa',
        inviteCode: 'X',
        splitMode: SplitMode.none,
      );
      final d = SpendleData(
        userId: 'filho',
        settings: const UserSettings(id: 'filho'),
        expenses: [
          Expense(
            id: 'ap',
            name: 'Apartamento',
            amountCents: 200000,
            startMonth: now,
            householdId: 'h',
            createdBy: 'filho',
          ),
          Expense(
            id: 'net',
            name: 'Internet',
            amountCents: 10000,
            startMonth: now,
            householdId: 'h',
            createdBy: 'filho',
          ),
          Expense(
            id: 'gas',
            name: 'Gás',
            amountCents: 12000,
            startMonth: now,
            householdId: 'h',
            createdBy: 'mae',
          ),
        ],
        oneOffs: [
          OneOffExpense(
            id: 'farmacia',
            name: 'Farmácia',
            amountCents: 5000,
            month: now,
            householdId: 'h',
            createdBy: 'mae',
          ),
        ],
        vouchers: const [],
        voucherExpenses: const [],
        extras: const [],
        cards: const [],
        households: const [casa],
        members: const [
          HouseholdMember(
            id: 'm1',
            householdId: 'h',
            userId: 'filho',
            displayName: 'Richard',
          ),
          HouseholdMember(
            id: 'm2',
            householdId: 'h',
            userId: 'mae',
            displayName: 'Mãe',
          ),
        ],
        products: const [],
      );
      final split = d.splitOf(casa, now);
      expect(split.totalCents, 227000);
      expect(split.shareOf('filho'), 210000);
      expect(split.shareOf('mae'), 17000);
      expect(d.myHouseholdShare(now), 210000);
    });
  });

  testWidgets(
    '"Compartilhar com a casa" liga e desliga o que vai para a casa',
    (tester) async {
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
        find.text('Compartilhar com a casa'),
        100,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(find.text('Compartilhar com a casa'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Escolha o que você divide'), findsOneWidget);
      // Os itens começam recolhidos dentro de cada tipo.
      expect(find.text('VR'), findsNothing);
      for (final kind in ['voucher', 'market', 'expense']) {
        final header = find.byKey(ValueKey('share-cat-$kind'));
        await tester.scrollUntilVisible(
          header,
          100,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.tap(
          find.descendant(of: header, matching: find.byType(Icon)),
        );
        await tester.pumpAndSettle();
      }
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('share-cat-voucher')),
        -100,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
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
    },
  );

  testWidgets('a chave do tipo leva e traz todos os itens dele', (
    tester,
  ) async {
    final repo = await openPhone(tester);
    final house = await _homeWithMom(repo);
    await repo.markets.upsert(const Market(id: 'assai', name: 'Assaí'));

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
      find.text('Compartilhar com a casa'),
      100,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.text('Compartilhar com a casa'));
    await tester.pumpAndSettle();

    Finder catSwitch(String kind) => find.descendant(
      of: find.byKey(ValueKey('share-cat-$kind')),
      matching: find.byType(Switch),
    );

    // Liga todas as listas de uma vez: pergunta antes, dizendo quais.
    await tester.tap(catSwitch('market'));
    await tester.pumpAndSettle();
    expect(
      find.text('Levar 2 itens de "Listas de compras" para a casa?'),
      findsOneWidget,
    );
    expect(find.textContaining('Assaí, Atacadão'), findsOneWidget);
    await tester.tap(find.text('Levar para a casa'));
    await tester.pumpAndSettle();
    final markets = await repo.markets.watchAll().first;
    expect(markets.every((m) => m.householdId == house), isTrue);
    expect(tester.widget<Switch>(catSwitch('market')).value, isTrue);
    expect(find.text('Tudo na casa'), findsOneWidget);
    // Os itens da lista foram junto.
    expect(
      (await repo.shoppingItems.watchAll().first).single.householdId,
      house,
    );

    // Desliga: as duas voltam a ser só minhas; a conta da mãe nem entra.
    await tester.tap(catSwitch('market'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tirar da casa'));
    await tester.pumpAndSettle();
    expect(
      (await repo.markets.watchAll().first).every((m) => m.householdId == null),
      isTrue,
    );
    final bills = await repo.expenses.watchAll().first;
    expect(bills.singleWhere((e) => e.id == 'luz').householdId, house);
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
