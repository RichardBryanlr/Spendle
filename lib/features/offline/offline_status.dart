import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/i18n.dart';
import '../../data/friendly_error.dart';
import '../../data/offline/offline_sync.dart';
import '../../state/providers.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/spendle_widgets.dart';

/// Fila e cópia offline da conta aberta (null no modo demonstração).
final offlineSyncProvider = Provider<OfflineSync?>(
  (ref) => ref.watch(repositoryProvider).offline,
);

/// Faixa no topo do app: "sem internet, mostrando os dados salvos", quantas
/// alterações esperam a conexão e os avisos de conflito.
///
/// Empurra as telas para baixo em vez de ficar por cima do cabeçalho.
class OfflineStrip extends ConsumerWidget {
  const OfflineStrip({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sync = ref.watch(offlineSyncProvider);
    if (sync == null) return child;
    return ListenableBuilder(
      listenable: sync,
      builder: (context, _) {
        final status = _statusText(sync);
        final notices = sync.notices;
        final show = status != null || notices.isNotEmpty;
        return Column(
          children: [
            AnimatedSize(
              duration: const Duration(milliseconds: 220),
              alignment: Alignment.topCenter,
              child: show
                  ? _StripBody(sync: sync, status: status, notices: notices)
                  : const SizedBox(width: double.infinity),
            ),
            Expanded(
              child: show
                  ? MediaQuery.removePadding(
                      context: context,
                      removeTop: true,
                      child: child,
                    )
                  : child,
            ),
          ],
        );
      },
    );
  }
}

/// O que a faixa diz sobre a conexão (null = nada a dizer).
String? _statusText(OfflineSync sync) {
  final n = sync.pendingCount;
  final waiting = n == 0
      ? null
      : n == 1
      ? tr('1 alteração esperando a conexão')
      : tr('{0} alterações esperando a conexão', ['$n']);
  if (!sync.online) {
    return waiting == null
        ? tr('Sem internet. Mostrando os dados salvos.')
        : tr('Sem internet. {0}.', [waiting]);
  }
  if (n == 0) return null;
  return n == 1
      ? tr('Enviando 1 alteração…')
      : tr('Enviando {0} alterações…', ['$n']);
}

class _StripBody extends StatelessWidget {
  const _StripBody({
    required this.sync,
    required this.status,
    required this.notices,
  });

  final OfflineSync sync;
  final String? status;
  final List<SyncNotice> notices;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final style = TextStyle(
      color: c.icons1,
      fontSize: 13,
      fontWeight: FontWeight.w700,
    );
    return Material(
      key: const ValueKey('offline-strip'),
      color: c.mainButtons,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (status != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Icon(
                        sync.online
                            ? Icons.cloud_upload_outlined
                            : Icons.cloud_off_outlined,
                        color: c.icons1,
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Expanded(child: Text(status!, maxLines: 2, style: style)),
                    ],
                  ),
                ),
              for (final n in notices)
                Row(
                  children: [
                    Icon(Icons.info_outline, color: c.icons1, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        noticeText(n),
                        style: style.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                    TextButton(
                      onPressed: () => sync.dismissNotice(n),
                      style: TextButton.styleFrom(
                        foregroundColor: c.icons1,
                        minimumSize: const Size(0, 36),
                      ),
                      child: Text(
                        tr('OK'),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Frase de um aviso de sincronização.
String noticeText(SyncNotice n) {
  final what = n.label == null ? tr('um item') : '"${n.label}"';
  // No começo da frase, com letra maiúscula ("Um item foi...").
  final start = what[0].toUpperCase() + what.substring(1);
  return switch (n.kind) {
    SyncNoticeKind.keptTheirs => tr(
      '{0} foi alterado em outro aparelho enquanto você estava sem internet. Ficou a versão de lá.',
      [start],
    ),
    SyncNoticeKind.notDeleted => tr(
      'Você apagou {0} sem internet, mas ele foi alterado em outro aparelho depois. Ele continua na lista.',
      [what],
    ),
    SyncNoticeKind.deletedElsewhere => tr(
      '{0} foi apagado em outro aparelho enquanto você estava sem internet. Sua mudança nele não foi salva.',
      [start],
    ),
    SyncNoticeKind.rejected => tr('Sua mudança em {0} não foi salva: {1}', [
      what,
      friendlyError(n.error ?? ''),
    ]),
  };
}

/// Ícone pequeno numa linha que ainda não subiu para o servidor.
class PendingMark extends ConsumerWidget {
  const PendingMark({super.key, required this.table, required this.id});

  final String table;
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sync = ref.watch(offlineSyncProvider);
    if (sync == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: sync,
      builder: (context, _) {
        if (!sync.isPending(table, id)) return const SizedBox.shrink();
        final c = SpendleColors.of(context);
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Tooltip(
            message: tr('Pendente: sobe quando a internet voltar'),
            child: Icon(
              Icons.cloud_upload_outlined,
              key: ValueKey('pending-$id'),
              size: 16,
              color: c.text.withValues(alpha: 0.6),
            ),
          ),
        );
      },
    );
  }
}

/// Antes de sair da conta: avisa se há alterações que ainda não subiram e
/// apaga a cópia offline deste aparelho. false = a pessoa desistiu.
Future<bool> forgetOfflineDataBeforeSignOut(
  BuildContext context,
  OfflineSync? sync,
) async {
  if (sync == null) return true;
  final n = sync.pendingCount;
  if (n > 0) {
    final body = n == 1
        ? tr(
            '1 alteração feita sem internet ainda não chegou ao servidor. Se sair agora, ela se perde.',
          )
        : tr(
            '{0} alterações feitas sem internet ainda não chegaram ao servidor. Se sair agora, elas se perdem.',
            ['$n'],
          );
    final ok =
        await showSpendleDialog<bool>(
          context,
          builder: (ctx) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DialogLabel(tr('Sair com alterações não enviadas?')),
              Text(
                body,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: SpendleColors.of(ctx).muted,
                  fontSize: 12,
                ),
              ),
              DialogActions(
                okLabel: tr('Sair mesmo assim'),
                danger: true,
                onOk: () => Navigator.of(ctx).pop(true),
              ),
            ],
          ),
        ) ??
        false;
    if (!ok) return false;
  }
  try {
    await sync.clearDevice();
  } catch (e) {
    // A cópia é apagada de novo quando a sessão termina (main.dart).
    debugPrint('Spendle: não consegui apagar a cópia offline: $e');
  }
  return true;
}
