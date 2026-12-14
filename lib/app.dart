import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'features/home/main_screen.dart';
import 'state/providers.dart';
import 'ui/theme/spendle_theme.dart';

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
      home: const MainScreen(),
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
        home: home,
      );
}
