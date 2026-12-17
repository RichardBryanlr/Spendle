import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/i18n.dart';
import '../../core/money.dart';
import '../../data/models/models.dart';
import '../../state/providers.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/secondary_screen.dart';
import '../../ui/widgets/spendle_widgets.dart';
import 'notification_purchases.dart';
import 'purchase_parser.dart';

/// Compras achadas nas notificações.
///
/// Em cima, as que ainda não entraram no Spendle. Cada uma tem seus próprios
/// botões: "À vista" e "Parcelado" já põem a compra no Spendle (parcelado
/// pergunta em quantas vezes), e a lixeira descarta, com "Desfazer". Não há
/// seleção nem botão geral: um toque decide uma compra.
///
/// Embaixo, as que já entraram (ficam 30 dias aqui). A lixeira delas tira a
/// compra do Spendle também, por isso pede confirmação.
class DetectedPurchasesScreen extends ConsumerStatefulWidget {
  const DetectedPurchasesScreen({super.key});

  @override
  ConsumerState<DetectedPurchasesScreen> createState() =>
      _DetectedPurchasesScreenState();
}

class _DetectedPurchasesScreenState
    extends ConsumerState<DetectedPurchasesScreen> {
  NotificationPurchases get _store =>
      ref.read(notificationPurchasesProvider.notifier);

  @override
  void initState() {
    super.initState();
    // Busca as notificações novas ao abrir (e de novo quando os dados do
    // Spendle terminarem de carregar, se ainda não tinham carregado).
    _store.sync();
    ref.listenManual(spendleDataProvider, (prev, next) {
      if (prev?.value == null && next.value != null) _store.sync();
    });
  }

  void _toast(String text, {SnackBarAction? action}) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(SnackBar(content: Text(text), action: action));
  }

  Future<void> _add(DetectedPurchase p) async {
    var count = 0;
    await runGuarded(context, () async {
      count = await _store.addToSpendle({p.id});
    });
    if (!mounted || count == 0) return;
    _toast(tr('"{0}" entrou no Spendle.', [p.name]));
  }

  /// "À vista": marca e já adiciona.
  Future<void> _addOneOff(DetectedPurchase p) async {
    if (p.kind != PurchaseKind.oneOff) {
      await runGuarded(context, () => _store.markOneOff({p.id}));
    }
    if (mounted) await _add(p);
  }

  /// "Parcelado": se o banco já disse em quantas vezes, adiciona direto;
  /// senão pergunta antes.
  Future<void> _addInstallments(DetectedPurchase p) async {
    if (p.kind != PurchaseKind.installments) {
      final n = await _askInstallments(context);
      if (n == null || !mounted) return;
      await runGuarded(context, () => _store.markInstallments({p.id}, n));
    }
    if (mounted) await _add(p);
  }

  Future<void> _changeInstallments(DetectedPurchase p) async {
    final n = await _askInstallments(context, initial: p.installments ?? 2);
    if (n == null || !mounted) return;
    await runGuarded(context, () => _store.markInstallments({p.id}, n));
  }

  /// Descarta uma compra que não entrou: sai na hora, com "Desfazer".
  Future<void> _discard(DetectedPurchase p) async {
    await runGuarded(context, () => _store.remove({p.id}));
    if (!mounted) return;
    _toast(
      tr('"{0}" descartada.', [p.name]),
      action: SnackBarAction(
        label: tr('Desfazer'),
        onPressed: () => _store.restore(p),
      ),
    );
  }

  /// Tira do Spendle uma compra que já tinha entrado. Pede confirmação,
  /// porque apaga o gasto de lá também.
  Future<void> _removeAdded(DetectedPurchase p) async {
    final ok = await showSpendleDialog<bool>(
      context,
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DialogLabel(tr('Tirar "{0}" do Spendle?', [p.name])),
          if (p.voucherId != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                tr(
                  'O que passou do vale volta a aparecer para todos da casa, até alguém dizer quem pagou.',
                ),
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: SpendleColors.of(ctx).muted,
                  fontSize: 12,
                ),
              ),
            ),
          DialogActions(
            okLabel: tr('Tirar'),
            danger: true,
            onOk: () => Navigator.of(ctx).pop(true),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await runGuarded(context, () => _store.remove({p.id}));
  }

  Future<void> _edit(DetectedPurchase p) async {
    final cards = ref.read(spendleDataProvider).value?.cards ?? const [];
    await showPillMenu(
      context,
      items: [
        (tr('Renomear'), SpendleIcons.pencil, () => _rename(p)),
        if (cards.isNotEmpty)
          (tr('Trocar cartão'), SpendleIcons.card, () => _pickCard(p, cards)),
        if (p.kind == PurchaseKind.installments)
          (
            tr('Mudar parcelas'),
            SpendleIcons.card,
            () => _changeInstallments(p),
          ),
      ],
    );
  }

  Future<void> _pickCard(DetectedPurchase p, List<SpendleCard> cards) async {
    await showPillMenu(
      context,
      items: [
        (
          tr('Sem cartão'),
          null,
          () => runGuarded(context, () => _store.setCard({p.id}, null)),
        ),
        for (final card in cards)
          (
            card.name,
            SpendleIcons.card,
            () => runGuarded(context, () => _store.setCard({p.id}, card)),
          ),
      ],
    );
  }

  Future<void> _rename(DetectedPurchase p) async {
    final name = await showTextDialog(
      context,
      title: tr('Nome da compra:'),
      initial: p.name,
    );
    if (name == null || name.isEmpty || !mounted) return;
    await runGuarded(context, () => _store.rename(p.id, name));
  }

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final s = ref.watch(notificationPurchasesProvider);
    final data = ref.watch(spendleDataProvider).value;
    final cards = {
      for (final card in data?.cards ?? <SpendleCard>[]) card.id: card,
    };
    // Compra que pagou o que passou de um vale da casa: diz qual.
    String? voucherNote(DetectedPurchase p) {
      if (p.voucherId == null) return null;
      final name =
          data?.vouchers.where((v) => v.id == p.voucherId).firstOrNull?.name ??
          tr('vale');
      return tr('Pagou o que passou do {0} (vale da casa)', [name]);
    }

    final pending = s.pending..sort((a, b) => b.date.compareTo(a.date));
    final added = s.added..sort((a, b) => b.date.compareTo(a.date));

    Widget header(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(6, 6, 6, 8),
      child: Text(
        t,
        style: TextStyle(
          color: c.text,
          fontWeight: FontWeight.w700,
          fontSize: 13,
        ),
      ),
    );

    final empty = pending.isEmpty && added.isEmpty;
    return SecondaryScreen(
      title: tr('Compras das notificações'),
      center: const SizedBox.shrink(),
      body: empty
          ? EmptyState(
              art: SpendleArt.receipt,
              title: tr('Nenhuma compra achada ainda'),
              hint: tr(
                'Quando um banco avisar uma compra aprovada, ela aparece aqui.',
              ),
            )
          : ListView(
              padding: const EdgeInsets.only(bottom: 12),
              children: [
                if (pending.isNotEmpty) ...[
                  header(tr('Para adicionar ({0})', [pending.length])),
                  for (final p in pending)
                    _PendingCard(
                      key: ValueKey(p.id),
                      purchase: p,
                      card: cards[p.cardId],
                      onOneOff: () => _addOneOff(p),
                      onInstallments: () => _addInstallments(p),
                      onDiscard: () => _discard(p),
                      onEdit: () => _edit(p),
                    ),
                ],
                if (added.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  header(tr('Já no Spendle (últimos 30 dias)')),
                  for (final p in added)
                    _AddedRow(
                      key: ValueKey(p.id),
                      purchase: p,
                      card: cards[p.cardId],
                      note: voucherNote(p),
                      onRemove: () => _removeAdded(p),
                    ),
                ],
              ],
            ),
    );
  }
}

