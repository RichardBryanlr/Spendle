import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_config.dart';
import '../../ui/widgets/spendle_widgets.dart';

bool _checked = false;

/// No Android, compara o número da versão instalada com o `version.json`
/// do site. Se houver versão nova, oferece baixar o APK (o Android pede um
/// toque para instalar). Na web não faz nada: o site já é sempre o mais novo.
Future<void> checkForUpdate(BuildContext context) async {
  if (_checked || kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
    return;
  }
  if (AppConfig.siteUrl.isEmpty) return;
  _checked = true;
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
    if (res.statusCode != 200) return;
    final json = jsonDecode(res.body) as Map<String, dynamic>;
    final latest = (json['build'] as num?)?.toInt() ?? 0;
    if (latest <= installed || !context.mounted) return;

    final version = json['version'] as String? ?? '';
    final update = await showSpendleDialog<bool>(
      context,
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const DialogLabel('Nova versão disponível'),
          const SizedBox(height: 8),
          Text(
            version.isEmpty
                ? 'Baixe e instale para atualizar o Spendle.'
                : 'Versão $version ($latest).',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 20),
          DialogActions(
            cancelLabel: 'Depois',
            okLabel: 'Atualizar',
            onOk: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );
    if (update == true) {
      await launchUrl(
        Uri.parse(AppConfig.apkUrl),
        mode: LaunchMode.externalApplication,
      );
    }
  } catch (_) {
    // Sem internet ou site fora do ar: tenta de novo na próxima abertura.
    _checked = false;
  }
}
