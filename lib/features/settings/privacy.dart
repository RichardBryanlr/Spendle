import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_config.dart';
import '../../core/i18n.dart';
import '../../data/friendly_error.dart';
import '../../data/repositories/account_repository.dart';
import '../../state/providers.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/spendle_widgets.dart';
import '../auth/auth.dart';
import '../notifications/notification_purchases.dart';
import '../offline/offline_status.dart';
import '../../state/usage_stats_providers.dart';

/// Páginas publicadas junto com o site (pasta web/). Vazio quando o app foi
/// compilado sem SITE_URL, e aí os links não aparecem.
String privacyPolicyUrl([String site = AppConfig.siteUrl]) =>
    site.isEmpty ? '' : '${_trimSlash(site)}/privacidade.html';
String termsUrl([String site = AppConfig.siteUrl]) =>
    site.isEmpty ? '' : '${_trimSlash(site)}/termos.html';

String _trimSlash(String s) =>
    s.endsWith('/') ? s.substring(0, s.length - 1) : s;

Future<void> openPolicyPage(String url) async {
  final uri = Uri.tryParse(url);
  if (uri == null || uri.scheme != 'https') return;
  await launchUrl(uri, mode: LaunchMode.externalApplication);
}

/// Nome do arquivo com a data de hoje, como spendle-dados-2026-12-15.json.
String exportFileName(DateTime now) =>
    'spendle-dados-${now.year.toString().padLeft(4, '0')}-'
    '${now.month.toString().padLeft(2, '0')}-'
    '${now.day.toString().padLeft(2, '0')}.json';

/// Junta os dados da conta com o que só existe neste aparelho e formata.
String buildExportJson(
  Map<String, dynamic> account,
  List<Map<String, dynamic>> devicePurchases,
) {
  final all = {
    ...account,
    'aparelho': {'compras_das_notificacoes': devicePurchases},
  };
  return const JsonEncoder.withIndent('  ').convert(all);
}

/// Baixa um arquivo JSON com todos os dados da conta (LGPD, art. 18).
Future<void> exportMyData(BuildContext context, WidgetRef ref) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final repo = ref.read(repositoryProvider);
  try {
    final account = await repo.account.exportData();
    final device = await ref
        .read(notificationPurchasesProvider.notifier)
        .exportDevice();
    final pending = ref.read(offlineSyncProvider)?.pendingCount ?? 0;
    final json = buildExportJson(account, device);
    final saved = await FilePicker.saveFile(
      fileName: exportFileName(DateTime.now()),
      bytes: Uint8List.fromList(utf8.encode(json)),
      mimeType: 'application/json',
      dialogTitle: tr('Salvar os seus dados'),
    );
    if (saved != null) {
      messenger?.showSnackBar(
        SnackBar(
          content: Text(
            pending == 0
                ? tr('Seus dados foram salvos.')
                : tr(
                    'Seus dados foram salvos. {0} alterações feitas sem internet ainda não chegaram ao servidor e ficaram fora do arquivo.',
                    ['$pending'],
                  ),
          ),
        ),
      );
    }
  } catch (e) {
    messenger?.showSnackBar(
      SnackBar(
        content: Text(
          tr('Não foi possível baixar os dados: {0}', [friendlyError(e)]),
        ),
      ),
    );
  }
}

/// Roda cada passo e segue para o próximo mesmo se um falhar, para sair da
/// conta nunca travar por causa da limpeza.
Future<void> runCleanup(List<Future<void> Function()> steps) async {
  for (final step in steps) {
    try {
      await step();
    } catch (e) {
      debugPrint('Spendle: um passo da limpeza falhou: $e');
    }
  }
}

/// Pede a palavra EXCLUIR e apaga a conta, os dados dela e a cópia deste
/// aparelho. Depois sai da conta.
Future<void> deleteMyAccount(BuildContext context, WidgetRef ref) async {
  final auth = ref.read(authServiceProvider);
  if (auth == null) return;
  if (!await confirmDeleteAccount(context) || !context.mounted) return;
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    await ref.read(repositoryProvider).account.deleteAccount();
  } catch (e) {
    messenger?.showSnackBar(
      SnackBar(
        content: Text(
          tr('Não foi possível excluir a conta: {0}', [friendlyError(e)]),
        ),
      ),
    );
    return;
  }
  final offline = ref.read(offlineSyncProvider);
  final purchases = ref.read(notificationPurchasesProvider.notifier);
  final stats = ref.read(usageStatsConsentProvider.notifier);
  // A conta já não existe: a sessão tem de sair do aparelho mesmo que algum
  // passo da limpeza falhe.
  await runCleanup([
    () async => offline?.clearDevice(),
    purchases.clearDevice,
    stats.clearDevice,
    auth.signOut,
  ]);
  messenger?.showSnackBar(
    SnackBar(content: Text(tr('Sua conta e seus dados foram excluídos.'))),
  );
}

/// true só depois de a pessoa digitar a palavra e tocar em Excluir.
Future<bool> confirmDeleteAccount(BuildContext context) async =>
    await showSpendleDialog<bool>(
      context,
      builder: (ctx) => const _DeleteAccountDialog(),
    ) ??
    false;

class _DeleteAccountDialog extends StatefulWidget {
  const _DeleteAccountDialog();

  @override
  State<_DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends State<_DeleteAccountDialog> {
  final _word = TextEditingController();

  @override
  void dispose() {
    _word.dispose();
    super.dispose();
  }

  bool get _typed => _word.text.trim().toUpperCase() == deleteAccountWord;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const DialogLabel('Excluir a conta?'),
        Text(
          tr(
            'Isso apaga a sua conta e tudo o que você lançou, e não dá para desfazer. O que você lançou numa casa compartilhada fica com quem cuida dela. As suas contribuições em metas saem das metas. Se quiser uma cópia, baixe os seus dados antes.',
          ),
          textAlign: TextAlign.center,
          style: TextStyle(color: c.muted, fontSize: 12),
        ),
        const SizedBox(height: 12),
        Text(
          tr('Para confirmar, digite {0}.', [deleteAccountWord]),
          textAlign: TextAlign.center,
          style: TextStyle(color: c.text, fontSize: 13),
        ),
        const SizedBox(height: 8),
        PillTextField(
          controller: _word,
          hint: deleteAccountWord,
          autofocus: true,
          onChanged: (_) => setState(() {}),
        ),
        DialogActions(
          okLabel: 'Excluir a conta',
          danger: true,
          okEnabled: _typed,
          // okEnabled só muda a cor: a palavra é conferida aqui.
          onOk: () {
            if (_typed) Navigator.of(context).pop(true);
          },
        ),
      ],
    );
  }
}
