import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'features/home/home_shell.dart';
import 'features/update/update_checker.dart';
import 'state/providers.dart';
import 'ui/theme/spendle_theme.dart';
import 'ui/widgets/sheet.dart';

const _locales = [Locale('pt', 'BR')];
final _delegates = GlobalMaterialLocalizations.delegates;

/// App já autenticado (ou em modo demonstração). O tema vem das
/// configurações do usuário, então muda em todos os aparelhos ao mesmo tempo.
class SpendleApp extends ConsumerWidget {
  const SpendleApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeId = ref.watch(settingsProvider).value?.themeName;
    return MaterialApp(
      title: 'Spendle',
      debugShowCheckedModeBanner: false,
      theme: SpendleColors.byId(themeId).toThemeData(),
      locale: _locales.first,
      supportedLocales: _locales,
      localizationsDelegates: _delegates,
      navigatorKey: updateNavigatorKey,
      // A faixa da atualização fica por cima de todas as telas.
      builder: (context, child) => SheetHost(
        child: Stack(
          children: [
            child!,
            const Material(
              type: MaterialType.transparency,
              child: UpdateBanner(),
            ),
          ],
        ),
      ),
      home: const HomeShell(),
    );
  }
}

/// MaterialApp mínimo para telas fora da sessão (login, erros de config).
class BareApp extends StatelessWidget {
  const BareApp({super.key, required this.home});

  final Widget home;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Spendle',
    debugShowCheckedModeBanner: false,
    theme: SpendleColors.all.first.toThemeData(),
    locale: _locales.first,
    supportedLocales: _locales,
    localizationsDelegates: _delegates,
    builder: (context, child) => SheetHost(child: child!),
    home: home,
  );
}
