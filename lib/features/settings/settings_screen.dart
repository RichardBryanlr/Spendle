import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/secondary_screen.dart';
import '../../ui/widgets/spendle_widgets.dart';
import 'settings_menu.dart';

/// Aba "Ajustes" do celular: os itens do menu da engrenagem numa tela.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = SpendleColors.of(context);
    final items = settingsItems(context, ref, withVouchers: true);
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
        ],
      ),
    );
  }
}
