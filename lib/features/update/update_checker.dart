import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_config.dart';
import '../../ui/widgets/spendle_widgets.dart';
import 'apk_installer.dart';
import 'update_info.dart';

bool _checked = false;

/// No Android, compara a build instalada com o `version.json` do site. Se
/// houver versão nova, o app baixa o APK sozinho, em segundo plano, e depois
/// pergunta se pode instalar. A instalação é feita pelo próprio app, sem
/// navegador; no Android 12 ou mais novo ela não pede confirmação (depois que
/// o usuário libera o Spendle a instalar atualizações, uma vez só).
/// Se algo der errado, oferece baixar pelo navegador, como antes.
/// Na web não faz nada: o site já é sempre o mais novo.
Future<void> checkForUpdate(BuildContext context) async {
  if (_checked || kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
    return;
  }
  if (AppConfig.siteUrl.isEmpty) return;
  _checked = true;

  final UpdateInfo update;
  try {
    final info = await PackageInfo.fromPlatform();
    final installed = int.tryParse(info.buildNumber) ?? 0;
    final res = await http
        .get(
          Uri.parse(
            '${AppConfig.versionUrl}?t=${DateTime.now().millisecondsSinceEpoch}',
          ),
        )
        .timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) {
      _checked = false;
      return;
    }
    final found = parseUpdateInfo(
      res.body,
      installedBuild: installed,
      fallbackApkUrl: AppConfig.apkUrl,
    );
    if (found == null) {
      // Já está na mais nova: limpa o APK que serviu para chegar até aqui.
      unawaited(deleteOldApks().catchError((_) {}));
      return;
    }
    update = found;
  } catch (_) {
    // Sem internet ou site fora do ar: tenta de novo na próxima abertura.
    _checked = false;
    return;
  }

  final String apkPath;
  try {
    await deleteOldApks(keepBuild: update.build);
    apkPath = await downloadApk(update.apkUri, update.fileName);
  } catch (_) {
    if (context.mounted) await _offerBrowser(context, update);
    return;
  }
  if (!context.mounted) return;

  final install = await _ask(
    context,
    title: 'Atualização pronta',
    text:
        '${_versionLabel(update)} O Spendle fecha para atualizar; '
        'depois é só abrir de novo.',
    okLabel: 'Instalar',
    cancelLabel: 'Depois',
  );
  if (install != true || !context.mounted) {
    // Na próxima abertura pergunta de novo, sem baixar outra vez.
    _checked = false;
    return;
  }
  await _install(context, update, apkPath);
}

Future<void> _install(
  BuildContext context,
  UpdateInfo update,
  String apkPath,
) async {
  try {
    if (!await canInstallUpdates()) {
      if (!context.mounted) return;
      final allow = await _ask(
        context,
        title: 'Liberar atualizações',
        text:
            'Para o Spendle se atualizar sozinho, o Android pede uma '
            'permissão só uma vez. Na tela que abrir, ative "Permitir desta '
            'fonte" e volte para o app.',
        okLabel: 'Abrir ajustes',
        cancelLabel: 'Agora não',
      );
      if (allow != true) {
        _checked = false;
        return;
      }
      await _openPermissionAndWait();
      if (!await canInstallUpdates()) {
        _checked = false;
        return;
      }
    }
    final error = await installApk(apkPath);
    if (error == null) return;
    // APK com defeito ou recusado: apaga para baixar de novo na próxima vez.
    await deleteApk(apkPath);
  } catch (_) {
    // Cai no caminho antigo abaixo.
  }
  if (context.mounted) await _offerBrowser(context, update);
}

/// Abre a tela de permissão e espera o usuário voltar para o app.
Future<void> _openPermissionAndWait() async {
  final back = Completer<void>();
  final listener = AppLifecycleListener(
    onResume: () {
      if (!back.isCompleted) back.complete();
    },
  );
  try {
    await openInstallPermission();
    await back.future.timeout(const Duration(minutes: 5));
  } on TimeoutException {
    // Segue e confere a permissão do mesmo jeito.
  } finally {
    listener.dispose();
  }
}

/// Caminho antigo: baixar o APK pelo navegador.
Future<void> _offerBrowser(BuildContext context, UpdateInfo update) async {
  final open = await _ask(
    context,
    title: 'Nova versão disponível',
    text:
        '${_versionLabel(update)} Não deu para instalar pelo app. '
        'Baixe pelo navegador para atualizar.',
    okLabel: 'Baixar',
    cancelLabel: 'Depois',
  );
  if (open == true) {
    await launchUrl(update.apkUri, mode: LaunchMode.externalApplication);
  } else {
    _checked = false;
  }
}

String _versionLabel(UpdateInfo update) => update.version.isEmpty
    ? 'Versão nova.'
    : 'Versão ${update.version} (${update.build}).';

Future<bool?> _ask(
  BuildContext context, {
  required String title,
  required String text,
  required String okLabel,
  required String cancelLabel,
}) => showSpendleDialog<bool>(
  context,
  builder: (ctx) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      DialogLabel(title),
      const SizedBox(height: 8),
      Text(text, textAlign: TextAlign.center),
      const SizedBox(height: 20),
      DialogActions(
        cancelLabel: cancelLabel,
        okLabel: okLabel,
        onOk: () => Navigator.pop(ctx, true),
      ),
    ],
  ),
);
