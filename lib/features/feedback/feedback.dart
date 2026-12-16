import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/i18n.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/spendle_widgets.dart';
import '../settings/settings_screen.dart' show appVersionProvider;
import 'device_info.dart';

/// E-mail que recebe as sugestões e os avisos de erro de quem testa o app.
const feedbackEmail = 'spendle.suporte@gmail.com';

/// Nome da plataforma, como aparece no e-mail.
String platformName({required bool web, required TargetPlatform platform}) {
  if (web) return 'Web';
  return switch (platform) {
    TargetPlatform.android => 'Android',
    TargetPlatform.windows => 'Windows',
    TargetPlatform.linux => 'Linux',
    TargetPlatform.iOS => 'iOS',
    TargetPlatform.macOS => 'macOS',
    TargetPlatform.fuchsia => 'Fuchsia',
  };
}

/// Os detalhes que vão no fim do e-mail. Nada da conta (nem e-mail, nem
/// valores): só o que ajuda a repetir um erro.
List<(String, String)> feedbackDetails({
  required String? version,
  required String platform,
  required String system,
  required String language,
  required Size screen,
}) => [
  (tr('Versão do app'), version ?? '?'),
  (tr('Plataforma'), system.isEmpty ? platform : '$platform ($system)'),
  (tr('Idioma'), language),
  (tr('Tela'), '${screen.width.round()} x ${screen.height.round()}'),
];

/// Endereço `mailto:` com assunto e um começo de mensagem já preenchidos.
/// Os espaços viram %20 (não +), porque alguns apps de e-mail mostram o +.
Uri feedbackMailUri(List<(String, String)> details) {
  final body = [
    tr('Conte o problema ou a sua ideia:'),
    '',
    '',
    '',
    tr('Se foi um erro, o que você estava fazendo quando aconteceu?'),
    '',
    '',
    '',
    '---',
    for (final (label, value) in details) '$label: $value',
  ].join('\n');
  String enc(String s) => Uri.encodeComponent(s);
  return Uri.parse(
    'mailto:$feedbackEmail'
    '?subject=${enc(tr('Spendle: sugestão ou bug'))}'
    '&body=${enc(body)}',
  );
}

/// Como o endereço `mailto:` é aberto. Os testes trocam por um falso.
@visibleForTesting
Future<bool> Function(Uri uri) openMail = launchUrl;

/// Abre o app de e-mail com a mensagem começada. Se não houver app de
/// e-mail (comum no Windows e na web), mostra o endereço para copiar.
Future<void> sendFeedback(BuildContext context, WidgetRef ref) async {
  final version = await ref
      .read(appVersionProvider.future)
      .catchError((_) => null);
  if (!context.mounted) return;
  final details = feedbackDetails(
    version: version,
    platform: platformName(web: kIsWeb, platform: defaultTargetPlatform),
    system: systemVersion(),
    language: I18n.instance.language.nativeName,
    screen: MediaQuery.sizeOf(context),
  );
  final uri = feedbackMailUri(details);
  var opened = false;
  try {
    opened = await openMail(uri);
  } catch (_) {
    opened = false;
  }
  if (!opened && context.mounted) await _showAddress(context);
}

Future<void> _showAddress(BuildContext context) => showSpendleDialog<void>(
  context,
  builder: (ctx) {
    final c = SpendleColors.of(ctx);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DialogLabel(tr('Enviar sugestão ou bug')),
        Text(
          tr(
            'Não achei um app de e-mail neste aparelho. Mande a sua '
            'mensagem para:',
          ),
          textAlign: TextAlign.center,
          style: TextStyle(color: c.muted, fontSize: 12),
        ),
        const SizedBox(height: 12),
        SelectableText(
          feedbackEmail,
          textAlign: TextAlign.center,
          style: TextStyle(color: c.text, fontWeight: FontWeight.bold),
        ),
        DialogActions(
          okLabel: tr('Copiar e-mail'),
          cancelLabel: tr('Fechar'),
          onOk: () {
            Clipboard.setData(const ClipboardData(text: feedbackEmail));
            Navigator.of(ctx).pop();
            ScaffoldMessenger.maybeOf(context)
                ?.showSnackBar(SnackBar(content: Text(tr('E-mail copiado.'))));
          },
        ),
      ],
    );
  },
);
