import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/i18n.dart';
import 'features/bill_import/shared_bill_watcher.dart';
import 'features/home/home_shell.dart';
import 'features/notifications/notification_watcher.dart';
import 'features/offline/offline_status.dart';
import 'features/update/update_checker.dart';
import 'state/providers.dart';
import 'ui/theme/spendle_theme.dart';
import 'ui/widgets/sheet.dart';

final _locales = [
  for (final l in AppLanguage.values) Locale(l.code, l.country),
];

Locale get _currentLocale =>
    Locale(I18n.instance.language.code, I18n.instance.language.country);
final _delegates = GlobalMaterialLocalizations.delegates;

/// App já autenticado (ou em modo demonstração). O tema vem das
/// configurações do usuário, então muda em todos os aparelhos ao mesmo tempo.
class SpendleApp extends ConsumerWidget {
  const SpendleApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeId = ref.watch(settingsProvider).value?.themeName;
    return LanguageScope(
      builder: (_) => MaterialApp(
        title: 'Spendle',
        debugShowCheckedModeBanner: false,
        theme: SpendleColors.byId(themeId).toThemeData(),
        locale: _currentLocale,
        supportedLocales: _locales,
        localizationsDelegates: _delegates,
        navigatorKey: updateNavigatorKey,
        // A faixa da atualização fica por cima de todas as telas.
        builder: (context, child) => SheetHost(
          child: Stack(
            children: [
              // "Sem internet" fica numa faixa no topo, empurrando a tela.
              OfflineStrip(child: child!),
              const Material(
                type: MaterialType.transparency,
                child: UpdateBanner(),
              ),
              // Compras das notificações para marcar (só no Android).
              const Material(
                type: MaterialType.transparency,
                child: NotificationPurchasesWatcher(),
              ),
              // Fatura do banco mandada pelo "Compartilhar" (só no Android).
              const SharedBillWatcher(),
            ],
          ),
        ),
        home: const HomeShell(),
      ),
    );
  }
}

/// MaterialApp mínimo para telas fora da sessão (login, erros de config).
class BareApp extends StatelessWidget {
  const BareApp({super.key, required this.home});

  final Widget home;

  @override
  Widget build(BuildContext context) => LanguageScope(
    builder: (_) => MaterialApp(
      title: 'Spendle',
      debugShowCheckedModeBanner: false,
      theme: SpendleColors.all.first.toThemeData(),
      locale: _currentLocale,
      supportedLocales: _locales,
      localizationsDelegates: _delegates,
      builder: (context, child) => SheetHost(child: child!),
      home: home,
    ),
  );
}

/// Redesenha o app inteiro quando o idioma ou a moeda mudam.
///
/// Os textos passam por `tr()` e os valores por `formatCents()` no momento
/// de desenhar, então basta pedir que cada parte se redesenhe; o estado das
/// telas (mês aberto, listas, rolagem) continua o mesmo.
class LanguageScope extends StatefulWidget {
  const LanguageScope({super.key, required this.builder});

  final WidgetBuilder builder;

  @override
  State<LanguageScope> createState() => _LanguageScopeState();
}

class _LanguageScopeState extends State<LanguageScope> {
  @override
  void initState() {
    super.initState();
    I18n.instance.addListener(_changed);
  }

  @override
  void dispose() {
    I18n.instance.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    void rebuildAll(Element element) {
      element.markNeedsBuild();
      element.visitChildren(rebuildAll);
    }

    (context as Element).visitChildren(rebuildAll);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) => widget.builder(context);
}
