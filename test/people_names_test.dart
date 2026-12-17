import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spendle/data/models/models.dart';
import 'package:spendle/data/repositories/spendle_repository.dart';
import 'package:spendle/features/settings/people_names.dart';
import 'package:spendle/state/goals_providers.dart';
import 'package:spendle/state/providers.dart';

import 'goals_test.dart' show field, openApp;
import 'usability_test.dart' show openPhone;

/// O seu nome (Ajustes > Seu nome) e os apelidos que você dá a quem divide
/// casas e metas com você (migração 0022).
void main() {
  group('como cada pessoa aparece', () {
    test('o apelido vem antes do nome que a pessoa escolheu', () {
      const nicks = {'ri': 'Meu amor'};
      expect(shownPersonName(nicks, 'ri', 'Richard.bryanlira'), 'Meu amor');
      expect(shownPersonName(nicks, 'ana', 'Ana'), 'Ana');
      expect(shownPersonName(const {'ana': '  '}, 'ana', 'Ana'), 'Ana');
      expect(shownPersonName(const {}, 'x', ''), '');
    });

    test('nome que sai do e-mail, como antes', () {
      expect(
        nameFromEmail('gabrielasilva012345@gmail.com'),
        'Gabrielasilva012345',
      );
      expect(nameFromEmail(null), 'Eu');
    });

    test('a meta mostra o apelido e ordena por ele', () {
      final view = buildGoalView(
        const Goal(id: 'g', name: 'Apê', targetCents: 1000),
        const [
          GoalMember(id: '1', goalId: 'g', userId: 'a', displayName: 'Ana'),
          GoalMember(id: '2', goalId: 'g', userId: 'z', displayName: 'Zeca'),
        ],
        const [],
        nicknames: const {'z': 'Amor'},
      );
      expect(view.nameOf('z'), 'Amor');
      expect(view.ownNameOf('z'), 'Zeca');
      expect(view.nameOf('a'), 'Ana');
      expect(view.members.map((m) => m.userId), ['z', 'a']);
    });

    test('quem lançou um gasto na casa aparece com o apelido', () {
      final data = SpendleData(
        userId: 'eu',
        settings: const UserSettings(id: 'eu'),
        expenses: const [],
        oneOffs: const [],
        vouchers: const [],
        voucherExpenses: const [],
        extras: const [],
        cards: const [],
        households: const [],
        members: const [
          HouseholdMember(
            id: 'm1',
            householdId: 'h',
            userId: 'eu',
            displayName: 'Gabi',
          ),
          HouseholdMember(
            id: 'm2',
            householdId: 'h',
            userId: 'ri',
            displayName: 'Richard',
          ),
        ],
        products: const [],
        nicknames: const {'ri': 'Meu amor'},
      );
      expect(data.memberName('h', 'ri'), 'Meu amor');
      expect(data.memberName('h', 'eu'), 'Gabi');
      expect(data.memberName('h', 'ninguem'), isNull);
    });
  });

  testWidgets('dar e tirar um apelido na tela da meta', (tester) async {
    final repo = SpendleRepository.memory();
    await repo.goals.upsert(
      const Goal(id: 'g', name: 'Apartamento', targetCents: 6000000),
    );
    await repo.goalMembers.upsert(
      const GoalMember(
        id: 'm1',
        goalId: 'g',
        userId: 'local',
        displayName: 'Gabi',
      ),
    );
    await repo.goalMembers.upsert(
      const GoalMember(
        id: 'm2',
        goalId: 'g',
        userId: 'ri',
        displayName: 'Richard.bryanlira',
      ),
    );
    await openApp(tester, repo);
    await tester.tap(find.text('Apartamento'));
    await tester.pumpAndSettle();
    expect(find.text('Com Richard.bryanlira'), findsOneWidget);
    expect(
      find.text('Toque no nome de alguém para dar um apelido que só você vê.'),
      findsOneWidget,
    );

    await tester.tap(find.text('Richard.bryanlira'));
    await tester.pumpAndSettle();
    expect(find.text('Apelido para Richard.bryanlira'), findsOneWidget);
    await tester.enterText(field('Ex.: Meu amor'), 'Meu amor');
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();

    expect(find.text('Com Meu amor'), findsOneWidget);
    expect(find.text('Meu amor'), findsOneWidget);
    final saved = (await repo.nicknames.watchAll().first).single;
    expect(saved.contactId, 'ri');
    expect(saved.id, nicknameId('local', 'ri'));
    // O nome que a pessoa escolheu continua o mesmo para ela.
    final ri = (await repo.goalMembers.watchAll().first).firstWhere(
      (m) => m.userId == 'ri',
    );
    expect(ri.displayName, 'Richard.bryanlira');

    // Em branco, volta para o nome dela.
    await tester.tap(find.text('Meu amor'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Ex.: Meu amor'), '');
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();
    expect(find.text('Com Richard.bryanlira'), findsOneWidget);
    expect(await repo.nicknames.watchAll().first, isEmpty);
  });

  testWidgets('a casa mostra o apelido e tem o lápis para dar um', (
    tester,
  ) async {
    final repo = await openPhone(tester);
    await repo.households.upsert(
      const Household(
        id: 'h',
        name: 'Nosso apê',
        inviteCode: 'ABCD',
        createdBy: 'local',
      ),
    );
    await repo.members.upsert(
      const HouseholdMember(
        id: 'm1',
        householdId: 'h',
        userId: 'local',
        displayName: 'Gabi',
      ),
    );
    await repo.members.upsert(
      const HouseholdMember(
        id: 'm2',
        householdId: 'h',
        userId: 'ri',
        displayName: 'Richard.bryanlira',
      ),
    );
    await repo.nicknames.upsert(
      ContactNickname(
        id: nicknameId('local', 'ri'),
        contactId: 'ri',
        nickname: 'Meu amor',
      ),
    );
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

    expect(find.text('Meu amor'), findsOneWidget);
    expect(find.text('Richard.bryanlira'), findsNothing);
    await tester.tap(find.byTooltip('Dar um apelido'));
    await tester.pumpAndSettle();
    expect(find.text('Apelido para Richard.bryanlira'), findsOneWidget);
    await tester.enterText(field('Ex.: Meu amor'), 'Vida');
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();
    expect(find.text('Vida'), findsOneWidget);
    expect((await repo.nicknames.watchAll().first).single.nickname, 'Vida');
  });

  testWidgets('seu nome vale para todas as casas e metas', (tester) async {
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
    late WidgetRef widgetRef;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          repositoryProvider.overrideWithValue(repo),
          userIdProvider.overrideWithValue('eu'),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) {
                widgetRef = ref;
                return TextButton(
                  onPressed: () => editMyName(context, ref),
                  child: const Text('abrir'),
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    expect(find.text('Seu nome'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Gabi');
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();

    final profile = (await repo.profiles.watchAll().first).single;
    expect(profile.id, 'eu');
    expect(profile.displayName, 'Gabi');
    final houses = await repo.members.watchAll().first;
    expect(houses.firstWhere((m) => m.userId == 'eu').displayName, 'Gabi');
    expect(
      houses.firstWhere((m) => m.userId == 'ri').displayName,
      'Richard',
      reason: 'o nome dos outros não muda',
    );
    final goals = await repo.goalMembers.watchAll().first;
    expect(goals.single.displayName, 'Gabi');
    // Entrar numa casa ou meta nova já usa o nome escolhido.
    expect(await myDefaultName(widgetRef), 'Gabi');
  });
}
