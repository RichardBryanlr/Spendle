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
/// Em cima, as que ainda não entraram no Spendle: as que o banco não disse
/// se foram à vista ou parceladas esperam o usuário marcar. Embaixo, as que
/// já entraram (ficam 30 dias aqui, para dar para tirar).
///
/// Segurar uma linha (ou o botão de marcar, no topo) entra no modo de
/// seleção: aí dá para marcar várias como avulso ou parceladas de uma vez,
/// ou excluir. Excluir uma compra que já entrou tira ela do Spendle também.
class DetectedPurchasesScreen extends ConsumerStatefulWidget {
  const DetectedPurchasesScreen({super.key});

  @override
  ConsumerState<DetectedPurchasesScreen> createState() =>
      _DetectedPurchasesScreenState();
}

class _DetectedPurchasesScreenState
    extends ConsumerState<DetectedPurchasesScreen> {
  final _selected = <String>{};
  bool _selecting = false;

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

  void _toggle(String id) => setState(() {
    _selected.contains(id) ? _selected.remove(id) : _selected.add(id);
  });

  void _startSelecting([String? id]) {
    HapticFeedback.selectionClick();
    setState(() {
      _selecting = true;
      if (id != null) _selected.add(id);
    });
  }

  void _stopSelecting() => setState(() {
    _selecting = false;
    _selected.clear();
  });

  Future<void> _markOneOff(Set<String> ids) =>
      runGuarded(context, () => _store.markOneOff(ids));

  Future<void> _markInstallments(Set<String> ids) async {
    final n = await _askInstallments(context);
    if (n == null || !mounted) return;
    await runGuarded(context, () => _store.markInstallments(ids, n));
  }

  Future<void> _delete(Set<String> ids) async {
    final items = ref
        .read(notificationPurchasesProvider)
        .items
        .where((p) => ids.contains(p.id))
        .toList();
    if (items.isEmpty) return;
    final added = items.where((p) => !p.isPending).length;
    final ok = await showSpendleDialog<bool>(
      context,
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DialogLabel(
            items.length == 1
                ? tr('Excluir "{0}"?', [items.first.name])
                : tr('Excluir {0} compras?', [items.length]),
          ),
          Text(
            added == 0
                ? tr('Elas saem desta lista e não entram no Spendle.')
                : tr('{0} já estava no Spendle e sai de lá também.', [added]),
            textAlign: TextAlign.center,
            style: TextStyle(color: SpendleColors.of(ctx).text, fontSize: 13),
          ),
          DialogActions(
            okLabel: tr('Excluir'),
            danger: true,
            onOk: () => Navigator.of(ctx).pop(true),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await runGuarded(context, () => _store.remove(ids));
    if (mounted) _stopSelecting();
  }

  Future<void> _addAll(List<DetectedPurchase> ready) async {
    var count = 0;
    await runGuarded(context, () async {
      count = await _store.addToSpendle({for (final p in ready) p.id});
    });
    if (!mounted || count == 0) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(
          count == 1
              ? tr('1 compra entrou no Spendle.')
              : tr('{0} compras entraram no Spendle.', [count]),
        ),
      ),
    );
  }

  Future<void> _openItem(DetectedPurchase p) async {
    final cards = ref.read(spendleDataProvider).value?.cards ?? const [];
    await showPillMenu(
      context,
      items: [
        if (p.isPending) ...[
          (
            tr('Gasto avulso'),
            SpendleIcons.addMoney,
            () => _markOneOff({p.id}),
          ),
          (tr('Parcelado'), SpendleIcons.card, () => _markInstallments({p.id})),
          if (cards.isNotEmpty)
            (tr('Trocar cartão'), SpendleIcons.card, () => _pickCard(p, cards)),
          (tr('Renomear'), SpendleIcons.pencil, () => _rename(p)),
        ],
        (tr('Excluir'), SpendleIcons.trash, () => _delete({p.id})),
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
    final cards = {
      for (final card
          in ref.watch(spendleDataProvider).value?.cards ?? <SpendleCard>[])
        card.id: card,
    };
    final pending = s.pending..sort((a, b) => b.date.compareTo(a.date));
    final added = s.added..sort((a, b) => b.date.compareTo(a.date));
    final ready = pending.where((p) => p.kindKnown).toList();
    final selectedPending = pending
        .where((p) => _selected.contains(p.id))
        .map((p) => p.id)
        .toSet();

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

    Widget row(DetectedPurchase p) => _PurchaseRow(
      key: ValueKey(p.id),
      purchase: p,
      card: cards[p.cardId],
      selecting: _selecting,
      selected: _selected.contains(p.id),
      onTap: () => _selecting ? _toggle(p.id) : _openItem(p),
      onLongPress: () => _selecting ? _toggle(p.id) : _startSelecting(p.id),
      onKind: p.isPending && !_selecting ? () => _openItem(p) : null,
    );

    final empty = pending.isEmpty && added.isEmpty;
    return PopScope(
      canPop: !_selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _stopSelecting();
      },
      child: SecondaryScreen(
        title: tr('Compras das notificações'),
        center: const SizedBox.shrink(),
        trailing: [
          if (!empty)
            CircleIconButton(
              icon: _selecting ? SpendleIcons.x : SpendleIcons.check,
              tooltip: _selecting ? tr('Sair da seleção') : tr('Selecionar'),
              onPressed: _selecting ? _stopSelecting : _startSelecting,
            ),
        ],
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: empty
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
                        if (_selecting)
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton(
                              onPressed: () => setState(() {
                                final all = {for (final p in s.items) p.id};
                                _selected.length == all.length
                                    ? _selected.clear()
                                    : _selected.addAll(all);
                              }),
                              child: Text(
                                _selected.length == s.items.length
                                    ? tr('Desmarcar todas')
                                    : tr('Marcar todas'),
                                style: TextStyle(color: c.text),
                              ),
                            ),
                          ),
                        if (pending.isNotEmpty) ...[
                          header(tr('Para adicionar ({0})', [pending.length])),
                          for (final p in pending) row(p),
                        ],
                        if (added.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          header(tr('Já no Spendle (últimos 30 dias)')),
                          for (final p in added) row(p),
                        ],
                      ],
                    ),
            ),
            const SizedBox(height: 10),
            if (_selecting) ...[
              Text(
                _selected.isEmpty
                    ? tr('Toque nas compras para marcar')
                    : _selected.length == 1
                    ? tr('1 compra marcada')
                    : tr('{0} compras marcadas', [_selected.length]),
                textAlign: TextAlign.center,
                style: TextStyle(color: c.text, fontSize: 12),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: PillButton(
                      label: tr('Avulso'),
                      primary: false,
                      onPressed: selectedPending.isEmpty
                          ? null
                          : () => _markOneOff(selectedPending),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: PillButton(
                      label: tr('Parcelado'),
                      primary: false,
                      onPressed: selectedPending.isEmpty
                          ? null
                          : () => _markInstallments(selectedPending),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: PillButton(
                      label: tr('Excluir'),
                      background: SpendleColors.danger,
                      foreground: Colors.white,
                      onPressed: _selected.isEmpty
                          ? null
                          : () => _delete({..._selected}),
                    ),
                  ),
                ],
              ),
            ] else if (ready.isNotEmpty)
              PillButton(
                label: ready.length == 1
                    ? tr('Adicionar 1 compra ao Spendle')
                    : tr('Adicionar {0} compras ao Spendle', [ready.length]),
                icon: SpendleIcons.plus,
                bold: true,
                onPressed: () => _addAll(ready),
              )
            else if (pending.isNotEmpty)
              Text(
                tr('Marque se cada compra foi avulsa ou parcelada.'),
                textAlign: TextAlign.center,
                style: TextStyle(color: c.text, fontSize: 12),
              ),
          ],
        ),
      ),
    );
  }
}