/// Pergunta em quantas vezes a compra foi parcelada.
Future<int?> _askInstallments(BuildContext context, {int initial = 2}) =>
    showSpendleDialog<int>(
      context,
      builder: (_) => _InstallmentsDialog(initial: initial),
    );

/// Pergunta o número de parcelas. O campo é dono do próprio controller, para
/// ele só ser descartado quando o diálogo some de vez (depois da animação).
class _InstallmentsDialog extends StatefulWidget {
  const _InstallmentsDialog({required this.initial});

  final int initial;

  @override
  State<_InstallmentsDialog> createState() => _InstallmentsDialogState();
}

class _InstallmentsDialogState extends State<_InstallmentsDialog> {
  late final _controller = TextEditingController(text: '${widget.initial}');

  int? get _value {
    final n = int.tryParse(_controller.text.trim());
    return n != null && n >= 2 && n <= 420 ? n : null;
  }

  void _submit() {
    final n = _value;
    if (n != null) Navigator.of(context).pop(n);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      DialogLabel(tr('Em quantas parcelas?')),
      PillTextField(
        controller: _controller,
        autofocus: true,
        error: _value == null,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        onChanged: (_) => setState(() {}),
        onSubmitted: (_) => _submit(),
      ),
      const SizedBox(height: 8),
      Text(
        tr('O valor da notificação é dividido pelas parcelas.'),
        textAlign: TextAlign.center,
        style: TextStyle(color: SpendleColors.of(context).muted, fontSize: 12),
      ),
      DialogActions(okEnabled: _value != null, onOk: _submit),
    ],
  );
}

