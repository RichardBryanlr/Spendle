import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/i18n.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/glass.dart';
import '../../ui/widgets/secondary_screen.dart';
import '../../ui/widgets/spendle_widgets.dart';
import 'detected_purchases_screen.dart';
import 'notification_bridge.dart';
import 'notification_purchases.dart';
import 'purchase_parser.dart';

/// Ajustes > Compras pelas notificações: explica o que o Spendle lê, liga e
/// desliga a leitura e leva à tela do Android que dá o acesso.
///
/// A leitura começa desligada. Ligar pede uma confirmação com o resumo do
/// que é lido e depois abre a tela "Acesso a notificações" do Android.
class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});

  @override
  ConsumerState<NotificationsScreen> createState() =>
      _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen>
    with WidgetsBindingObserver {
  bool? _access;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ref.read(notificationPurchasesProvider.notifier).load();
    _checkAccess();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Ao voltar da tela do Android, confere de novo se o acesso foi dado.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkAccess();
  }

  Future<void> _checkAccess() async {
    final bridge = ref.read(notificationBridgeProvider);
    if (!bridge.supported) return;
    final ok = await bridge.hasAccess();
    if (mounted) setState(() => _access = ok);
  }

  Future<void> _toggle(bool on) async {
    final store = ref.read(notificationPurchasesProvider.notifier);
    final bridge = ref.read(notificationBridgeProvider);
    if (!on) {
      await store.setEnabled(false);
      return;
    }
    final agreed = await showSpendleDialog<bool>(
      context,
      width: 440,
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DialogLabel(tr('Ler as notificações de compra?')),
          Text(
            tr(
              'O Android vai pedir para você dar ao Spendle o acesso às notificações. Com ele, o Spendle lê só as notificações de compra dos apps de banco da lista, guarda a loja, o valor, a data e o final do cartão, e apaga o texto da notificação. Nada sai deste celular até você adicionar a compra.',
            ),
            style: TextStyle(
              color: SpendleColors.of(ctx).text,
              fontSize: 13,
              height: 1.45,
            ),
          ),
          DialogActions(
            okLabel: tr('Ligar'),
            onOk: () => Navigator.of(ctx).pop(true),
          ),
        ],
      ),
    );
    if (agreed != true) return;
    await store.setEnabled(true);
    if (_access != true) await bridge.openAccessSettings();
  }

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final s = ref.watch(notificationPurchasesProvider);
    final bridge = ref.watch(notificationBridgeProvider);
    final supported = bridge.supported;
    final text = TextStyle(color: c.text, fontSize: 13, height: 1.45);
    final banks = bankApps.map((b) => b.bank).join(', ');

    Widget bullet(String t) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 6, right: 8),
            child: CircleAvatar(radius: 3, backgroundColor: c.strong),
          ),
          Expanded(child: Text(t, style: text)),
        ],
      ),
    );

    return SecondaryScreen(
      title: tr('Compras pelas notificações'),
      center: const SizedBox.shrink(),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          Glass(
            radius: 22,
            color: c.area,
            opacity: 0.55,
            blur: 14,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    tr(
                      'Quando um banco avisa "compra aprovada", o Spendle pode montar a despesa sozinho. Se a notificação não disser se foi à vista ou parcelado, a compra espera você marcar.',
                    ),
                    style: text.copyWith(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 12),
                  bullet(
                    tr('Lê só as notificações destes apps: {0}.', [banks]),
                  ),
                  bullet(
                    tr(
                      'Guarda só a loja, o valor, a data, o banco e o final do cartão. O texto da notificação é apagado assim que é lido.',
                    ),
                  ),
                  bullet(
                    tr(
                      'As compras ficam só neste celular até entrarem no Spendle. Nada é mandado para outro lugar.',
                    ),
                  ),
                  bullet(
                    tr(
                      'Dá para desligar quando quiser, aqui ou nas configurações do Android.',
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          if (!supported)
            Text(
              tr(
                'Só funciona no app de Android. O iPhone, o Windows e o navegador não deixam um app ler as notificações de outros.',
              ),
              textAlign: TextAlign.center,
              style: text.copyWith(color: c.muted),
            )
          else ...[
            SettingsSwitchRow(
              label: tr('Ler notificações de compra'),
              hint: s.enabled ? null : tr('Começa desligado'),
              value: s.enabled,
              onChanged: s.loaded ? _toggle : null,
            ),
            if (s.enabled && _access == false) ...[
              const SizedBox(height: 10),
              _AccessWarning(onOpen: bridge.openAccessSettings),
            ],
            const SizedBox(height: 10),
            SettingsSwitchRow(
              label: tr('Adicionar sozinho quando souber o tipo'),
              hint: tr(
                'Débito, à vista ou "em 3x" entram direto. As outras esperam você marcar.',
              ),
              value: s.autoAdd,
              onChanged: s.loaded && s.enabled
                  ? (v) => ref
                        .read(notificationPurchasesProvider.notifier)
                        .setAutoAdd(v)
                  : null,
            ),
            const SizedBox(height: 14),
            PillButton(
              label: s.items.isEmpty
                  ? tr('Ver compras achadas')
                  : tr('Ver compras achadas ({0})', [s.items.length]),
              icon: SpendleIcons.receipt,
              onPressed: () =>
                  pushScreen(context, const DetectedPurchasesScreen()),
            ),
          ],
        ],
      ),
    );
  }
}

class SettingsSwitchRow extends StatelessWidget {
  const SettingsSwitchRow({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.hint,
  });

  final String label;
  final String? hint;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final row = Material(
      color: c.fieldFill,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: c.fieldBorder, width: 1.2),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onChanged == null ? null : () => onChanged!(!value),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: TextStyle(
                        color: c.onField,
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                    if (hint != null)
                      Text(
                        hint!,
                        style: TextStyle(
                          color: c.onField.withValues(alpha: 0.85),
                          fontSize: 12,
                        ),
                      ),
                  ],
                ),
              ),
              Switch(
                value: value,
                onChanged: onChanged,
                activeThumbColor: c.icons1,
                activeTrackColor: c.mainButtons,
              ),
            ],
          ),
        ),
      ),
    );
    // Desligada (enquanto a leitura está desligada): fica apagada.
    return onChanged == null ? Opacity(opacity: 0.5, child: row) : row;
  }
}

class _AccessWarning extends StatelessWidget {
  const _AccessWarning({required this.onOpen});

  final Future<void> Function() onOpen;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      decoration: BoxDecoration(
        color: SpendleColors.warning.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: SpendleColors.warning, width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            tr('Falta liberar o acesso no Android'),
            style: TextStyle(
              color: c.text,
              fontWeight: FontWeight.w700,
              fontSize: 14,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            tr(
              'Na tela do Android, ligue o Spendle em "Acesso a notificações". Se a chave estiver bloqueada, abra Configurações > Apps > Spendle, toque nos três pontos e em "Permitir configurações restritas", e tente de novo.',
            ),
            style: TextStyle(color: c.text, fontSize: 12.5, height: 1.4),
          ),
          const SizedBox(height: 10),
          PillButton(label: tr('Abrir o Android'), onPressed: onOpen),
        ],
      ),
    );
  }
}
