import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendle/core/voucher_cycle.dart';
import 'package:spendle/core/year_month.dart';
import 'package:spendle/data/models/models.dart';
import 'package:spendle/data/repositories/spendle_repository.dart';
import 'package:spendle/features/notifications/notification_bridge.dart';
import 'package:spendle/features/notifications/notification_purchases.dart';
import 'package:spendle/state/providers.dart';

import 'notification_purchases_test.dart' show FakeBridge, when;

/// Quem pagou no mercado o que passou do vale da casa, achado pela
/// notificação do cartão no celular de quem pagou.
void main() {
  late SpendleRepository repo;
  late FakeBridge bridge;
  late ProviderContainer container;
  late String me;
  final month = voucherCycleMonth(when, 1);

  NotificationPurchases store() =>
      container.read(notificationPurchasesProvider.notifier);
  NotificationPurchasesState state() =>
      container.read(notificationPurchasesProvider);
  Future<Voucher> va() async =>
      (await repo.vouchers.watchAll().first).singleWhere((v) => v.id == 'va');
  Future<void> settle() async {
    for (var i = 0; i < 5; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  /// Gasto de R$ 723,50 num vale de R$ 600,00: passam R$ 123,50.
  Future<void> feira({DateTime? at}) => repo.voucherExpenses.upsert(
    VoucherExpense(
      id: 'feira',
      month: YearMonth.fromDate(at ?? when),
      date: at ?? when,
      category: 'Mercado',
      name: 'Feira',
      amountCents: 72350,
      voucherId: 'va',
      householdId: 'h1',
      userId: 'mae',
    ),
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues({'notifications.enabled': true});
    repo = SpendleRepository.memory();
    await repo.cards.upsert(
      const SpendleCard(id: 'nu', name: 'Nubank', closingDay: 5),
    );
    bridge = FakeBridge();
    container = ProviderContainer(
      overrides: [
        repositoryProvider.overrideWithValue(repo),
        notificationBridgeProvider.overrideWithValue(bridge),
      ],
    );
    addTearDown(container.dispose);
    final sub = container.listen(spendleDataProvider, (_, _) {});
    addTearDown(sub.close);
    while (!container.read(spendleDataProvider).hasValue) {
      await Future<void>.delayed(Duration.zero);
    }
    me = container.read(spendleDataProvider).value!.userId;
    await repo.households.upsert(
      const Household(id: 'h1', name: 'Casa', inviteCode: 'ABC123'),
    );
    await repo.members.upsert(
      HouseholdMember(id: 'm1', householdId: 'h1', userId: me),
    );
    await repo.members.upsert(
      const HouseholdMember(
        id: 'm2',
        householdId: 'h1',
        userId: 'mae',
        displayName: 'Mãe',
      ),
    );
    await repo.vouchers.upsert(
      const Voucher(
        id: 'va',
        name: 'VA',
        amountCents: 60000,
        householdId: 'h1',
      ),
    );
    await settle();
  });

  void compra(String valor, {String extra = '', DateTime? at}) => bridge.post(
    'Compra aprovada',
    'Compra de R\$ $valor$extra APROVADA em ASSAI ATACADISTA para o cartão com final 1234.',
    at: at,
  );

  test('a compra no cartão com o valor do que passou diz quem pagou', () async {
    await feira();
    await settle();
    compra('123,50');
    expect(await store().sync(), 0);
    await settle();
    expect((await va()).payerIn(month), me);
    // Pagar no mercado não é o Pago: fica para quando pagar a fatura.
    expect((await va()).isPaidIn(month), isFalse);
    final p = state().items.single;
    expect(p.isPending, isFalse);
    expect(p.voucherId, 'va');
    // Não vira um gasto avulso a mais: o valor já está no excedente.
    expect(await repo.oneOffs.watchAll().first, isEmpty);
    final s = container.read(spendleDataProvider).value!.personalSummary(month);
    expect(s.voucherOverflow, 12350);
  });

  test('aceita uns centavos de diferença, mas não outra compra', () async {
    await feira();
    await settle();
    compra('124,90');
    compra('58,00', at: when.add(const Duration(minutes: 3)));
    await store().sync();
    await settle();
    expect((await va()).payerIn(month), me);
    final cafe = state().items.firstWhere((p) => p.totalCents == 5800);
    expect(cafe.voucherId, isNull);
    expect(cafe.isPending, isTrue);
  });

  test('outro dia não conta', () async {
    await feira(at: when.subtract(const Duration(days: 2)));
    await settle();
    compra('123,50');
    await store().sync();
    await settle();
    expect((await va()).payerIn(month), isNull);
    expect(state().items.single.isPending, isTrue);
  });

  test('quando a mãe já pagou, a compra daqui não muda nada', () async {
    await feira();
    await repo.vouchers.upsert((await va()).withPayer(month, 'mae'));
    await settle();
    compra('123,50');
    await store().sync();
    await settle();
    expect((await va()).payerIn(month), 'mae');
  });

  test('gasto do vale lançado depois: a compra que já tinha entrado sozinha '
      'sai dos avulsos e vira o excedente', () async {
    compra('123,50', extra: ' à vista');
    await store().sync();
    await settle();
    expect(await repo.oneOffs.watchAll().first, hasLength(1));
    await feira();
    await settle();
    await store().linkVoucherExcess();
    await settle();
    expect((await va()).payerIn(month), me);
    expect(await repo.oneOffs.watchAll().first, isEmpty);
    expect(state().items.single.voucherId, 'va');
  });

  test('tirar a compra da lista volta o excedente para todos', () async {
    await feira();
    await settle();
    compra('123,50');
    await store().sync();
    await settle();
    await store().remove({state().items.single.id});
    await settle();
    expect((await va()).payerIn(month), isNull);
  });
}