/// Linha de baixo: data e onde foi (cartão, débito ou sem cartão).
String _whereLine(DetectedPurchase p, SpendleCard? card) {
  final date = DateFormat.MMMd(currentIntlLocale).format(p.date);
  final where = p.debit
      ? tr('{0} · débito', [p.bank])
      : card?.name ??
            (p.cardEnding == null
                ? tr('{0} · sem cartão', [p.bank])
                : tr('{0} final {1} · sem cartão', [p.bank, p.cardEnding]));
  return '$date · $where';
}

/// Valor, com "3x de R$ 15,30" quando parcelada.
String _valueLine(DetectedPurchase p) {
  final n = p.installments;
  if (p.kind != PurchaseKind.installments || n == null) {
    return formatCents(p.totalCents);
  }
  return tr('{0} · {1}x de {2}', [
    formatCents(p.totalCents),
    n,
    formatCents((p.totalCents / n).round()),
  ]);
}

class _PurchaseInfo extends StatelessWidget {
  const _PurchaseInfo({required this.purchase, required this.card, this.note});

  final DetectedPurchase purchase;
  final SpendleCard? card;

  /// Linha a mais embaixo (ex.: a compra pagou o excedente de um vale).
  final String? note;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final p = purchase;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          p.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: c.text,
            fontWeight: FontWeight.w700,
            fontSize: 14,
          ),
        ),
        const SizedBox(height: 2),
        Text(_valueLine(p), style: TextStyle(color: c.text, fontSize: 13)),
        Text(
          _whereLine(p, card),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: c.text.withValues(alpha: 0.7), fontSize: 12),
        ),
        if (note != null)
          Text(
            note!,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: c.text,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
      ],
    );
  }
}

/// Compra que ainda não entrou: dados em cima (o lápis edita nome, cartão e
/// parcelas) e, embaixo, os botões que decidem: À vista, Parcelado e a
/// lixeira para descartar. Se o banco já disse o tipo, o botão dele vem
/// destacado (e "Em 3x" no lugar de "Parcelado").
class _PendingCard extends StatelessWidget {
  const _PendingCard({
    super.key,
    required this.purchase,
    required this.card,
    required this.onOneOff,
    required this.onInstallments,
    required this.onDiscard,
    required this.onEdit,
  });

  final DetectedPurchase purchase;
  final SpendleCard? card;
  final VoidCallback onOneOff;
  final VoidCallback onInstallments;
  final VoidCallback onDiscard;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final p = purchase;
    final installments = p.kind == PurchaseKind.installments;
    return RowCard(
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(0, 10, 8, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: _PurchaseInfo(purchase: p, card: card),
                      ),
                    ),
                    GhostIconButton(
                      icon: SpendleIcons.pencil,
                      tooltip: tr('Editar'),
                      onPressed: onEdit,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: PillButton(
                        label: tr('À vista'),
                        icon: SpendleIcons.plus,
                        primary: p.kind == PurchaseKind.oneOff,
                        bold: true,
                        onPressed: onOneOff,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: PillButton(
                        label: installments
                            ? tr('Em {0}x', [p.installments])
                            : tr('Parcelado'),
                        icon: SpendleIcons.plus,
                        primary: installments,
                        bold: true,
                        onPressed: onInstallments,
                      ),
                    ),
                    const SizedBox(width: 4),
                    GhostIconButton(
                      icon: SpendleIcons.trash,
                      tooltip: tr('Descartar'),
                      color: SpendleColors.danger,
                      onPressed: onDiscard,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Compra que já entrou: mais apagada, com a lixeira para tirar do Spendle.
class _AddedRow extends StatelessWidget {
  const _AddedRow({
    super.key,
    required this.purchase,
    required this.card,
    required this.onRemove,
    this.note,
  });

  final DetectedPurchase purchase;
  final SpendleCard? card;
  final VoidCallback onRemove;
  final String? note;

  @override
  Widget build(BuildContext context) => RowCard(
    dimmed: true,
    children: [
      Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: _PurchaseInfo(purchase: purchase, card: card, note: note),
        ),
      ),
      const SizedBox(width: 8),
      GhostIconButton(
        icon: SpendleIcons.trash,
        tooltip: tr('Tirar do Spendle'),
        onPressed: onRemove,
      ),
    ],
  );
}
