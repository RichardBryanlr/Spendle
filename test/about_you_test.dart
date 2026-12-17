import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendle/core/money.dart';
import 'package:spendle/core/year_month.dart';
import 'package:spendle/data/models/models.dart';
import 'package:spendle/data/repositories/spendle_repository.dart';
import 'package:spendle/features/auth/auth.dart';
import 'package:spendle/features/benefits/benefits_screen.dart';
import 'package:spendle/features/settings/about_you.dart';
import 'package:spendle/features/settings/people_names.dart';
import 'package:spendle/features/tutorial/tutorial.dart';
import 'package:spendle/state/providers.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// "Sobre você": nome, salário bruto e líquido perguntados uma vez no
/// início e usados nas casas, nas metas, nas férias e no 13º.
void main() {
  AuthService fakeAuth() => AuthService(
    GoTrueClient(url: 'http://localhost:1', autoRefreshToken: false),
  );

  Future<WidgetRef> host(
    WidgetTester tester,
    SpendleRepository repo, {
    bool signedIn = true,
    required void Function(BuildContext, WidgetRef) onOpen,
  }) async {
    late WidgetRef widgetRef;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          repositoryProvider.overrideWithValue(repo),
          userIdProvider.overrideWithValue('eu'),
          if (signedIn) authServiceProvider.overrideWithValue(fakeAuth()),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) {
                widgetRef = ref;
                return TextButton(
                  onPressed: () => onOpen(context, ref),
                  child: const Text('abrir'),
                );
              },
            ),
          ),
        ),
      ),
    );
    return widgetRef;
  }

  Future<void> fill(WidgetTester tester, List<String> values) async {
    final fields = find.byType(EditableText);
    expect(fields, findsNWidgets(values.length));
    for (var i = 0; i < values.length; i++) {
      await tester.enterText(fields.at(i), values[i]);
    }
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();
  }

  test('sem a coluna do bruto (migração 0024), o app não manda o campo', () {
    final old = UserSettings.fromMap({'user_id': 'eu', 'salary_cents': 1});
    expect(old.grossSalaryCents, isNull);
    expect(old.toMap().containsKey('gross_salary_cents'), isFalse);
    final now = UserSettings.fromMap({
      'user_id': 'eu',
      'salary_cents': 1,
      'gross_salary_cents': 0,
    });
    expect(
      now.copyWith(grossSalaryCents: 500000).toMap()['gross_salary_cents'],
      500000,
    );
  });

  testWidgets('nome e salários valem para as casas, as metas e Ajustes', (
    tester,
  ) async {
    final repo = SpendleRepository.memory();
    await repo.members.upsert(
      const HouseholdMember(
        id: 'm1',
        householdId: 'h1',
        userId: 'eu',
        displayName: 'Gabrielasilva012345',
      ),
    );
    await repo.members.upsert(
      const HouseholdMember(
        id: 'm2',
        householdId: 'h1',
        userId: 'ri',
        displayName: 'Richard',
      ),
    );
    await repo.goalMembers.upsert(
      const GoalMember(
        id: 'g1',
        goalId: 'g',
        userId: 'eu',
        displayName: 'Gabrielasilva012345',
      ),
    );
    final ref = await host(
      tester,
      repo,
      onOpen: (context, ref) => showAboutYou(context, ref),
    );
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    expect(find.text('Sobre você'), findsOneWidget);
    await fill(tester, ['Gabi', '5.000,00', '4.000,00']);

    final settings = (await repo.settings.watchAll().first).single;
    expect(settings.salaryCents, 400000);
    expect(settings.grossSalaryCents, 500000);
    final profile = (await repo.profiles.watchAll().first).single;
    expect(profile.displayName, 'Gabi');
    final houses = await repo.members.watchAll().first;
    expect(houses.firstWhere((m) => m.userId == 'eu').displayName, 'Gabi');
    expect(
      houses.firstWhere((m) => m.userId == 'ri').displayName,
      'Richard',
      reason: 'o nome dos outros não muda',
    );
    expect(
      (await repo.goalMembers.watchAll().first).single.displayName,
      'Gabi',
    );
    expect(await myDefaultName(ref), 'Gabi');
  });

  testWidgets('sem conta, pergunta só os salários', (tester) async {
    final repo = SpendleRepository.memory();
    await host(
      tester,
      repo,
      signedIn: false,
      onOpen: (context, ref) => showAboutYou(context, ref),
    );
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    await fill(tester, ['3.000,00', '2.500,00']);
    final settings = (await repo.settings.watchAll().first).single;
    expect(settings.grossSalaryCents, 300000);
    expect(settings.salaryCents, 250000);
    expect(await repo.profiles.watchAll().first, isEmpty);
  });

  testWidgets('no início pergunta uma vez só', (tester) async {
    SharedPreferences.setMockInitialValues({});
    Tutorial.instance.resetForTest();
    final repo = SpendleRepository.memory();
    await host(
      tester,
      repo,
      onOpen: (context, ref) => showAboutYouIfNeeded(context, ref),
    );
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    expect(find.text('Sobre você'), findsOneWidget);
    expect(find.text('Agora não'), findsOneWidget);
    await tester.tap(find.text('Agora não'));
    await tester.pumpAndSettle();
    expect(find.text('Sobre você'), findsNothing);

    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    expect(find.text('Sobre você'), findsNothing, reason: 'não insiste');
    Tutorial.instance.resetForTest();
  });

  testWidgets('quem já preencheu tudo não é perguntado', (tester) async {
    SharedPreferences.setMockInitialValues({});
    Tutorial.instance.resetForTest();
    final repo = SpendleRepository.memory();
    await repo.settings.upsert(
      const UserSettings(
        id: 'eu',
        salaryCents: 400000,
        grossSalaryCents: 500000,
      ),
    );
    await repo.profiles.upsert(const Profile(id: 'eu', displayName: 'Gabi'));
    await host(
      tester,
      repo,
      onOpen: (context, ref) => showAboutYouIfNeeded(context, ref),
    );
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    expect(find.text('Sobre você'), findsNothing);
    Tutorial.instance.resetForTest();
  });

  testWidgets('as férias já vêm com o salário bruto de Ajustes', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: BenefitForm(
              kind: SalaryBenefitKind.vacation,
              month: YearMonth(2026, 12),
              all: [],
              grossSalaryCents: 500000,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final first = tester.widget<EditableText>(find.byType(EditableText).first);
    expect(first.controller.text, formatCents(500000));
  });
}
