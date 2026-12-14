import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/providers.dart';
import '../../ui/widgets/common.dart';
import '../expenses/expenses_section.dart';
import '../one_off/one_off_section.dart';
import '../settings/settings_page.dart';
import '../shopping/shopping_page.dart';
import '../vouchers/vouchers_page.dart';

/// Estrutura principal: barra inferior no celular, barra lateral em telas
/// largas (desktop / web).
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  static const _destinations = [
    (icon: Icons.receipt_long_outlined, label: 'Mês'),
    (icon: Icons.card_giftcard_outlined, label: 'Vales'),
    (icon: Icons.shopping_basket_outlined, label: 'Compras'),
    (icon: Icons.settings_outlined, label: 'Ajustes'),
  ];

  static const _pages = <Widget>[
    MonthPage(),
    VouchersPage(),
    ShoppingPage(),
    SettingsPage(),
  ];

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 840;
    final body = Column(
      children: [
        if (_index != 3) const SafeArea(bottom: false, child: MonthNavigator()),
        Expanded(child: _pages[_index]),
      ],
    );

    if (wide) {
      return Scaffold(
        body: Row(
          children: [
            NavigationRail(
              selectedIndex: _index,
              onDestinationSelected: (i) => setState(() => _index = i),
              labelType: NavigationRailLabelType.all,
              destinations: [
                for (final d in _destinations)
                  NavigationRailDestination(icon: Icon(d.icon), label: Text(d.label)),
              ],
            ),
            const VerticalDivider(width: 1),
            Expanded(child: body),
          ],
        ),
      );
    }

    return Scaffold(
      body: body,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: [
          for (final d in _destinations) NavigationDestination(icon: Icon(d.icon), label: d.label),
        ],
      ),
    );
  }
}

/// Visão do mês: despesas mensais e gastos avulsos. Em telas largas ficam
/// lado a lado.
class MonthPage extends ConsumerWidget {
  const MonthPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summary = ref.watch(monthSummaryProvider);
    return AsyncBody(
      value: summary,
      builder: (s) => LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth >= 900) {
            return SingleChildScrollView(
              padding: const EdgeInsets.all(8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: ExpensesSection(summary: s)),
                  Expanded(child: OneOffSection(summary: s)),
                ],
              ),
            );
          }
          return ListView(
            padding: const EdgeInsets.all(8),
            children: [
              ExpensesSection(summary: s),
              OneOffSection(summary: s),
            ],
          );
        },
      ),
    );
  }
}
