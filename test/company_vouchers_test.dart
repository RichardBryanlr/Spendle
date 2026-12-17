import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spendle/app.dart';
import 'package:spendle/core/money.dart';
import 'package:spendle/core/year_month.dart';
import 'package:spendle/data/models/models.dart';
import 'package:spendle/data/repositories/spendle_repository.dart';
import 'package:spendle/state/providers.dart';

final now = YearMonth.now();

const padaria = Company(
  id: 'padaria',
  name: 'Padaria',
  revenueCents: 2000000,
  closingDay: 5,
);

const refeicao = CompanyVoucher(
  id: 'vr',
  companyId: 'padaria',
  name: 'Vale-refeição',
  payDay: 5,
  recipients: [
    VoucherRecipient(id: 'r1', name: 'Carla', amountCents: 60000),
    VoucherRecipient(id: 'r2', name: 'Davi', amountCents: 45000),
  ],
);

SpendleData sample({
  List<CompanyVoucher> vouchers = const [refeicao],
}) => SpendleData(
  userId: 'u',
  settings: const UserSettings(id: 'u', salaryCents: 500000),
  expenses: [
    Expense(id: 'p1', name: 'Internet', amountCents: 11000, startMonth: now),
    Expense(
      id: 'c1',
      name: 'Farinha',
      amountCents: 300000,
      startMonth: now,
      companyId: 'padaria',
    ),
  ],
  oneOffs: const [],
  vouchers: const [Voucher(id: 'vp', name: 'VR pessoal', amountCents: 80000)],
  voucherExpenses: const [],
  extras: const [],
  cards: const [],
  households: const [],
  members: const [],
  products: const [],
  companies: const [padaria],
  companyVouchers: vouchers,
);

Future<SpendleRepository> openPhone(WidgetTester tester) async {
  tester.view.physicalSize = const Size(390, 844) * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  final repo = SpendleRepository.memory();
  await repo.companies.upsert(padaria);
  await repo.vouchers.upsert(
    const Voucher(id: 'vp', name: 'VR pessoal', amountCents: 80000),
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [repositoryProvider.overrideWithValue(repo)],
      child: const SpendleApp(),
    ),
  );
  await tester.pumpAndSettle();
  return repo;
}

