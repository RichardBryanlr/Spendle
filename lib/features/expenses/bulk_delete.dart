import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/money.dart';
import '../../core/year_month.dart';
import '../../data/models/models.dart';
import '../../state/providers.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/spendle_widgets.dart';
import '../../core/i18n.dart';

/// Linha no modo de seleção: toque marca ou desmarca.
/// (o) Nome ............ R$ 0,00
///
/// Ao entrar no modo de exclusão, a bolinha de marcar aparece crescendo e o
/// resto da linha abre espaço para ela, uma linha logo depois da outra.
class SelectableRow extends StatefulWidget {
  const SelectableRow({
    super.key,
    required this.name,
    required this.amountCents,
    required this.selected,
    required this.onToggle,
    this.index = 0,
  });

  final String name;
  final int amountCents;
  final bool selected;
  final VoidCallback onToggle;

  /// Posição na lista, para as linhas entrarem uma depois da outra.
  final int index;

  @override
  State<SelectableRow> createState() => _SelectableRowState();
}

class _SelectableRowState extends State<SelectableRow>
    with SingleTickerProviderStateMixin {
  static const _step = 0.07;
  static const _maxDelayed = 6;

  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 380),
  )..forward();

  late final Animation<double> _in = CurvedAnimation(
    parent: _c,
    curve: Interval(
      (widget.index.clamp(0, _maxDelayed) * _step).toDouble(),
      1,
      curve: Curves.easeOutBack,
    ),
  );

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onToggle,
      child: RowCard(
        children: [
          AnimatedBuilder(
            animation: _in,
            builder: (context, child) {
              final t = _in.value.clamp(0.0, 1.0);
              return ClipRect(
                child: Align(
                  alignment: Alignment.centerLeft,
                  widthFactor: t,
                  child: Transform.scale(
                    scale: _in.value.clamp(0.0, 1.2),
                    child: child,
                  ),
                ),
              );
            },
            child: Padding(
              padding: const EdgeInsets.only(right: 10),
              child: RoundCheck(
                value: widget.selected,
                tooltip: widget.selected ? tr('Desmarcar') : tr('Marcar'),
                onChanged: (_) => widget.onToggle(),
              ),
            ),
          ),
          Expanded(
            child: Text(
              widget.name.isEmpty ? tr('Sem nome') : widget.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: c.text, fontSize: 14),
            ),
          ),
          Text(
            formatCents(widget.amountCents),
            style: TextStyle(color: c.text, fontSize: 14),
          ),
          const SizedBox(width: 6),
        ],
      ),
    );
  }
}

/// No celular: apertar e segurar uma linha entra no modo de seleção, já com
/// essa linha marcada.
///
/// O toque longo daqui dispara um pouco antes (400 ms) do que o dos campos de
/// texto e das dicas (500 ms). Assim, segurar em cima do nome ou do valor
/// também seleciona a linha, em vez de selecionar o texto do campo. Um toque
/// rápido continua indo para o campo, para editar como antes.
class LongPressToSelect extends StatelessWidget {
  const LongPressToSelect({
    super.key,
    required this.onLongPress,
    required this.child,
  });

  /// null = desligado (mês só de leitura, por exemplo).
  final VoidCallback? onLongPress;
  final Widget child;

  static const delay = Duration(milliseconds: 400);

  @override
  Widget build(BuildContext context) {
    final action = onLongPress;
    if (action == null) return child;
    return RawGestureDetector(
      behavior: HitTestBehavior.translucent,
      gestures: {
        LongPressGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
              () =>
                  LongPressGestureRecognizer(duration: delay, debugOwner: this),
              (r) => r.onLongPress = () {
                HapticFeedback.mediumImpact();
                action();
              },
            ),
      },
      child: child,
    );
  }
}

/// Barra que substitui o rodapé enquanto há seleção:
/// [Cancelar] [Todas] [Excluir (n)]
class BulkDeleteBar extends StatelessWidget {
  const BulkDeleteBar({
    super.key,
    required this.count,
    required this.allSelected,
    required this.onCancel,
    required this.onToggleAll,
    required this.onDelete,
  });

  final int count;
  final bool allSelected;
  final VoidCallback onCancel;
  final VoidCallback onToggleAll;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: PillButton(
          label: tr('Cancelar'),
          primary: false,
          onPressed: onCancel,
        ),
      ),
      const SizedBox(width: 8),
      Expanded(
        child: PillButton(
          label: allSelected ? tr('Nenhuma') : tr('Todas'),
          primary: false,
          onPressed: onToggleAll,
        ),
      ),
      const SizedBox(width: 8),
      Expanded(
        child: PillButton(
          label: count == 0 ? tr('Excluir') : tr('Excluir ({0})', [count]),
          primary: count > 0,
          background: count == 0 ? null : SpendleColors.danger,
          foreground: count == 0 ? null : Colors.white,
          onPressed: count == 0 ? null : onDelete,
        ),
      ),
    ],
  );
}

/// Pergunta antes de excluir várias linhas de uma vez.
Future<bool> confirmBulkDelete(
  BuildContext context,
  int count,
  String noun,
) async {
  final result = await showSpendleDialog<bool>(
    context,
    builder: (ctx) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DialogLabel(tr('Excluir {0} {1} de uma vez?', [count, noun])),
        DialogActions(
          okLabel: tr('Excluir'),
          danger: true,
          onOk: () => Navigator.of(ctx).pop(true),
        ),
      ],
    ),
  );
  return result ?? false;
}

/// Tira a despesa do mês. Recorrente criada antes deste mês é encerrada no mês
/// anterior (o histórico dos meses passados continua); as outras são apagadas.
Future<void> removeExpenseFromMonth(
  WidgetRef ref,
  Expense expense,
  YearMonth month,
) {
  final repo = ref.read(repositoryProvider);
  if (!expense.isInstallment && expense.startMonth.isBefore(month)) {
    return repo.expenses.upsert(expense.copyWith(endMonth: month.previous));
  }
  return repo.expenses.delete(expense.id);
}
