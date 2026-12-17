/// O seu nome (como os outros veem você nas casas e metas) e os apelidos
/// que você dá às outras pessoas (que só você vê).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/i18n.dart';
import '../../data/friendly_error.dart';
import '../../data/models/models.dart';
import '../../state/providers.dart';
import '../../ui/widgets/spendle_widgets.dart';
import '../auth/auth.dart';

/// O tamanho que o servidor aceita para nomes e apelidos (o que passa
/// disso é cortado).
const _maxNameLength = 100;

String clipName(String text) => text.length <= _maxNameLength
    ? text
    : String.fromCharCodes(text.runes.take(_maxNameLength));

/// A parte do e-mail antes do @, com a primeira letra maiúscula (o que as
/// casas e metas mostravam antes de a pessoa escolher um nome).
String nameFromEmail(String? email) {
  final name = (email ?? '').split('@').first;
  return name.isEmpty ? tr('Eu') : name[0].toUpperCase() + name.substring(1);
}

/// O nome que a pessoa escolheu em Ajustes, ou vazio.
Future<String> myChosenName(WidgetRef ref) async {
  final userId = ref.read(userIdProvider);
  final chosen = ref.read(myProfileProvider).value?.displayName.trim() ?? '';
  if (chosen.isNotEmpty) return chosen;
  // Lê direto da tabela: se nenhuma tela está mostrando o nome, o provider
  // fica parado e não chega a carregar.
  try {
    final rows = await ref
        .read(repositoryProvider)
        .profiles
        .watchAll()
        .first
        .timeout(const Duration(seconds: 3));
    return rows.where((p) => p.id == userId).firstOrNull?.displayName.trim() ??
        '';
  } catch (_) {
    // Sem internet ou sem a migração 0022.
    return '';
  }
}

/// O nome com que a pessoa entra numa casa ou meta nova: o que ela escolheu
/// em Ajustes, senão a parte do e-mail antes do @.
Future<String> myDefaultName(WidgetRef ref) async {
  final chosen = await myChosenName(ref);
  if (chosen.isNotEmpty) return chosen;
  return nameFromEmail(ref.read(authServiceProvider)?.currentEmail);
}

/// O nome que aparece em Ajustes (o escolhido, ou o que sai do e-mail).
String myShownName(WidgetRef ref) {
  final chosen = ref.watch(myProfileProvider).value?.displayName.trim() ?? '';
  if (chosen.isNotEmpty) return chosen;
  return nameFromEmail(ref.read(authServiceProvider)?.currentEmail);
}

/// Salva o nome da pessoa e troca o nome em todas as casas e metas dela,
/// que é onde os outros o veem. Quem chama mostra os erros (runGuarded).
Future<void> saveMyName(WidgetRef ref, String typed) async {
  final name = clipName(typed.trim());
  if (name.isEmpty) return;
  final repo = ref.read(repositoryProvider);
  final userId = ref.read(userIdProvider);
  // Lê direto das tabelas: a tela de metas pode nunca ter sido aberta.
  Future<List<T>> rows<T extends Entity>(
    Future<List<T>> Function() read,
  ) async {
    try {
      return await read().timeout(const Duration(seconds: 10));
    } catch (_) {
      return const [];
    }
  }

  final houses = await rows(() => repo.members.watchAll().first);
  final goals = await rows(() => repo.goalMembers.watchAll().first);
  try {
    await repo.profiles.upsert(Profile(id: userId, displayName: name));
  } catch (e) {
    // Sem a migração 0022 o nome não fica guardado para as próximas casas,
    // mas ainda dá para trocá-lo nas casas e metas de agora.
    if (!isMissingTableError(e)) rethrow;
  }
  for (final m in houses) {
    if (m.userId == userId && m.displayName != name) {
      await repo.members.update(m.copyWith(displayName: name));
    }
  }
  for (final m in goals) {
    if (m.userId == userId && m.displayName != name) {
      await repo.goalMembers.update(m.copyWith(displayName: name));
    }
  }
}

/// Dá, troca ou tira o apelido de uma pessoa. [ownName] é o nome que ela
/// usa na casa ou meta, para o título e para quando o apelido sai.
Future<void> editNickname(
  BuildContext context,
  WidgetRef ref, {
  required String contactId,
  required String ownName,
}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (ref.read(namesUnavailableProvider)) {
    messenger?.showSnackBar(
      SnackBar(
        content: Text(
          tr('Os apelidos ainda não foram ativados no servidor do Spendle.'),
        ),
      ),
    );
    return;
  }
  final repo = ref.read(repositoryProvider);
  final userId = ref.read(userIdProvider);
  final current = (ref.read(contactNicknamesProvider).value ?? const [])
      .where((n) => n.contactId == contactId)
      .firstOrNull;
  final who = ownName.trim().isEmpty ? tr('esta pessoa') : ownName.trim();
  final typed = await showTextDialog(
    context,
    title: tr('Apelido para {0}', [who]),
    initial: current?.nickname ?? '',
    hint: tr('Ex.: Meu amor'),
    details: tr(
      'Só você vê. Deixe em branco para voltar ao nome que a pessoa escolheu.',
    ),
    okLabel: tr('Salvar'),
  );
  if (typed == null || !context.mounted) return;
  final nick = clipName(typed);
  if (nick == (current?.nickname ?? '')) return;
  await runGuarded(context, () async {
    if (nick.isEmpty) {
      if (current != null) await repo.nicknames.delete(current.id);
      return;
    }
    await repo.nicknames.upsert(
      current?.copyWith(nickname: nick) ??
          ContactNickname(
            id: nicknameId(userId, contactId),
            contactId: contactId,
            nickname: nick,
          ),
    );
  });
}
