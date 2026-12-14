import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/models.dart';
import '../../state/providers.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/spendle_widgets.dart';
import '../auth/auth.dart';
import '../financing/financing_screen.dart';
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
        'Alterar Tema',
        SpendleIcons.brush,
        () async {
          final id = await _showThemeDialog(context, settings.themeName);
          if (id != null) await save(settings.copyWith(themeName: id));
        },
      ),
      (
        'Financiamentos',
        SpendleIcons.house,
        () => _push(context, const FinancingScreen()),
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
