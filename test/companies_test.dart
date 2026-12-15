import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spendle/app.dart';
import 'package:spendle/core/year_month.dart';
import 'package:spendle/data/models/models.dart';
import 'package:spendle/data/repositories/memory_table_repository.dart';
import 'package:spendle/data/repositories/spendle_repository.dart';
import 'package:spendle/data/repositories/table_repository.dart';
import 'package:spendle/state/providers.dart';

final now = YearMonth.now();

/// Pessoal: salário 5.000, Internet 110. Empresa "Padaria": receita 20.000,
/// Farinha 3.000 no cartão da empresa, avulso 50 e receita extra 1.000.
SpendleData sample() => SpendleData(
  userId: 'u',
  settings: const UserSettings(id: 'u', salaryCents: 500000, closingDay: 10),
  expenses: [
    Expense(id: 'p1', name: 'Internet', amountCents: 11000, startMonth: now),
    Expense(
      id: 'c1',
      name: 'Farinha',
      amountCents: 300000,
      startMonth: now,
      cardId: 'cc',
      companyId: 'padaria',
    ),
  ],
  oneOffs: [
    OneOffExpense(
      id: 'c2',
      month: now,
      name: 'Embalagens',
      amountCents: 5000,
      companyId: 'padaria',
    ),
  ],
  vouchers: const [],
  voucherExpenses: const [],
  extras: [
    ExtraIncome(id: 'x1', month: now, amountCents: 20000),
    ExtraIncome(
      id: 'x2',
      month: now,
      amountCents: 100000,
      companyId: 'padaria',
    ),
  ],
  cards: const [
    SpendleCard(id: 'pc', name: 'Nubank'),
    SpendleCard(id: 'cc', name: 'Cartão PJ', companyId: 'padaria'),
  ],
  households: const [],
  members: const [],
  products: const [],
  companies: const [
    Company(
      id: 'padaria',
      name: 'Padaria',
      revenueCents: 2000000,
      reserveCents: 30000,
      closingDay: 25,
    ),
  ],
);

/// Repositório em que a tabela de empresas ainda não existe (migração 0006
/// não aplicada no Supabase).
class _MissingTable<T extends Entity> implements TableRepository<T> {
  @override
  Stream<List<T>> watchAll() =>
      Stream.error(Exception('relation "public.companies" does not exist'));

  @override
  Future<void> upsert(T entity) async => throw UnimplementedError();

  @override
  Future<void> update(T entity) async => throw UnimplementedError();

  @override
  Future<void> delete(String id) async => throw UnimplementedError();
}

