import 'package:flutter_test/flutter_test.dart';
import 'package:spendle/data/models/models.dart';
import 'package:spendle/data/repositories/goal_actions.dart';
import 'package:spendle/data/repositories/household_actions.dart';
import 'package:spendle/data/repositories/invite_codes.dart';
import 'package:spendle/data/repositories/memory_table_repository.dart';

/// Casas e metas: código longo, só quem criou troca o código e tira alguém
/// (no banco isso vale pela migração 0013; aqui, o modo em memória segue as
/// mesmas regras).
void main() {
  group('código de convite', () {
    test('tem 10 letras e números, sem os que se confundem', () {
      for (var i = 0; i < 200; i++) {
        final code = newInviteCode();
        expect(code, matches(RegExp(r'^[A-HJ-NP-Z2-9]{10}$')));
      }
    });

    test('vale com minúsculas, espaços e traços', () {
      expect(normalizeInviteCode(' k7mq2-xrp4d '), 'K7MQ2XRP4D');
    });

    test('mensagens do banco passam pela tradução', () {
      expect(
        serverMessage('Só quem criou a casa pode trocar o código.'),
        'Só quem criou a casa pode trocar o código.',
      );
      expect(serverMessage('outra coisa'), 'outra coisa');
    });
  });

  group('casa (em memória)', () {
    late MemoryTableRepository<Household> households;
    late MemoryTableRepository<HouseholdMember> members;
    late MemoryHouseholdActions actions;

    setUp(() {
      households = MemoryTableRepository();
      members = MemoryTableRepository();
      actions = MemoryHouseholdActions(
        households: households,
        members: members,
        userId: 'ana',
      );
    });

    Future<Set<String>> memberIds(String id) async =>
        (await members.watchAll().first)
            .where((m) => m.householdId == id)
            .map((m) => m.userId)
            .toSet();

    test('quem criou troca o código e tira alguém; os outros não', () async {
      final id = await actions.create('Apê', 'Ana');
      final first = (await households.watchAll().first).single;
      expect(first.createdBy, 'ana');

      actions.userId = 'bia';
      expect(await actions.join(first.inviteCode.toLowerCase(), 'Bia'), id);
      actions.userId = 'caio';
      await actions.join(first.inviteCode, 'Caio');
      expect(await memberIds(id), {'ana', 'bia', 'caio'});

      // Quem só entrou não troca o código nem tira ninguém.
      actions.userId = 'bia';
      await expectLater(actions.rotateCode(id), throwsA(isA<Exception>()));
      await expectLater(
        actions.removeMember(id, 'caio'),
        throwsA(isA<Exception>()),
      );

      // Quem criou troca o código: o antigo deixa de valer.
      actions.userId = 'ana';
      final code = await actions.rotateCode(id);
      expect(code, isNot(first.inviteCode));
      expect((await households.watchAll().first).single.inviteCode, code);
      actions.userId = 'davi';
      await expectLater(
        actions.join(first.inviteCode, 'Davi'),
        throwsA(isA<Exception>()),
      );

      // Quem criou tira a Bia, mas não a si mesma.
      actions.userId = 'ana';
      await actions.removeMember(id, 'bia');
      expect(await memberIds(id), {'ana', 'caio'});
      await expectLater(
        actions.removeMember(id, 'ana'),
        throwsA(isA<Exception>()),
      );

      // Quem criou sai: a casa passa para quem ficou.
      await actions.leave(id);
      expect((await households.watchAll().first).single.createdBy, 'caio');
    });
  });

  group('meta (em memória)', () {
    test('quem criou troca o código e tira alguém; os outros não', () async {
      final goals = MemoryTableRepository<Goal>();
      final members = MemoryTableRepository<GoalMember>();
      final actions = MemoryGoalActions(
        goals: goals,
        members: members,
        userId: 'ana',
      );
      final id = await actions.create(
        name: 'Viagem',
        targetCents: 100000,
        displayName: 'Ana',
      );
      final first = (await goals.watchAll().first).single;
      actions.userId = 'bia';
      await actions.join(first.inviteCode, 'Bia');

      await expectLater(actions.rotateCode(id), throwsA(isA<Exception>()));
      await expectLater(
        actions.removeMember(id, 'ana'),
        throwsA(isA<Exception>()),
      );

      actions.userId = 'ana';
      final code = await actions.rotateCode(id);
      expect(code, matches(RegExp(r'^[A-HJ-NP-Z2-9]{10}$')));
      expect(code, isNot(first.inviteCode));
      await actions.removeMember(id, 'bia');
      expect((await members.watchAll().first).map((m) => m.userId).toSet(), {
        'ana',
      });
    });
  });
}
