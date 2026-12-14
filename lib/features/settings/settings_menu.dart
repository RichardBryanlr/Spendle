import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/models.dart';
import '../../state/providers.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/spendle_widgets.dart';
import '../auth/auth.dart';
import '../households/households_screen.dart';
import '../insights/insights_screen.dart';

/// Menu da engrenagem (ConfigMenu do protótipo).
Future<void> showSettingsMenu(BuildContext context, WidgetRef ref) async {
  final settings = ref.read(settingsProvider).value;
  if (settings == null) return;
  final repo = ref.read(repositoryProvider);
  final auth = ref.read(authServiceProvider);

  Future<void> save(UserSettings s) =>
      runGuarded(context, () => repo.settings.upsert(s));

  await showPillMenu(
    context,
    items: [
      (
        'Editar Salário',
        SpendleIcons.pencil,
        () async {
          final v = await showMoneyDialog(
            context,
            title: 'Salário Mensal:',
            cents: settings.salaryCents,
          );
          if (v != null) await save(settings.copyWith(salaryCents: v));
        },
      ),
      (
        'Alterar Tema',
        SpendleIcons.brush,
        () async {
          final id = await _showThemeDialog(context, settings.themeName);
          if (id != null) await save(settings.copyWith(themeName: id));
        },
      ),
      (
        'Definir fechamento da fatura',
        null,
        () async {
          final day = await _showClosingDayDialog(context, settings.closingDay);
          if (day != null) await save(settings.copyWith(closingDay: day));
        },
      ),
      (
        'Casas compartilhadas',
        SpendleIcons.house,
        () => _push(context, const HouseholdsScreen()),
      ),
      (
        'Resumo do mês',
        SpendleIcons.sparkle,
        () => _push(context, const InsightsScreen()),
      ),
      if (auth != null) ('Sair da conta', null, auth.signOut),
    ],
  );
}

void _push(BuildContext context, Widget screen) => Navigator.of(context).push(
  PageRouteBuilder(
    pageBuilder: (_, _, _) => screen,
    transitionsBuilder: (_, anim, _, child) =>
        FadeTransition(opacity: anim, child: child),
  ),
);

Future<String?> _showThemeDialog(BuildContext context, String current) {
  return showSpendleDialog<String>(
    context,
    width: 440,
    builder: (ctx) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const DialogLabel('Temas'),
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
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              t.label,
                              maxLines: 1,
                              style: TextStyle(
                                color: t.text,
                                fontWeight: FontWeight.w600,
                                fontSize: 13,
                              ),
                            ),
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

Future<int?> _showClosingDayDialog(BuildContext context, int current) {
  final controller = TextEditingController(text: '$current');
  int? parse() {
    final v = int.tryParse(controller.text.trim());
    return v != null && v >= 1 && v <= 31 ? v : null;
  }

  return showSpendleDialog<int>(
    context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const DialogLabel('Dia de fechamento da fatura:'),
          PillTextField(
            controller: controller,
            autofocus: true,
            error: parse() == null,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 10),
          Text(
            'Compras feitas a partir deste dia entram na fatura do mês seguinte.',
            textAlign: TextAlign.center,
            style: TextStyle(color: SpendleColors.of(ctx).muted, fontSize: 12),
          ),
          DialogActions(
            okEnabled: parse() != null,
            onOk: () {
              final v = parse();
              if (v != null) Navigator.of(ctx).pop(v);
            },
          ),
        ],
      ),
    ),
  ).whenComplete(controller.dispose);
}
