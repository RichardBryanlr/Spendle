import 'package:material_ui/material_ui.dart';

import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/secondary_screen.dart';
import '../../ui/widgets/spendle_widgets.dart';
import '../benefits/benefits_screen.dart';
import '../emergency/emergency_screen.dart';
import '../financing/financing_screen.dart';
import '../goals/goals_screen.dart';
import '../insights/insights_screen.dart';
import '../settings/settings_screen.dart';

/// Um lugar da aba Planejar: rótulo, explicação curta, ícone e a tela.
typedef PlanPlace = (String, String, SpendleIcons, Widget Function());

/// O que a aba Planejar abre. São os mesmos lugares do grupo "Planejar" do
/// menu lateral do computador, e por isso não se repetem na tela Ajustes.
final planPlaces = <PlanPlace>[
  (
    'Metas',
    'Guarde dinheiro para um objetivo',
    SpendleIcons.wishList,
    () => const GoalsScreen(),
  ),
  (
    'Reserva de emergência',
    'Dinheiro só para imprevistos',
    SpendleIcons.shield,
    () => const EmergencyFundScreen(),
  ),
  (
    'Financiamentos',
    'Casa, carro e parcelas que faltam',
    SpendleIcons.key,
    () => const FinancingScreen(),
  ),
  (
    'Férias e 13º',
    'Quanto cai nas férias e no 13º',
    SpendleIcons.addMoney,
    () => const BenefitsScreen(),
  ),
  (
    'Resumo do mês',
    'Para onde foi o dinheiro este mês',
    SpendleIcons.sparkle,
    () => const InsightsScreen(),
  ),
];

/// Rótulos que estão na aba Planejar.
final planLabels = {for (final p in planPlaces) p.$1};

/// Aba "Planejar" do celular: metas, reserva de emergência, financiamentos, férias e 13º e o resumo
/// do mês, que antes ficavam no meio dos Ajustes.
class PlanScreen extends StatelessWidget {
  const PlanScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return SecondaryScreen(
      title: 'Planejar',
      center: Text('Spendle', style: TextStyle(color: c.text, fontSize: 14)),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          SettingsGroup(
            children: [
              for (final (label, hint, icon, screen) in planPlaces)
                SettingsRow(
                  label: label,
                  hint: hint,
                  icon: icon,
                  onTap: () => pushScreen(context, screen()),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
