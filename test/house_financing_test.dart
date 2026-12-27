// Financiamento na casa (migração 0031): a mãe paga a parcela do apartamento,
// o filho manda a parte dele. Todos da casa veem o financiamento, mas a
// parcela conta só para quem lançou (casa sem divisão) ou entra na divisão.
import 'package:flutter_test/flutter_test.dart';
import 'package:spendle/core/year_month.dart';
import 'package:spendle/data/models/models.dart';
import 'package:spendle/data/repositories/household_sharing.dart';
import 'package:spendle/data/repositories/memory_table_repository.dart';
import 'package:spendle/state/providers.dart';

final now = YearMonth.now();

// R$ 1.200,00 em 12 parcelas sem juros: R$ 100,00 por mês.
Financing apartamento({String? house = 'h1', String by = 'mae'}) => Financing(
  id: 'fin',
  name: 'Apartamento',
  principalCents: 120000,
  ratePercent: 0,
  firstMonth: now,
  termMonths: 12,
  createdBy: by,
  householdId: house,
);

SpendleData dados({
  required String me,
  required List<Financing> financings,
  SplitMode mode = SplitMode.none,
}) => SpendleData(
  userId: me,
  settings: UserSettings(id: me, salaryCents: 300000),
  expenses: [
    Expense(
      id: 'parte',
      name: 'Parte do apartamento',
      amountCents: 90000,
      startMonth: now,
      householdId: 'h1',
      createdBy: 'filho',
    ),
  ],
  oneOffs: const [],
  vouchers: const [],
  voucherExpenses: const [],
  extras: const [],
  cards: const [],
  households: [
    Household(id: 'h1', name: 'Casa', inviteCode: 'ABC123', splitMode: mode),
  ],
  members: const [
    HouseholdMember(
      id: 'm1',
      householdId: 'h1',
      userId: 'filho',
      displayName: 'Filho',
    ),
    HouseholdMember(
      id: 'm2',
      householdId: 'h1',
      userId: 'mae',
      displayName: 'Mãe',
    ),
  ],
  products: const [],
  financings: financings,
);

void main() {
  test('casa sem divisão: a parcela conta só para quem lançou', () {
    final filho = dados(me: 'filho', financings: [apartamento()]);
    final mae = dados(me: 'mae', financings: [apartamento()]);

    // O filho vê o financiamento da casa, mas não paga a parcela.
    expect(filho.financingsOf('h1'), hasLength(1));
    expect(filho.personalFinancings, isEmpty);
    expect(filho.myHouseholdShare(now), 90000);
    expect(filho.personalSummary(now).financings, isEmpty);
    expect(filho.personalSummary(now).householdShare, 90000);

    // A mãe paga a parcela pela parte dela na casa, sem contar duas vezes.
    expect(mae.myHouseholdShare(now), 10000);
    expect(mae.personalSummary(now).financingTotal, 0);

    // A casa mostra a parcela junto das contas.
    expect(filho.householdTotal('h1', now), 100000);
    expect(
      filho.householdSummary(filho.households.first, now).financingTotal,
      10000,
    );
  });

  test('casa com divisão: a parcela entra na divisão', () {
    final filho = dados(
      me: 'filho',
      financings: [apartamento()],
      mode: SplitMode.equal,
    );
    expect(filho.myHouseholdShare(now), 50000);
  });

  test('financiamento pessoal continua só de quem lançou', () {
    final mae = dados(me: 'mae', financings: [apartamento(house: null)]);
    expect(mae.personalFinancings, hasLength(1));
    expect(mae.personalSummary(now).financingTotal, 10000);
    expect(mae.myHouseholdShare(now), 0);

    // O pessoal de outra pessoa nunca entra na conta de quem usa o app.
    final filho = dados(me: 'filho', financings: [apartamento(house: null)]);
    expect(filho.personalFinancings, isEmpty);
    expect(filho.personalSummary(now).financingTotal, 0);
  });

  test(
    'a casa guarda o financiamento e só quem lançou muda onde ele fica',
    () async {
      final financings = MemoryTableRepository<Financing>();
      await financings.upsert(apartamento(house: null));
      var who = 'filho';
      final sharing = MemoryHouseholdSharing(
        vouchers: MemoryTableRepository(),
        voucherExpenses: MemoryTableRepository(),
        markets: MemoryTableRepository(),
        shoppingItems: MemoryTableRepository(),
        expenses: MemoryTableRepository(),
        oneOffs: MemoryTableRepository(),
        financings: financings,
        userId: () => who,
      );

      await expectLater(
        sharing.move(SharedKind.financing, 'fin', 'h1'),
        throwsA(isA<Exception>()),
      );

      who = 'mae';
      await sharing.move(SharedKind.financing, 'fin', 'h1');
      final saved = (await financings.watchAll().first).single;
      expect(saved.householdId, 'h1');
      expect(saved.createdBy, 'mae');
      expect(saved.toMap()['household_id'], 'h1');

      await sharing.move(SharedKind.financing, 'fin', null);
      expect((await financings.watchAll().first).single.householdId, isNull);
    },
  );

  test('financiamento pessoal não manda a coluna da casa (banco antigo)', () {
    expect(
      apartamento(house: null).toMap().containsKey('household_id'),
      isFalse,
    );
  });
}
