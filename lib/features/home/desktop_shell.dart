import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/i18n.dart';
import '../../state/providers.dart';
import '../../ui/platform/desktop_window.dart';
import '../../ui/platform/device_kind.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/desktop_scope.dart';
import '../../ui/widgets/desktop_title_bar.dart';
import '../../ui/widgets/glass.dart';
import '../../ui/widgets/spendle_widgets.dart';
import '../benefits/benefits_screen.dart';
import '../companies/companies_screen.dart';
import '../emergency/emergency_screen.dart';
import '../financing/financing_screen.dart';
import '../goals/goals_screen.dart';
import '../households/households_screen.dart';
import '../insights/insights_screen.dart';
import '../settings/settings_screen.dart';
import '../shopping/shopping_list_screen.dart';
import '../support/support.dart';
import '../vouchers/voucher_expenses_screen.dart';
import '../tutorial/tab_intro.dart';
import 'main_screen.dart';
import 'profile_button.dart';

/// Largura mínima da janela para o menu lateral (a janela maximizada num
/// monitor comum, ou o navegador largo).
const desktopShellMinWidth = 960.0;
const desktopShellMinHeight = 560.0;

/// Computador com a janela larga: menu lateral à esquerda e as telas à
/// direita. O celular, o tablet e a janela estreita do computador continuam
/// como antes.
bool useDesktopShell(BuildContext context) {
  if (isMobileDevice) return false;
  final size = MediaQuery.sizeOf(context);
  return size.width >= desktopShellMinWidth &&
      size.height >= desktopShellMinHeight;
}

/// Um lugar do menu lateral.
class DesktopPage {
  const DesktopPage(this.id, this.label, this.icon, this.builder);

  final String id;
  final String label;
  final SpendleIcons icon;
  final WidgetBuilder builder;
}

/// Lugares do menu lateral, em grupos. Os itens de Ajustes que já estão
/// aqui não se repetem na tela Ajustes da versão larga.
final desktopSections = <(String?, List<DesktopPage>)>[
  (
    null,
    [
      DesktopPage('inicio', 'Início', SpendleIcons.house, (_) {
        return const MainScreen();
      }),
      DesktopPage('compras', 'Compras', SpendleIcons.shopcart, (_) {
        return const ShoppingListScreen();
      }),
      DesktopPage('vales', 'Vales', SpendleIcons.card, (_) {
        return const VoucherExpensesScreen();
      }),
    ],
  ),
  (
    'Planejar',
    [
      DesktopPage('metas', 'Metas', SpendleIcons.wishList, (_) {
        return const GoalsScreen();
      }),
      DesktopPage(
        'emergencia',
        'Reserva de emergência',
        SpendleIcons.shield,
        (_) => const EmergencyFundScreen(),
      ),
      DesktopPage('financiamentos', 'Financiamentos', SpendleIcons.key, (_) {
        return const FinancingScreen();
      }),
      DesktopPage('beneficios', 'Férias e 13º', SpendleIcons.addMoney, (_) {
        return const BenefitsScreen();
      }),
      DesktopPage('resumo', 'Resumo do mês', SpendleIcons.sparkle, (_) {
        return const InsightsScreen();
      }),
    ],
  ),
  (
    'Dividir',
    [
      DesktopPage('casas', 'Casas compartilhadas', SpendleIcons.people, (_) {
        return const HouseholdsScreen();
      }),
      DesktopPage('empresas', 'Empresas', SpendleIcons.briefcase, (_) {
        return const CompaniesScreen();
      }),
    ],
  ),
];

final _ajustes = DesktopPage('ajustes', 'Ajustes', SpendleIcons.gear, (_) {
  return const SettingsScreen();
});

/// Rótulos de Ajustes que, na versão larga, já estão no menu lateral.
final desktopSidebarLabels = {
  for (final (_, pages) in desktopSections)
    for (final p in pages) p.label,
};

/// Versão larga do computador: barra da janela em cima (no Windows), menu
/// lateral à esquerda e a tela escolhida à direita, num vidro só.
class DesktopShell extends ConsumerStatefulWidget {
  const DesktopShell({super.key});

  @override
  ConsumerState<DesktopShell> createState() => _DesktopShellState();
}

class _DesktopShellState extends ConsumerState<DesktopShell> {
  DesktopPage _page = desktopSections.first.$2.first;
  GlobalKey<NavigatorState> _navigator = GlobalKey();

  void _open(DesktopPage page) {
    if (page.id == _page.id) {
      // De novo no lugar aberto: volta para o começo dele.
      _navigator.currentState?.popUntil((r) => r.isFirst);
      return;
    }
    setState(() {
      _page = page;
      _navigator = GlobalKey();
    });
    // Primeira vez em Compras, Vales ou Ajustes: a apresentação deles.
    final intro = _intros[page.id];
    if (intro != null) showTabIntroIfNeeded(context, intro);
  }

