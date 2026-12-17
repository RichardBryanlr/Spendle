import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/providers.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/spendle_widgets.dart';
import '../auth/auth.dart';
import '../bill_import/bill_import_screen.dart';
import '../feedback/feedback.dart';
import '../companies/companies_screen.dart';
import '../emergency/emergency_screen.dart';
import '../financing/financing_screen.dart';
import '../goals/goals_screen.dart';
import '../households/households_screen.dart';
import '../insights/insights_screen.dart';
import '../insights/suggestions_view.dart';
import '../notifications/notification_bridge.dart';
import '../notifications/notification_purchases.dart';
import '../notifications/notifications_screen.dart';
import '../offline/offline_status.dart';
import '../support/support.dart';
import '../../state/usage_stats_providers.dart';
import '../../core/i18n.dart';
import 'language.dart';
import 'about_you.dart';
import 'privacy.dart';
import 'usage_stats_screen.dart';

/// Itens das configurações: os mesmos no menu da engrenagem (computador)
/// e na aba Ajustes (celular).
List<(String, SpendleIcons?, VoidCallback)> settingsItems(
  BuildContext context,
  WidgetRef ref,
) {
  final repo = ref.read(repositoryProvider);
  final auth = ref.read(authServiceProvider);
  // O apoio só aparece quando o dono do app preencheu os dados (ou para o
  // próprio dono, que precisa ver como fica).
  final admin = ref.read(isAppAdminProvider).value ?? false;
  final support = ref.read(supportInfoProvider).value;
  final showSupport = admin || (support != null && !support.isEmpty);

  Future<void> changeTheme() async {
    final settings = ref.read(settingsProvider).value;
    if (settings == null) return;
    final id = await _showThemeDialog(context, settings.themeName);
    if (id != null && context.mounted) {
      await runGuarded(
        context,
        () => repo.settings.upsert(settings.copyWith(themeName: id)),
      );
    }
  }

  return [
    if (showSupport)
      ('Apoiar o Spendle', SpendleIcons.heart, () => showSupportSheet(context)),
    // O nome (só com conta: é o que os outros veem nas casas e metas) e o
    // salário bruto e o líquido.
    ('Sobre você', SpendleIcons.user, () => showAboutYou(context, ref)),
    ('Alterar Tema', SpendleIcons.brush, changeTheme),
    ('Idioma', SpendleIcons.globe, () => showLanguagePicker(context)),
    ('Moeda', SpendleIcons.addMoney, () => showCurrencyPicker(context)),
    (
      'Financiamentos',
      SpendleIcons.key,
      () => pushScreen(context, const FinancingScreen()),
    ),
    (
      'Empresas',
      SpendleIcons.briefcase,
      () => pushScreen(context, const CompaniesScreen()),
    ),
    (
      'Metas',
      SpendleIcons.addMoney,
      () => pushScreen(context, const GoalsScreen()),
    ),
    (
      'Reserva de emergência',
      SpendleIcons.shield,
      () => pushScreen(context, const EmergencyFundScreen()),
    ),
    (
      'Casas compartilhadas',
      SpendleIcons.people,
      () => pushScreen(context, const HouseholdsScreen()),
    ),
    // Só o app de Android consegue ler as notificações dos bancos.
    if (ref.read(notificationBridgeProvider).supported)
      (
        'Compras pelas notificações',
        SpendleIcons.receipt,
        () => pushScreen(context, const NotificationsScreen()),
      ),
    (
      'Importar fatura do banco',
      SpendleIcons.receipt,
      () => pushScreen(context, const BillImportScreen()),
    ),
    (
      'Resumo do mês',
      SpendleIcons.sparkle,
      () => pushScreen(context, const InsightsScreen()),
    ),
    ('Sugestões', SpendleIcons.sparkle, () => showSuggestionSettings(context)),
    (
      'Enviar sugestão ou bug',
      SpendleIcons.pencil,
      () => sendFeedback(context, ref),
    ),
    if (admin)
      (
        'Dados do apoio',
        SpendleIcons.pix,
        () => pushScreen(context, const SupportAdminScreen()),
      ),
    (
      'Ajudar a melhorar o Spendle',
      SpendleIcons.sparkle,
      () => pushScreen(context, const UsageStatsScreen()),
    ),
    (
      'Baixar meus dados',
      SpendleIcons.downArrow,
      () => exportMyData(context, ref),
    ),
    if (privacyPolicyUrl().isNotEmpty)
      (
        'Política de privacidade',
        SpendleIcons.shield,
        () => openPolicyPage(privacyPolicyUrl()),
      ),
    if (termsUrl().isNotEmpty)
      ('Termos de uso', SpendleIcons.book, () => openPolicyPage(termsUrl())),
    if (auth != null)
      (
        'Excluir a conta',
        SpendleIcons.trash,
        () => deleteMyAccount(context, ref),
      ),
    if (auth != null)
      (
        'Sair da conta',
        SpendleIcons.logout,
        () async {
          final sync = ref.read(offlineSyncProvider);
          if (!await forgetOfflineDataBeforeSignOut(context, sync)) return;
          await runCleanup([
            ref.read(notificationPurchasesProvider.notifier).clearDevice,
            ref.read(usageStatsConsentProvider.notifier).clearDevice,
            auth.signOut,
          ]);
        },
      ),
  ];
}

/// Menu da engrenagem (ConfigMenu do protótipo).
Future<void> showSettingsMenu(BuildContext context, WidgetRef ref) async {
  if (ref.read(settingsProvider).value == null) return;
  // Espera saber se há apoio e se a conta é a do dono (respostas rápidas;
  // sem internet, os dois voltam vazios).
  await Future.wait([
    ref.read(isAppAdminProvider.future),
    ref.read(supportInfoProvider.future),
  ]);
  if (!context.mounted) return;
  await showPillMenu(context, items: settingsItems(context, ref));
}

Future<String?> _showThemeDialog(BuildContext context, String current) {
  return showSpendleDialog<String>(
    context,
    width: 440,
    builder: (ctx) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DialogLabel(tr('Temas')),
        ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * 0.6,
          ),
          child: GridView.count(
            shrinkWrap: true,
            crossAxisCount: 2,
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 3.2,
            children: [
              for (final t in SpendleColors.all)
                Material(
                  color: t.window,
                  shape: StadiumBorder(
                    side: BorderSide(
                      color: t.brightness == Brightness.dark
                          ? t.mainButtons
                          : t.text,
                      width: t.id == current ? 3 : 1,
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => Navigator.of(ctx).pop(t.id),
                    child: Row(
                      children: [
                        const SizedBox(width: 10),
                        CircleAvatar(radius: 8, backgroundColor: t.mainButtons),
                        const SizedBox(width: 3),
                        CircleAvatar(radius: 8, backgroundColor: t.accent),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  tr(t.label),
                                  maxLines: 1,
                                  style: TextStyle(
                                    color: t.text,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                              // O tema padrão do Spendle é o musgo e lima.
                              if (t.id == SpendleColors.defaultId)
                                Text(
                                  tr('Padrão'),
                                  maxLines: 1,
                                  style: TextStyle(
                                    color: t.text.withValues(alpha: 0.75),
                                    fontSize: 10.5,
                                    height: 1.1,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}
