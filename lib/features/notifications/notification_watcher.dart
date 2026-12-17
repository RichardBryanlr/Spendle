import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/i18n.dart';
import '../../state/providers.dart';
import '../../ui/theme/spendle_theme.dart';
import '../update/update_checker.dart';
import 'detected_purchases_screen.dart';
import 'notification_bridge.dart';
import 'notification_purchases.dart';

/// Busca as compras das notificações quando o app abre e quando volta para a
/// frente, e mostra uma faixa embaixo quando há compras para marcar.
///
/// Fica parado (sem nada na tela) fora do Android ou com a leitura desligada.
class NotificationPurchasesWatcher extends ConsumerStatefulWidget {
  const NotificationPurchasesWatcher({super.key});

  /// Espera da segunda busca, logo depois de abrir o app.
  static const againAfter = Duration(seconds: 4);

  @override
  ConsumerState<NotificationPurchasesWatcher> createState() =>
      _NotificationPurchasesWatcherState();
}

class _NotificationPurchasesWatcherState
    extends ConsumerState<NotificationPurchasesWatcher>
    with WidgetsBindingObserver {
  bool _hidden = false;
  bool _synced = false;

  /// Segunda busca logo depois da primeira: se o Android tinha parado o
  /// serviço que lê as notificações, o app o religa na primeira busca e ele
  /// lê a barra em seguida.
  Timer? _again;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (ref.read(notificationBridgeProvider).supported) {
      ref.read(notificationPurchasesProvider.notifier).load();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _again?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _sync();
  }

  Future<void> _sync({bool again = true}) async {
    if (!ref.read(notificationBridgeProvider).supported) return;
    if (again) {
      _again?.cancel();
      _again = Timer(NotificationPurchasesWatcher.againAfter, () {
        if (mounted) _sync(again: false);
      });
    }
    final before = ref.read(notificationPurchasesProvider).toMark;
    final now = await ref.read(notificationPurchasesProvider.notifier).sync();
    // Compras novas para marcar trazem a faixa de volta.
    if (mounted && now > before) setState(() => _hidden = false);
  }

  void _open() {
    setState(() => _hidden = true);
    // A faixa fica fora das telas (acima do Navigator do app).
    updateNavigatorKey.currentState?.push(
      MaterialPageRoute(builder: (_) => const DetectedPurchasesScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!ref.watch(notificationBridgeProvider).supported) {
      return const SizedBox.shrink();
    }
    // Um gasto novo no vale da casa (lançado aqui ou por quem mora junto)
    // pode mostrar que uma compra no cartão já lida pagou o que passou dele.
    ref.listen(spendleDataProvider, (prev, next) {
      if (prev?.value != null && next.value != null) {
        ref.read(notificationPurchasesProvider.notifier).linkVoucherExcess();
      }
    });
    // Primeira busca assim que os dados (cartões) carregam.
    final hasData = ref.watch(spendleDataProvider).hasValue;
    if (hasData && !_synced) {
      _synced = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _sync());
    }
    final toMark = ref.watch(notificationPurchasesProvider).toMark;
    return NotificationPurchasesBanner(
      count: _hidden ? 0 : toMark,
      onOpen: _open,
      onHide: () => setState(() => _hidden = true),
    );
  }
}

/// Faixa "3 compras do celular para adicionar", acima da barra de baixo.
class NotificationPurchasesBanner extends StatelessWidget {
  const NotificationPurchasesBanner({
    super.key,
    required this.count,
    required this.onOpen,
    required this.onHide,
  });

  final int count;
  final VoidCallback onOpen;
  final VoidCallback onHide;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return Align(
      alignment: Alignment.bottomCenter,
      child: SafeArea(
        child: Padding(
          // Acima da barra de navegação do celular.
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 76),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 250),
            transitionBuilder: (child, anim) => SizeTransition(
              sizeFactor: anim,
              child: FadeTransition(opacity: anim, child: child),
            ),
            child: count == 0
                ? const SizedBox(width: double.infinity)
                : Material(
                    key: const ValueKey('banner'),
                    color: c.mainButtons,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(24),
                      side: c.edgeSide(c.mainButtons),
                    ),
                    elevation: 6,
                    shadowColor: c.mainButtons.withValues(alpha: 0.5),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 6, 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              count == 1
                                  ? tr('1 compra do celular para adicionar')
                                  : tr(
                                      '{0} compras do celular para adicionar',
                                      [count],
                                    ),
                              maxLines: 2,
                              style: TextStyle(
                                color: c.icons1,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: onOpen,
                            style: TextButton.styleFrom(
                              backgroundColor: c.icons1,
                              foregroundColor: c.mainButtons,
                              shape: const StadiumBorder(),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                              ),
                              minimumSize: const Size(0, 36),
                            ),
                            child: Text(
                              tr('Ver'),
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          // Sem tooltip: a faixa fica fora do Navigator, onde
                          // não há Overlay para mostrar a dica.
                          IconButton(
                            onPressed: onHide,
                            icon: Icon(
                              Icons.close,
                              color: c.icons1,
                              size: 18,
                              semanticLabel: tr('Esconder'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}