Future<void> pickProfile(WidgetTester tester, String name) async {
  await tester.tap(find.byKey(const ValueKey('botao-perfil')));
  await tester.pumpAndSettle();
  await tester.tap(find.text(name).last);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await initializeDateFormatting('pt_BR');
  });

  group('vales que a empresa paga', () {
    test('o total soma o que vai para cada pessoa', () {
      expect(refeicao.totalCents, 105000);
      const vazio = CompanyVoucher(id: 'x', companyId: 'padaria', name: 'VT');
      expect(vazio.totalCents, 0);
    });

    test('vai e volta do banco igual', () {
      final back = CompanyVoucher.fromMap(refeicao.toMap());
      expect(back.companyId, 'padaria');
      expect(back.payDay, 5);
      expect(back.recipients.map((r) => (r.name, r.amountCents)), [
        ('Carla', 60000),
        ('Davi', 45000),
      ]);
      final paid = refeicao.togglePaid(now);
      expect(paid.isPaidIn(now), isTrue);
      expect(CompanyVoucher.fromMap(paid.toMap()).isPaidIn(now), isTrue);
      expect(paid.togglePaid(now).isPaidIn(now), isFalse);
      // O dia fora de 1 a 31 não quebra a tela.
      expect(
        CompanyVoucher.fromMap({...refeicao.toMap(), 'pay_day': 40}).payDay,
        31,
      );
    });

    test('o total dos vales entra nas despesas da empresa', () {
      final d = sample();
      final s = d.companySummary(padaria, now);
      expect(s.companyVouchers.map((v) => v.name), ['Vale-refeição']);
      expect(s.companyVoucherTotal, 105000);
      expect(s.billTotal, 300000 + 105000);
      expect(s.balance, 2000000 - 300000 - 105000);
      // A empresa não tem vales recebidos.
      expect(s.voucherBudget, 0);
    });

    test('vale sem ninguém não aparece nas despesas', () {
      final d = sample(
        vouchers: const [
          CompanyVoucher(id: 'vt', companyId: 'padaria', name: 'VT'),
        ],
      );
      final s = d.companySummary(padaria, now);
      expect(s.companyVouchers, isEmpty);
      expect(s.billTotal, 300000);
    });

    test('os vales pessoais não mudam', () {
      final d = sample();
      final p = d.personalSummary(now);
      expect(p.companyVouchers, isEmpty);
      expect(p.billTotal, 11000);
      expect(p.voucherBudget, 80000);
    });
  });

  group('tela', () {
    testWidgets('na empresa a aba Vales mostra o que ela distribui', (
      tester,
    ) async {
      final repo = await openPhone(tester);
      await pickProfile(tester, 'Padaria');
      await tester.tap(find.text('Vales'));
      await tester.pumpAndSettle();
      expect(find.text('Vales da empresa · Padaria'), findsOneWidget);
      expect(find.text('Nenhum vale distribuído'), findsOneWidget);
      // Nada dos vales pessoais aparece na empresa.
      expect(find.text('VR pessoal'), findsNothing);

      // Cadastra o vale-refeição e quem recebe.
      await tester.tap(find.text('Adicionar vale'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'Vale-refeição');
      await tester.tap(find.text('Adicionar').last);
      await tester.pumpAndSettle();
      expect(find.text('Vale-refeição'), findsOneWidget);
      expect(find.text('Ninguém recebe este vale ainda.'), findsOneWidget);

      await tester.tap(find.text('Pessoa'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'Carla');
      await tester.tap(find.text('Adicionar').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextField).last,
        '${formatCents(0)}60000',
      );
      await tester.tap(find.text('OK').last);
      await tester.pumpAndSettle();

      final saved = await repo.companyVouchers.watchAll().first;
      expect(saved.single.companyId, 'padaria');
      expect(saved.single.payDay, 5);
      expect(saved.single.recipients.single.name, 'Carla');
      expect(saved.single.recipients.single.amountCents, 60000);
      expect(find.text('Total · 1 pessoa'), findsOneWidget);
      // Os vales pessoais continuam iguais.
      expect((await repo.vouchers.watchAll().first).single.name, 'VR pessoal');

      // No pessoal a aba Vales continua com os vales recebidos.
      await tester.tap(find.text('Início'));
      await tester.pumpAndSettle();
      await pickProfile(tester, 'Pessoal');
      await tester.tap(find.text('Vales'));
      await tester.pumpAndSettle();
      expect(find.text('Gastos Gerais Relacionados a Vales'), findsOneWidget);
    });

    testWidgets('o vale aparece nas despesas da empresa e marca carregado', (
      tester,
    ) async {
      final repo = await openPhone(tester);
      await repo.companyVouchers.upsert(refeicao);
      await pickProfile(tester, 'Padaria');
      expect(find.text('Vale-refeição'), findsOneWidget);
      expect(find.text('Vale distribuído'), findsOneWidget);
      expect(find.text('2 pessoas'), findsOneWidget);

      await tester.tap(find.byTooltip('Carregado'));
      await tester.pumpAndSettle();
      final saved = await repo.companyVouchers.watchAll().first;
      expect(saved.single.isPaidIn(now), isTrue);

      // No pessoal ele não aparece.
      await pickProfile(tester, 'Pessoal');
      expect(find.text('Vale distribuído'), findsNothing);
    });

    testWidgets('excluir a empresa apaga os vales dela', (tester) async {
      final repo = await openPhone(tester);
      await repo.companyVouchers.upsert(refeicao);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ajustes'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Empresas'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Excluir').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Excluir').last);
      await tester.pumpAndSettle();
      expect(await repo.companyVouchers.watchAll().first, isEmpty);
      expect(await repo.vouchers.watchAll().first, isNotEmpty);
    });
  });
}
