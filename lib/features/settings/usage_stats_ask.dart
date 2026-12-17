import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/i18n.dart';
import '../../core/usage_stats.dart';
import '../../state/usage_stats_providers.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/form_help.dart';
import '../../ui/widgets/spendle_widgets.dart';
import '../auth/auth.dart' show authServiceProvider;
import '../tutorial/tab_intro.dart' show tabIntroOpen;

/// Na primeira abertura depois da atualização (com conta), pergunta se a
/// pessoa quer ajudar a melhorar o Spendle. "Participar" é o botão em
/// destaque, mas a chave só liga quando a pessoa toca nele: começa
/// desligada. Aparece uma vez por pessoa neste aparelho; sair da conta
/// apaga a resposta.
Future<void> showUsageStatsAskIfNeeded(
  BuildContext context,
  WidgetRef ref,
) async {
  // Sem conta (modo demonstração) não há o que mandar: pergunta depois de
  // entrar.
  if (ref.read(authServiceProvider) == null || tabIntroOpen) return;
  final SharedPreferences prefs;
  try {
    prefs = await SharedPreferences.getInstance();
  } catch (_) {
    return;
  }
  if (prefs.getBool(UsageStatsConsentNotifier.askedKey) ?? false) return;
  final notifier = ref.read(usageStatsConsentProvider.notifier);
  // Quem já ligou em Ajustes não precisa da pergunta.
  if (prefs.getBool(UsageStatsConsentNotifier.enabledKey) ?? false) {
    await notifier.markAsked();
    return;
  }
  if (!context.mounted) return;
  // Marca antes de abrir: se o app fechar com a pergunta aberta, não
  // insiste.
  await notifier.markAsked();
  if (!context.mounted) return;
  final join = await showSpendleDialog<bool>(
    context,
    width: 420,
    builder: (_) => const UsageStatsAsk(),
  );
  if (join == true) await notifier.setEnabled(true);
}

/// A pergunta: o que é, em poucas linhas, e o detalhe atrás do "i".
class UsageStatsAsk extends StatelessWidget {
  const UsageStatsAsk({super.key});

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final text = TextStyle(
      color: c.text.withValues(alpha: 0.85),
      fontSize: 13.5,
      height: 1.45,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Flexible(child: DialogLabel(tr('Ajudar a melhorar o Spendle'))),
            Padding(
              padding: const EdgeInsets.only(left: 2, bottom: 8),
              child: InfoButton(
                title: tr('O que o resumo leva'),
                builder: (_) => const UsageStatsDetails(),
              ),
            ),
          ],
        ),
        Text(
          tr(
            'Quer mandar um resumo do seu mês, em faixas e sem o seu nome? Ele ajuda a acertar as contas do app: reserva, 13º, férias, vales, financiamentos e sugestões.',
          ),
          textAlign: TextAlign.center,
          style: text,
        ),
        const SizedBox(height: 10),
        Text(
          tr(
            'Por enquanto nada é enviado: o app guarda a sua escolha e avisa antes de o envio começar. Dá para mudar quando quiser em Ajustes.',
          ),
          textAlign: TextAlign.center,
          style: TextStyle(color: c.muted, fontSize: 12, height: 1.4),
        ),
        DialogActions(
          okLabel: tr('Participar'),
          cancelLabel: tr('Agora não'),
          onOk: () => Navigator.of(context).pop(true),
        ),
      ],
    );
  }
}

/// O detalhe do botão de info: cada assunto do resumo e a regra que ele
/// ajuda a ajustar, e o que nunca vai.
class UsageStatsDetails extends StatelessWidget {
  const UsageStatsDetails({super.key});

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final small = TextStyle(
      color: c.text.withValues(alpha: 0.75),
      fontSize: 12.5,
      height: 1.4,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          tr(
            'Um resumo por mês, só com faixas como "de 30% a 35% da renda". Cada parte serve para acertar uma conta:',
          ),
          style: small.copyWith(color: c.text),
        ),
        const SizedBox(height: 10),
        for (final (title, purpose) in statsTopics())
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: c.text,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(purpose, style: small),
              ],
            ),
          ),
        const SizedBox(height: 4),
        Text(
          tr(
            'Nunca vão valores exatos, nomes de gastos, lojas, cartões, casas, metas ou pessoas, nem a sua conta ou o seu e-mail. Em Ajustes > Seus dados e a conta > Ajudar a melhorar o Spendle você vê o resumo do último mês como ele iria.',
          ),
          style: small,
        ),
      ],
    );
  }
}
