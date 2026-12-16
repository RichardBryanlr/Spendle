import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/glass.dart';
import '../../ui/widgets/spendle_widgets.dart';
import '../plan/plan_screen.dart';
import '../settings/settings_screen.dart';
import '../shopping/shopping_list_screen.dart';
import '../vouchers/voucher_expenses_screen.dart';
import '../tutorial/tab_intro.dart';
import 'desktop_shell.dart';
import 'main_screen.dart';
import '../../core/i18n.dart';

/// Aba aberta na barra de baixo do celular.
class HomeTab extends Notifier<int> {
  @override
  int build() => 0;

  void select(int index) => state = index;
}

final homeTabProvider = NotifierProvider<HomeTab, int>(HomeTab.new);

/// Começo do app. No celular: as telas principais em abas, com uma barra
/// fixa embaixo (Início, Compras, Vales, Planejar, Ajustes). No computador com a
/// janela larga (maximizada): menu lateral ([DesktopShell]). Na janela
/// estreita do computador e no tablet: a janela de sempre, com os botões
/// redondos no topo.
class HomeShell extends ConsumerWidget {
  const HomeShell({super.key});

  static const tabs = [
    (SpendleIcons.house, 'Início'),
    (SpendleIcons.shopcart, 'Compras'),
    (SpendleIcons.card, 'Vales'),
    (SpendleIcons.wishList, 'Planejar'),
    (SpendleIcons.gear, 'Ajustes'),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!isMobileApp(context)) {
      // Computador com a janela larga: menu lateral; estreita: a janela de
      // sempre.
      return useDesktopShell(context)
          ? const DesktopShell()
          : const MainScreen();
    }
    final index = ref.watch(homeTabProvider);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    return PopScope(
      // Voltar numa aba que não é o Início leva ao Início antes de sair.
      canPop: index == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) ref.read(homeTabProvider.notifier).select(0);
      },
      // Fora de um Scaffold não há Material: sem ele os textos da barra
      // ficariam sem a fonte do tema (e sublinhados).
      child: Material(
        type: MaterialType.transparency,
        child: Stack(
          fit: StackFit.expand,
          children: [
            const AmbientBackground(),
            Column(
              children: [
                Expanded(
                  // A barra já cuida da borda de baixo da tela (gestos do
                  // sistema); as telas não precisam deixar esse espaço.
                  child: MediaQuery.removePadding(
                    context: context,
                    removeBottom: !keyboard,
                    child: FadeIndexedStack(
                      index: index,
                      children: const [
                        MainScreen(),
                        ShoppingListScreen(),
                        VoucherExpensesScreen(),
                        PlanScreen(),
                        SettingsScreen(),
                      ],
                    ),
                  ),
                ),
                // Com o teclado aberto a barra some, para sobrar espaço.
                if (!keyboard)
                  SpendleNavBar(
                    index: index,
                    onChanged: (i) {
                      if (i != index) HapticFeedback.selectionClick();
                      ref.read(homeTabProvider.notifier).select(i);
                      // Primeira vez na aba: a apresentação dela.
                      final intro = TabIntro.forTab(tabs[i].$2);
                      if (intro != null) showTabIntroIfNeeded(context, intro);
                    },
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Barra de navegação de baixo, no vidro e nas cores do tema.
class SpendleNavBar extends StatelessWidget {
  const SpendleNavBar({
    super.key,
    required this.index,
    required this.onChanged,
  });

  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final dark = c.brightness == Brightness.dark;
    return Glass(
      radius: 0,
      blur: 0,
      border: false,
      opacity: dark ? 0.78 : 0.7,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
          child: Row(
            children: [
              for (final (i, (icon, label)) in HomeShell.tabs.indexed)
                Expanded(
                  child: _NavItem(
                    icon: icon,
                    label: label,
                    selected: i == index,
                    onTap: () => onChanged(i),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final SpendleIcons icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          height: 56,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOut,
                width: selected ? 56 : 40,
                height: 30,
                decoration: BoxDecoration(
                  color: selected ? c.mainButtons : Colors.transparent,
                  borderRadius: BorderRadius.circular(15),
                  border: selected ? c.edgeBorder(c.mainButtons) : null,
                ),
                alignment: Alignment.center,
                child: SpendleIcon(
                  icon,
                  color: selected ? c.icons1 : c.text.withValues(alpha: 0.75),
                  size: 18,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                tr(label),
                maxLines: 1,
                style: TextStyle(
                  color: selected ? c.text : c.text.withValues(alpha: 0.7),
                  fontSize: 11,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