  static const _intros = {
    'inicio': TabIntro.home,
    'compras': TabIntro.shopping,
    'vales': TabIntro.vouchers,
    'ajustes': TabIntro.settings,
  };

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final dark = c.brightness == Brightness.dark;
    final titleBar = desktopWindowIsFrameless;
    final page = _page;
    return Material(
      type: MaterialType.transparency,
      child: DesktopScope(
        navigator: _navigator,
        child: Stack(
          fit: StackFit.expand,
          children: [
            const AmbientBackground(),
            Column(
              children: [
                const DesktopTitleBar(),
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      DesktopSidebar(
                        selected: page.id,
                        onOpen: _open,
                        topPadding: titleBar ? 4 : 20,
                      ),
                      Expanded(
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(
                            0,
                            titleBar ? 0 : 14,
                            14,
                            14,
                          ),
                          child: Glass(
                            radius: 26,
                            opacity: dark ? 0.62 : 0.42,
                            blur: 0,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(26),
                              child: HeroControllerScope.none(
                                child: Navigator(
                                  key: _navigator,
                                  onGenerateRoute: (_) => PageRouteBuilder(
                                    pageBuilder: (context, _, _) =>
                                        page.builder(context),
                                    transitionDuration: const Duration(
                                      milliseconds: 160,
                                    ),
                                    transitionsBuilder: (_, anim, _, child) =>
                                        FadeTransition(
                                          opacity: anim,
                                          child: child,
                                        ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Menu lateral: o perfil aberto em cima, os lugares do app em grupos e,
/// embaixo, o apoio e os ajustes.
class DesktopSidebar extends ConsumerWidget {
  const DesktopSidebar({
    super.key,
    required this.selected,
    required this.onOpen,
    this.topPadding = 4,
  });

  final String selected;
  final ValueChanged<DesktopPage> onOpen;
  final double topPadding;

  static const width = 256.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // O apoio só aparece quando o dono do app preencheu os dados (ou para o
    // próprio dono), como na tela Ajustes.
    final admin = ref.watch(isAppAdminProvider).value ?? false;
    final support = ref.watch(supportInfoProvider).value;
    final showSupport = admin || (support != null && !support.isEmpty);
    return SizedBox(
      width: width,
      child: Padding(
        padding: EdgeInsets.fromLTRB(14, topPadding, 12, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _ProfileTile(),
            const SizedBox(height: 12),
            Expanded(
              child: ListView(
                padding: EdgeInsets.zero,
                children: [
                  for (final (i, (title, pages))
                      in desktopSections.indexed) ...[
                    if (i > 0) const SizedBox(height: 10),
                    if (title != null) _SidebarSection(title),
                    for (final p in pages)
                      _SidebarItem(
                        icon: p.icon,
                        label: p.label,
                        selected: p.id == selected,
                        onTap: () => onOpen(p),
                      ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 8),
            if (showSupport)
              _SidebarItem(
                icon: SpendleIcons.heart,
                label: 'Apoiar o Spendle',
                selected: false,
                onTap: () => showSupportSheet(context),
              ),
            _SidebarItem(
              icon: _ajustes.icon,
              label: _ajustes.label,
              selected: _ajustes.id == selected,
              onTap: () => onOpen(_ajustes),
            ),
          ],
        ),
      ),
    );
  }
}

/// Perfil aberto (Pessoal, uma empresa ou uma casa); tocar troca de perfil.
class _ProfileTile extends ConsumerWidget {
  const _ProfileTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = SpendleColors.of(context);
    final house = ref.watch(activeHouseholdProvider);
    final company = house == null ? ref.watch(activeCompanyProvider) : null;
    final name = house?.name ?? company?.name ?? tr('Pessoal');
    final kind = house != null
        ? tr('Casa')
        : company != null
        ? tr('Empresa')
        : tr('Perfil');
    return Material(
      color: c.fieldFill,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: c.fieldBorder, width: 1.2),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => showProfilePicker(context, ref),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 10, 8),
          child: Row(
            children: [
              const ProfileButton(),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      kind,
                      style: TextStyle(
                        color: c.onField.withValues(alpha: 0.75),
                        fontSize: 11,
                      ),
                    ),
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: c.onField,
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
              ),
              SpendleIcon(
                SpendleIcons.openDownArrow,
                color: c.onField.withValues(alpha: 0.6),
                size: 12,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Cor do texto do menu lateral, legível sobre o fundo do tema.
Color _sidebarInk(SpendleColors c) =>
    SpendleColors.readableOn(c.text, c.window);

class _SidebarSection extends StatelessWidget {
  const _SidebarSection(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 4, 8, 4),
    child: Text(
      tr(title),
      style: TextStyle(
        color: _sidebarInk(SpendleColors.of(context)).withValues(alpha: 0.75),
        fontWeight: FontWeight.w700,
        fontSize: 11.5,
      ),
    ),
  );
}

/// Uma linha do menu lateral: ícone e nome; a aberta fica na cor dos botões.
class _SidebarItem extends StatefulWidget {
  const _SidebarItem({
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
  State<_SidebarItem> createState() => _SidebarItemState();
}

class _SidebarItemState extends State<_SidebarItem> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final selected = widget.selected;
    // Fora do vidro, sobre o fundo do tema: o texto ganha contraste quando a
    // cor do tema é clara demais (no Sakura, por exemplo).
    final fg = selected ? c.icons1 : _sidebarInk(c);
    return Semantics(
      button: true,
      selected: selected,
      label: tr(widget.label),
      excludeSemantics: true,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            height: 40,
            margin: const EdgeInsets.symmetric(vertical: 1.5),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: selected
                  ? c.mainButtons
                  : _hover
                  ? fg.withValues(alpha: 0.08)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(14),
              border: selected ? c.edgeBorder(c.mainButtons) : null,
            ),
            child: Row(
              children: [
                SpendleIcon(
                  widget.icon,
                  color: selected ? fg : fg.withValues(alpha: 0.8),
                  size: 17,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    tr(widget.label),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: fg,
                      fontSize: 13.5,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