Future<SpendleRepository> openPhone(WidgetTester tester) async {
  tester.view.physicalSize = const Size(390, 844) * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  final repo = SpendleRepository.memory();
  await repo.expenses.upsert(
    Expense(id: 'p1', name: 'Internet', amountCents: 11000, startMonth: now),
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

Future<void> openCompanies(WidgetTester tester) async {
  await tester.tap(find.text('Ajustes'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Empresas'));
  await tester.pumpAndSettle();
}

Future<void> createCompany(WidgetTester tester, String name) async {
  await tester.tap(find.text('Criar empresa'));
  await tester.pumpAndSettle();
  await tester.enterText(find.byType(TextField).last, name);
  await tester.tap(find.text('Criar').last);
  await tester.pumpAndSettle();
}

final profileButton = find.byKey(const ValueKey('botao-perfil'));

/// Abre o botão redondo do canto e escolhe o perfil [name].
Future<void> pickProfile(WidgetTester tester, String name) async {
  await tester.tap(profileButton);
  await tester.pumpAndSettle();
  await tester.tap(find.text(name).last);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await initializeDateFormatting('pt_BR');
  });

  group('contas separadas', () {
    test('o pessoal não vê nada da empresa', () {
      final d = sample();
      final p = d.personalSummary(now);
      expect(p.expenses.map((e) => e.name), ['Internet']);
      expect(p.oneOffs, isEmpty);
      expect(p.billTotal, 11000);
      // Salário + só a receita extra pessoal.
      expect(p.income, 520000);
      expect(p.balance, 520000 - 11000);
      expect(d.personalCards.map((c) => c.name), ['Nubank']);
    });

    test('a empresa tem receita, despesas, avulsos e cartões próprios', () {
      final d = sample();
      final co = d.companies.single;
      final s = d.companySummary(co, now);
      expect(s.expenses.map((e) => e.name), ['Farinha']);
      expect(s.oneOffs.map((e) => e.name), ['Embalagens']);
      expect(s.billTotal, 305000);
      expect(s.income, 2100000);
      expect(s.balance, 2100000 - 305000);
      expect(s.reserveRemaining, 30000 - 5000);
      expect(s.householdShare, 0);
      expect(d.cardsFor('padaria').map((c) => c.name), ['Cartão PJ']);
      expect(
        d.cardSummary(now, 'cc', company: co).expenses.single.name,
        'Farinha',
      );
    });

    test('fechamento: cartão, depois empresa, depois configurações', () {
      final d = sample();
      expect(d.closingDayFor(null), 10);
      expect(d.closingDayFor(null, companyId: 'padaria'), 25);
      expect(d.closingDayFor('cc', companyId: 'padaria'), 1);
    });

    test('company_id só vai para o banco quando a linha é de empresa', () {
      final personal = Expense(
        id: '1',
        name: 'Luz',
        amountCents: 100,
        startMonth: now,
      );
      // Sem a coluna no banco (migração 0006 não rodada) o pessoal continua
      // salvando normalmente.
      expect(personal.toMap().containsKey('company_id'), isFalse);
      final pj = Expense(
        id: '2',
        name: 'Aluguel da loja',
        amountCents: 100,
        startMonth: now,
        companyId: 'padaria',
      );
      expect(pj.toMap()['company_id'], 'padaria');
      expect(Expense.fromMap(pj.toMap()).companyId, 'padaria');
      // Editar não tira a despesa da empresa.
      expect(pj.copyWith(name: 'Aluguel').companyId, 'padaria');
      expect(
        OneOffExpense.fromMap(
          OneOffExpense(
            id: '3',
            month: now,
            name: 'x',
            amountCents: 1,
            companyId: 'padaria',
          ).toMap(),
        ).companyId,
        'padaria',
      );
      const card = SpendleCard(id: 'c', name: 'PJ', companyId: 'padaria');
      expect(SpendleCard.fromMap(card.toMap()).companyId, 'padaria');
      expect(card.copyWith(name: 'Outro').companyId, 'padaria');
      const co = Company(id: 'padaria', name: 'Padaria', revenueCents: 9);
      expect(Company.fromMap(co.toMap()).revenueCents, 9);
    });

    test('receita extra da empresa não usa o mesmo id da pessoal', () {
      expect(
        extraIncomeId('u', now),
        isNot(extraIncomeId('u', now, companyId: 'padaria')),
      );
      expect(
        extraIncomeId('u', now, companyId: 'a'),
        isNot(extraIncomeId('u', now, companyId: 'b')),
      );
    });

    test('sem a tabela de empresas o resto do app continua', () async {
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
        companies: _MissingTable(),
        householdActions: mem.householdActions,
      );
      final container = ProviderContainer(
        overrides: [repositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);
      final sub = container.listen(spendleDataProvider, (_, _) {});
      addTearDown(sub.close);
      for (
        var i = 0;
        i < 20 && !container.read(spendleDataProvider).hasValue;
        i++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      final data = container.read(spendleDataProvider);
      expect(data.hasValue, isTrue);
      expect(data.value!.companies, isEmpty);
      expect(container.read(companiesUnavailableProvider), isTrue);
    });
  });

  group('tela', () {
    testWidgets('criar empresa, trocar pelo botão do canto e voltar', (
      tester,
    ) async {
      final repo = await openPhone(tester);
      // Os nomes dos perfis ficam só na lista do botão redondo.
      expect(profileButton, findsOneWidget);
      expect(find.text('Pessoal'), findsNothing);

      await openCompanies(tester);
      expect(find.text('Separe as contas da empresa'), findsOneWidget);
      await createCompany(tester, 'Padaria');
      final co = (await repo.companies.watchAll().first).single;
      expect(co.name, 'Padaria');
      expect(find.text('Receita mensal'), findsOneWidget);

      await tester.tap(find.text('Abrir'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Início'));
      await tester.pumpAndSettle();

      // A empresa criada já fica aberta: topo com Receita, lista vazia.
      expect(find.byTooltip('Perfil: Padaria'), findsOneWidget);
      expect(find.text('Receita'), findsOneWidget);
      expect(find.text('Salário'), findsNothing);
      expect(find.text('Despesas da empresa'), findsOneWidget);
      expect(find.text('Internet'), findsNothing);

      await repo.expenses.upsert(
        Expense(
          id: 'c1',
          name: 'Farinha',
          amountCents: 300000,
          startMonth: now,
          companyId: co.id,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Farinha'), findsOneWidget);

      await pickProfile(tester, 'Pessoal');
      expect(find.byTooltip('Perfil: Pessoal'), findsOneWidget);
      expect(find.text('Internet'), findsOneWidget);
      expect(find.text('Farinha'), findsNothing);
      expect(find.text('Salário'), findsOneWidget);
      expect(find.text('Despesas mensais'), findsOneWidget);

      await pickProfile(tester, 'Padaria');
      expect(find.text('Farinha'), findsOneWidget);
      expect(find.text('Internet'), findsNothing);
    });

    testWidgets('o botão do canto cria uma empresa nova e já abre', (
      tester,
    ) async {
      final repo = await openPhone(tester);
      await tester.tap(profileButton);
      await tester.pumpAndSettle();
      expect(find.text('Perfis'), findsOneWidget);
      expect(find.text('Pessoal'), findsOneWidget);
      // Sem empresas ainda, só o botão de criar.
      expect(find.text('Gerenciar empresas'), findsNothing);
      await tester.tap(find.text('Nova empresa'));
      await tester.pumpAndSettle();
      expect(find.text('Nome da empresa:'), findsOneWidget);
      await tester.enterText(
        find.byType(TextField).last,
        'Estúdio de Arquitetura Lima',
      );
      await tester.tap(find.text('Criar').last);
      await tester.pumpAndSettle();

      final co = (await repo.companies.watchAll().first).single;
      expect(co.name, 'Estúdio de Arquitetura Lima');
      expect(
        find.byTooltip('Perfil: Estúdio de Arquitetura Lima'),
        findsOneWidget,
      );
      expect(find.text('Despesas da empresa'), findsOneWidget);

      // Na lista, o nome longo aparece inteiro, com o perfil aberto marcado.
      await tester.tap(profileButton);
      await tester.pumpAndSettle();
      final name = tester.widget<Text>(
        find.text('Estúdio de Arquitetura Lima'),
      );
      expect(name.overflow, isNot(TextOverflow.ellipsis));
      expect(find.text('Gerenciar empresas'), findsOneWidget);
      await tester.tap(find.text('Gerenciar empresas'));
      await tester.pumpAndSettle();
      expect(find.text('Criar empresa'), findsOneWidget);
    });

    testWidgets('o + da empresa lança a despesa na empresa', (tester) async {
      final repo = await openPhone(tester);
      await repo.companies.upsert(const Company(id: 'pj', name: 'Loja'));
      await tester.pumpAndSettle();
      await pickProfile(tester, 'Loja');

      await tester.tap(find.byTooltip('Adicionar despesa'));
      await tester.pumpAndSettle();
      expect(find.text('Nova despesa mensal'), findsOneWidget);
      await tester.enterText(
        find.byWidgetPredicate(
          (w) => w is TextField && w.decoration?.hintText == 'Ex.: Internet',
        ),
        'Contador',
      );
      await tester.tap(find.text('Adicionar'));
      await tester.pumpAndSettle();

      final saved = (await repo.expenses.watchAll().first)
          .where((e) => e.name == 'Contador')
          .single;
      expect(saved.companyId, 'pj');
      expect(saved.householdId, isNull);
    });

    testWidgets('excluir a empresa apaga o que é dela e volta ao Pessoal', (
      tester,
    ) async {
      final repo = await openPhone(tester);
      await repo.companies.upsert(const Company(id: 'pj', name: 'Loja'));
      await repo.expenses.upsert(
        Expense(
          id: 'c1',
          name: 'Farinha',
          amountCents: 1,
          startMonth: now,
          companyId: 'pj',
        ),
      );
      await repo.cards.upsert(
        const SpendleCard(id: 'cc', name: 'PJ', companyId: 'pj'),
      );
      await tester.pumpAndSettle();
      await pickProfile(tester, 'Loja');

      await openCompanies(tester);
      await tester.tap(find.text('Excluir').first);
      await tester.pumpAndSettle();
      expect(find.text('Excluir a empresa "Loja"?'), findsOneWidget);
      await tester.tap(find.text('Excluir').last);
      await tester.pumpAndSettle();

      expect(await repo.companies.watchAll().first, isEmpty);
      final expenses = await repo.expenses.watchAll().first;
      expect(expenses.map((e) => e.name), ['Internet']);
      expect(await repo.cards.watchAll().first, isEmpty);

      // Volta dos Ajustes para o Início.
      Navigator.of(tester.element(find.text('Criar empresa'))).pop();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Início'));
      await tester.pumpAndSettle();
      expect(find.text('Internet'), findsOneWidget);
      expect(find.text('Salário'), findsOneWidget);
      expect(find.byTooltip('Perfil: Pessoal'), findsOneWidget);
    });
  });
}
