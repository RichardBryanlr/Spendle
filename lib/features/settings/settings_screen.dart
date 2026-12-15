import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/secondary_screen.dart';
import '../../ui/widgets/spendle_widgets.dart';
import 'settings_menu.dart';

/// Versão instalada, como "Versão 1.0.0 · build 19". O número do build é o
/// mesmo da publicação (o número da execução do "Publicar"), então dá para
/// conferir se o celular já está na versão mais nova. Null se não der para ler.
final appVersionProvider = FutureProvider<String?>((ref) async {
  try {
    final info = await PackageInfo.fromPlatform();
    return formatAppVersion(info.version, info.buildNumber);
  } catch (_) {
    return null;
  }
});

String formatAppVersion(String version, String build) =>
    build.isEmpty ? 'Versão $version' : 'Versão $version · build $build';

/// Aba "Ajustes" do celular: os itens do menu da engrenagem numa tela.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = SpendleColors.of(context);
    final items = settingsItems(context, ref, withVouchers: true);
    final version = ref.watch(appVersionProvider).value;
    return SecondaryScreen(
      title: 'Ajustes',
      center: Text('Spendle', style: TextStyle(color: c.text, fontSize: 14)),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          for (final (label, icon, action) in items) ...[
            PillButton(
              label: label,
              icon: icon,
              primary: label != 'Sair da conta',
              onPressed: action,
            ),
            const SizedBox(height: 12),
          ],
          if (version != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                version,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: c.text.withValues(alpha: 0.6),
                  fontSize: 12,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
