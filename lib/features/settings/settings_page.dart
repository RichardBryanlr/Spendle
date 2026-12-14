import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/money.dart';
import '../../data/models/models.dart';
import '../../state/providers.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/common.dart';
import '../../ui/widgets/money_field.dart';
import '../auth/auth.dart';

/// Configurações: salário, reserva, fechamento da fatura, tema e conta.
class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final repo = ref.read(repositoryProvider);
    final auth = ref.watch(authServiceProvider);

    Future<void> save(UserSettings updated) =>
        runGuarded(context, () => repo.settings.upsert(updated));

    Future<void> editMoney(String title, int current, void Function(int) apply) async {
      var value = current;
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: SizedBox(
            width: 300,
            child: MoneyField(initialCents: current, autofocus: true, onChanged: (v) => value = v),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Salvar')),
          ],
        ),
      );
      if (ok ?? false) apply(value);
    }

    return AsyncBody(
      value: settings,
      builder: (s) => ListView(
        padding: const EdgeInsets.all(8),
        children: [
          SectionCard(
            title: 'Finanças',
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.payments_outlined),
                  title: const Text('Salário mensal'),
                  trailing: Text(formatCents(s.salaryCents)),
                  onTap: () => editMoney('Salário mensal', s.salaryCents, (v) => save(s.copyWith(salaryCents: v))),
                ),
                ListTile(
                  leading: const Icon(Icons.savings_outlined),
                  title: const Text('Reserva (lazer / avulsos)'),
                  trailing: Text(formatCents(s.reserveCents)),
                  onTap: () => editMoney('Reserva', s.reserveCents, (v) => save(s.copyWith(reserveCents: v))),
                ),
                ListTile(
                  leading: const Icon(Icons.event_repeat),
                  title: const Text('Dia de fechamento da fatura'),
                  subtitle: const Text('Compras a partir deste dia vão para a próxima fatura.'),
                  trailing: DropdownButton<int>(
                    value: s.closingDay,
                    items: [
                      for (var d = 1; d <= 31; d++) DropdownMenuItem(value: d, child: Text('$d')),
                    ],
                    onChanged: (d) => d == null ? null : save(s.copyWith(closingDay: d)),
                  ),
                ),
              ],
            ),
          ),
          SectionCard(
            title: 'Tema',
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final t in SpendleTheme.all)
                  ChoiceChip(
                    avatar: CircleAvatar(backgroundColor: t.primary),
                    label: Text(t.label),
                    selected: s.themeName == t.id,
                    onSelected: (_) => save(s.copyWith(themeName: t.id)),
                  ),
              ],
            ),
          ),
          SectionCard(
            title: 'Conta',
            child: auth == null
                ? const ListTile(
                    leading: Icon(Icons.cloud_off),
                    title: Text('Modo demonstração'),
                    subtitle: Text(
                      'Os dados ficam só neste aparelho e somem ao fechar. '
                      'Configure o Supabase (veja o README) para sincronizar.',
                    ),
                  )
                : ListTile(
                    leading: const Icon(Icons.logout),
                    title: Text(auth.currentEmail ?? ''),
                    subtitle: const Text('Sair'),
                    onTap: auth.signOut,
                  ),
          ),
        ],
      ),
    );
  }
}
