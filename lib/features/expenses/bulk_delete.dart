import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/money.dart';
import '../../core/year_month.dart';
import '../../data/models/models.dart';
import '../../data/repositories/spendle_repository.dart';
import '../../state/providers.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/rename_focus.dart';
import '../../ui/widgets/spendle_widgets.dart';
import '../../core/i18n.dart';

/// Linha no modo de seleção: toque marca ou desmarca.
/// (o) Nome ............ R$ 0,00
///
/// Ao entrar no modo de edição, a bolinha de marcar aparece crescendo e o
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

/// Barra que substitui o rodapé no modo de edição (segurar uma linha no
/// celular, ou o lápis do rodapé no computador):
///
/// [Renomear]  [Marcar como pagas]
/// [Cancelar] [Todas] [Excluir (n)]
///
/// As ações de cima valem para todas as linhas marcadas de uma vez.
class EditModeBar extends StatelessWidget {
  const EditModeBar({
    super.key,
    required this.count,
    required this.allSelected,
    required this.allPaid,
    required this.feminine,
    required this.onCancel,
    required this.onToggleAll,
    required this.onDelete,
    required this.onRename,
    required this.onTogglePaid,
  });

  final int count;
  final bool allSelected;

  /// Todas as marcadas já estão pagas: o botão vira "Marcar como não pagas".
  final bool allPaid;

  /// Despesas (feminino) ou gastos avulsos (masculino), para o texto do
  /// botão de pagar concordar.
  final bool feminine;

  final VoidCallback onCancel;
  final VoidCallback onToggleAll;
  final VoidCallback onDelete;
  final VoidCallback onRename;
  final VoidCallback onTogglePaid;

  @override
  Widget build(BuildContext context) {
    final none = count == 0;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: PillButton(
                label: tr('Renomear'),
                icon: SpendleIcons.pencil,
                onPressed: none ? null : onRename,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: PillButton(
                label: paidActionLabel(
                  count: count,
                  feminine: feminine,
                  unmark: allPaid && !none,
                ),
                icon: SpendleIcons.check,
                onPressed: none ? null : onTogglePaid,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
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
                label: none ? tr('Excluir') : tr('Excluir ({0})', [count]),
                primary: !none,
                background: none ? null : SpendleColors.danger,
                foreground: none ? null : Colors.white,
                onPressed: none ? null : onDelete,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Texto do botão de pagar do modo de edição, concordando com o número e o
/// gênero ("Marcar como pagas" para despesas, "Marcar como pago" para um
/// gasto avulso).
String paidActionLabel({
  required int count,
  required bool feminine,
  required bool unmark,
}) {
  final one = count == 1;
  if (unmark) {
    if (feminine) {
      return one ? tr('Marcar como não paga') : tr('Marcar como não pagas');
    }
    return one ? tr('Marcar como não pago') : tr('Marcar como não pagos');
  }
  if (feminine) return one ? tr('Marcar como paga') : tr('Marcar como pagas');
  return one ? tr('Marcar como pago') : tr('Marcar como pagos');
}

/// Nome novo para várias linhas de uma vez, no mesmo "renomear em foco" de
/// uma linha só. Se todas já têm o mesmo nome, ele vem preenchido.
Future<String?> askBulkRename(
  BuildContext context,
  List<String> names,
  String noun,
) {
  final distinct = names.toSet();
  final shown = names.take(3).map((n) => n.isEmpty ? tr('Sem nome') : n);
  final more = names.length - 3;
  return showRenameFocus(
    context,
    title: tr('Renomear {0} {1}', [names.length, noun]),
    initial: distinct.length == 1 ? distinct.first : '',
    details: [...shown, if (more > 0) '+$more'].join('  ·  '),
  );
}

/// Dá o mesmo [name] a todas as despesas e gastos avulsos marcados. Grava só
/// o que muda, pelo mesmo caminho de quando se renomeia uma linha.
Future<void> renameAll(
  SpendleRepository repo, {
  List<Expense> expenses = const [],
  List<OneOffExpense> oneOffs = const [],
  required String name,
}) async {
  for (final e in expenses) {
    if (e.name != name) await repo.expenses.upsert(e.copyWith(name: name));
  }
  for (final o in oneOffs) {
    if (o.name != name) await repo.oneOffs.upsert(o.copyWith(name: name));
  }
}

/// Marca ([paid] true) ou desmarca como pagas, em [month], todas as
/// despesas e gastos avulsos marcados. As despesas guardam o pagamento por
/// mês, então os outros meses não mudam.
Future<void> setPaidAll(
  SpendleRepository repo, {
  List<Expense> expenses = const [],
  List<OneOffExpense> oneOffs = const [],
  required YearMonth month,
  required bool paid,
}) async {
  for (final e in expenses) {
    if (e.isPaidIn(month) != paid) {
      await repo.expenses.upsert(e.setPaidIn(month, paid));
    }
  }
  for (final o in oneOffs) {
    if (o.paid != paid) await repo.oneOffs.upsert(o.copyWith(paid: paid));
  }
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
