import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/i18n.dart';
import '../../core/usage_stats.dart';
import '../../state/usage_stats_providers.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/glass.dart';
import '../../ui/widgets/secondary_screen.dart';
import '../../ui/widgets/spendle_widgets.dart';
import '../notifications/notifications_screen.dart' show SettingsSwitchRow;
import 'privacy.dart';

/// Ajustes > Seus dados e a conta > Ajudar a melhorar o Spendle.
///
/// Explica o que seria enviado, guarda a escolha (desligada por padrão) e
/// mostra o resumo do último mês fechado, exatamente como iria. Hoje nada é
/// enviado: a tela diz isso com todas as letras.
class UsageStatsScreen extends ConsumerWidget {
  const UsageStatsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = SpendleColors.of(context);
    final consent = ref.watch(usageStatsConsentProvider);
    final preview = ref.watch(monthStatsPreviewProvider);
    final month = lastClosedMonth();
    final text = TextStyle(color: c.text, fontSize: 13, height: 1.45);

    Widget bullet(String t) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 6, right: 8),
            child: CircleAvatar(radius: 3, backgroundColor: c.strong),
          ),
          Expanded(child: Text(t, style: text)),
        ],
      ),
    );

    Widget card(Widget child) => Glass(
      radius: 22,
      color: c.area,
      opacity: 0.55,
      blur: 14,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
        child: child,
      ),
    );

    final stats = preview.value;
    return SecondaryScreen(
      title: tr('Ajudar a melhorar o Spendle'),
      center: const SizedBox.shrink(),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          card(
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  tr(
                    'Se você quiser, o Spendle pode usar um resumo do seu mês, em faixas e sem o seu nome, para acertar as contas do app com o que acontece de verdade.',
                  ),
                  style: text.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 12),
                bullet(
                  tr(
                    'Só vão faixas, como "de 30% a 35% da renda". Nunca valores exatos, nomes de gastos, lojas, cartões, casas ou metas.',
                  ),
                ),
                bullet(
                  tr(
                    'O resumo não leva a sua conta, o seu e-mail nem o seu nome.',
                  ),
                ),
                bullet(
                  tr(
                    'Por enquanto nada é enviado. A chave só guarda a sua escolha neste aparelho, e o app vai avisar antes de o envio começar.',
                  ),
                ),
                bullet(tr('Dá para desligar quando quiser.')),
              ],
            ),
          ),
          const SizedBox(height: 14),
          SettingsSwitchRow(
            label: tr('Ajudar a melhorar o Spendle'),
            hint: consent.enabled
                ? tr('Ligado neste aparelho')
                : tr('Começa desligado'),
            value: consent.enabled,
            onChanged: consent.loaded
                ? (v) =>
                      ref.read(usageStatsConsentProvider.notifier).setEnabled(v)
                : null,
          ),
          const SizedBox(height: 18),
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
            child: Text(
              tr('O que iria de {0}', [month.longLabel()]),
              style: TextStyle(
                color: c.text,
                fontWeight: FontWeight.w700,
                fontSize: 14,
              ),
            ),
          ),
          card(
            preview.isLoading && stats == null
                ? const Padding(
                    padding: EdgeInsets.all(12),
                    child: Center(child: CircularProgressIndicator()),
                  )
                : stats == null
                ? Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      tr(
                        'Ainda não há renda nem gastos deste mês para resumir.',
                      ),
                      style: text.copyWith(color: c.muted),
                    ),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final (i, group) in describeMonthStats(
                        stats,
                      ).indexed) ...[
                        if (i > 0)
                          Divider(
                            height: 18,
                            color: c.text.withValues(alpha: 0.12),
                          ),
                        _GroupHeader(group: group),
                        for (final (label, value) in group.rows)
                          _StatRow(label: label, value: value),
                      ],
                      const SizedBox(height: 4),
                      Text(
                        tr(
                          'As partes são da renda do mês. Delivery já está dentro dos avulsos, e assinaturas dentro das despesas fixas.',
                        ),
                        style: TextStyle(
                          color: c.text.withValues(alpha: 0.7),
                          fontSize: 11.5,
                          height: 1.35,
                        ),
                      ),
                      const SizedBox(height: 6),
                    ],
                  ),
          ),
          if (privacyPolicyUrl().isNotEmpty) ...[
            const SizedBox(height: 14),
            PillButton(
              label: tr('Política de privacidade'),
              icon: SpendleIcons.shield,
              primary: false,
              onPressed: () => openPolicyPage(privacyPolicyUrl()),
            ),
          ],
        ],
      ),
    );
  }
}

class _GroupHeader extends StatelessWidget {
  const _GroupHeader({required this.group});

  final StatsGroup group;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            group.title,
            style: TextStyle(
              color: c.strong,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            group.purpose,
            style: TextStyle(
              color: c.text.withValues(alpha: 0.7),
              fontSize: 11.5,
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }
}

class _StatRow extends StatelessWidget {
  const _StatRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 5,
            child: Text(label, style: TextStyle(color: c.text, fontSize: 13)),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 4,
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: TextStyle(
                color: c.text,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
