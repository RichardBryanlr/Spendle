/// Tela da reserva de emergência. Antes ela ficava no topo de Metas, mas
/// não é uma meta como as outras: é dinheiro parado para imprevistos, que
/// sai do Saldo do mês. Por isso tem o seu lugar, ao lado de Metas no grupo
/// Planejar.
library;

import 'package:material_ui/material_ui.dart';

import '../../core/i18n.dart';
import '../../ui/widgets/secondary_screen.dart';
import '../tutorial/tutorial.dart';
import 'emergency_fund_card.dart';

class EmergencyFundScreen extends StatelessWidget {
  const EmergencyFundScreen({super.key});

  @override
  Widget build(BuildContext context) => SecondaryScreen(
    title: tr('Reserva de emergência'),
    center: const SizedBox.shrink(),
    body: WithTip(
      tip: SpendleTip.emergency,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [const EmergencyFundCard(), emergencyInfo()],
      ),
    ),
  );
}