/// Pergunta em quantas vezes a compra foi parcelada.
Future<int?> _askInstallments(BuildContext context) => showSpendleDialog<int>(
  context,
  builder: (_) => const _InstallmentsDialog(),
);

/// Pergunta o número de parcelas. O campo é dono do próprio controller, para
/// ele só ser descartado quando o diálogo some de vez (depois da animação).
class _InstallmentsDialog extends StatefulWidget {
  const _InstallmentsDialog();

  @override
  State<_InstallmentsDialog> createState() => _InstallmentsDialogState();
}

class _InstallmentsDialogState extends State<_InstallmentsDialog> {
  final _controller = TextEditingController(text: '2');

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

/// Rótulo curto do tipo: "Marcar", "Avulso" ou "3x".
String kindLabel(DetectedPurchase p) => switch (p.kind) {
  PurchaseKind.unknown => tr('Marcar'),
  PurchaseKind.oneOff => tr('Avulso'),
  PurchaseKind.installments => '${p.installments}x',
};

class _PurchaseRow extends StatelessWidget {
  const _PurchaseRow({
    super.key,
    required this.purchase,
    required this.card,
    required this.selecting,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
    required this.onKind,
  });

  final DetectedPurchase purchase;
  final SpendleCard? card;
  final bool selecting;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final VoidCallback? onKind;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final p = purchase;
    final date = DateFormat.MMMd(currentIntlLocale).format(p.date);
    final where = p.debit
        ? tr('{0} · débito', [p.bank])
        : card?.name ??
              (p.cardEnding == null
                  ? tr('{0} · sem cartão', [p.bank])
                  : tr('{0} final {1} · sem cartão', [p.bank, p.cardEnding]));
    final mark = p.isPending && !p.kindKnown;
    final perInstallment = p.kind == PurchaseKind.installments
        ? tr(' · {0}x de {1}', [
            p.installments,
            formatCents((p.totalCents / (p.installments ?? 1)).round()),
          ])
        : '';
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      onLongPress: onLongPress,
      child: RowCard(
        dimmed: !p.isPending,
        children: [
          if (selecting) ...[
            RoundCheck(value: selected, onChanged: (_) => onTap()),
            const SizedBox(width: 6),
          ],
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 9),
              child: Column(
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
                  Text(
                    '${formatCents(p.totalCents)}$perInstallment',
                    style: TextStyle(color: c.text, fontSize: 13),
                  ),
                  Text(
                    '$date · $where',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: c.text.withValues(alpha: 0.7),
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          if (p.isPending)
            _KindChip(label: kindLabel(p), attention: mark, onTap: onKind)
          else
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Text(
                tr('No Spendle'),
                style: TextStyle(
                  color: c.text.withValues(alpha: 0.75),
                  fontSize: 12,
                ),
              ),
            ),
          const SizedBox(width: 4),
        ],
      ),
    );
  }
}

class _KindChip extends StatelessWidget {
  const _KindChip({required this.label, required this.attention, this.onTap});

  final String label;
  final bool attention;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final bg = attention ? SpendleColors.warning : c.fieldFill;
    return Material(
      color: bg,
      shape: StadiumBorder(
        side: BorderSide(
          color: attention ? SpendleColors.warning : c.fieldBorder,
          width: 1.2,
        ),
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: isPhoneLayout(context) ? phoneTapTarget - 8 : 30,
            minWidth: 64,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Center(
              widthFactor: 1,
              child: Text(
                label,
                style: TextStyle(
                  color: attention ? Colors.black : c.onField,
                  fontWeight: FontWeight.w700,
                  fontSize: 12.5,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
