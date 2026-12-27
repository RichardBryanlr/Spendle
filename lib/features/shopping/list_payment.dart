import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/i18n.dart';
import '../../core/money.dart';
import '../../core/voucher_cycle.dart';
import '../../core/billing.dart';
import '../../core/year_month.dart';
import '../../data/models/models.dart';
import '../../state/providers.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/secondary_screen.dart';
import '../../ui/widgets/spendle_widgets.dart';
import '../vouchers/voucher_uses.dart';

/// Tipo dos gastos que saem da lista de compras.
const listCategory = 'Mercado';

/// Como está a lista em relação aos gastos: o que foi marcado e ainda não
/// virou gasto, e o que já foi lançado.
class ListPayment {
  const ListPayment({
    required this.pending,
    required this.pendingCents,
    required this.launchedCents,
  });

  /// Itens com check que ainda não foram lançados em nenhum gasto. Só eles
  /// entram no "Paguei": o que ficou sem check não foi comprado.
  final List<ShoppingItem> pending;
  final int pendingCents;
  final int launchedCents;
}

ListPayment listPaymentOf(Iterable<ShoppingItem> items) {
  final pending = [
    for (final i in items)
      if (i.checked && !i.launched) i,
  ];
  return ListPayment(
    pending: pending,
    pendingCents: pending.fold(0, (s, i) => s + i.totalCents),
    launchedCents: items
        .where((i) => i.launched)
        .fold(0, (s, i) => s + i.totalCents),
  );
}

/// Quanto ainda sobra em [voucher] no mês de vale de [date].
int voucherLeftCents(
  Voucher voucher,
  Iterable<VoucherExpense> expenses,
  DateTime date,
) {
  final cycle = voucherCycleMonth(date, voucher.reloadDay);
  final spent = expenses
      .where(
        (e) =>
            e.voucherId == voucher.id &&
            voucherCycleMonth(e.date, voucher.reloadDay) == cycle,
      )
      .fold<int>(0, (s, e) => s + e.amountCents);
  return voucher.amountCents - spent;
}

/// Vales que podem pagar a lista: os do espaço que servem para Mercado.
List<Voucher> listVouchers(List<Voucher> vouchers) =>
    vouchersForCategory(vouchers, listCategory);

/// Vale escolhido de início: o único marcado para Mercado; senão o primeiro.
String? defaultListVoucher(List<Voucher> vouchers) {
  final usable = listVouchers(vouchers);
  return autoVoucherFor(usable, listCategory) ?? usable.firstOrNull?.id;
}

/// Data do gasto: hoje, ou o dia 1 quando a lista aberta é de outro mês.
DateTime listLaunchDate(YearMonth month, [DateTime? now]) {
  final today = now ?? DateTime.now();
  return month == YearMonth.fromDate(today) ? today : month.dateAt(1);
}

/// Gasto com vale que a lista vira ao pagar.
VoucherExpense listVoucherExpense({
  required String name,
  required int amountCents,
  required Voucher voucher,
  required DateTime date,
  String? householdId,
}) => VoucherExpense(
  id: newId(),
  month: YearMonth.fromDate(date),
  date: date,
  category: listCategory,
  name: name,
  amountCents: amountCents,
  voucherId: voucher.id,
  // Num vale da casa, o gasto fica na casa, para quem divide o vale ver.
  householdId: voucher.householdId ?? householdId,
);

/// Valor sugerido para uma parte do pagamento: num vale, o que sobra nele
/// (sem passar do que falta pagar); senão, tudo o que falta.
int suggestedPart(int remaining, {Voucher? voucher, int free = 0}) {
  if (remaining <= 0) return 0;
  if (voucher == null || free <= 0) return remaining;
  return free < remaining ? free : remaining;
}

/// Uma parte do pagamento: um vale (ou null = "Outro pagamento") e o valor.
typedef ListPaymentPart = ({Voucher? voucher, int cents});

class _ListPaymentChoice {
  const _ListPaymentChoice(this.name, this.parts, this.cardId);

  final String name;
  final List<ListPaymentPart> parts;

  /// Cartão do gasto avulso (só fora das casas).
  final String? cardId;
}

/// "Paguei": os itens marcados viram gastos. Cada parte do pagamento vira um
/// gasto: num vale (tipo Mercado) ou, com "Outro pagamento", em Gastos
/// Avulsos com o nome do mercado. Os itens ficam marcados como lançados e
/// não entram duas vezes. Com a migração 0033, o que foi comprado sai da
/// lista da vez e fica no histórico.
Future<void> payShoppingList(BuildContext context, WidgetRef ref) async {
  final items =
      ref.read(monthShoppingItemsProvider).value ?? const <ShoppingItem>[];
  final payment = listPaymentOf(items);
  if (payment.pending.isEmpty) return;
  final house = ref.read(shoppingHouseholdIdProvider);
  final company = house == null ? ref.read(activeCompanyProvider) : null;
  // Empresa não recebe vale.
  final vouchers = company != null
      ? const <Voucher>[]
      : listVouchers(
          ref.read(spaceVouchersProvider).value ?? const <Voucher>[],
        );
  final cards = house != null
      ? const <SpendleCard>[]
      : (ref.read(cardsProvider).value ?? const <SpendleCard>[])
            .where((c) => c.companyId == company?.id)
            .toList();
  final month = ref.read(selectedMonthProvider);
  final date = listLaunchDate(month);
  final market = ref.read(activeMarketProvider);

  final choice = await showSpendleDialog<_ListPaymentChoice>(
    context,
    width: 460,
    builder: (_) => ListPaymentDialog(
      payment: payment,
      vouchers: vouchers,
      cards: cards,
      initialCard: ref.read(newExpenseCardProvider),
      expenses:
          ref.read(voucherExpensesProvider).value ?? const <VoucherExpense>[],
      date: date,
      defaultName: market?.name ?? tr('Mercado'),
    ),
  );
  if (choice == null || !context.mounted) return;

  final repo = ref.read(repositoryProvider);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final ids = [for (final _ in choice.parts) newId()];
  // Gasto avulso no cartão: depois do fechamento vai para a fatura seguinte.
  final cardBill = oneOffMonthFromView(
    month,
    cards.where((c) => c.id == choice.cardId).firstOrNull?.closingDay,
  );
  // A lista como está agora: alguém da casa pode ter mexido enquanto o
  // painel estava aberto.
  final listNow = ref.read(monthShoppingItemsProvider).value ?? items;
  await runGuarded(context, () async {
    for (var k = 0; k < choice.parts.length; k++) {
      final part = choice.parts[k];
      final voucher = part.voucher;
      if (voucher != null) {
        final e = listVoucherExpense(
          name: choice.name,
          amountCents: part.cents,
          voucher: voucher,
          date: date,
          householdId: ref.read(voucherHouseholdIdProvider),
        );
        await repo.voucherExpenses.upsert(
          VoucherExpense(
            id: ids[k],
            month: e.month,
            date: e.date,
            category: e.category,
            name: e.name,
            amountCents: e.amountCents,
            voucherId: e.voucherId,
            householdId: e.householdId,
          ),
        );
      } else {
        if (house == null) {
          ref
              .read(lastCardsProvider.notifier)
              .remember(company?.id, choice.cardId);
        }
        await repo.oneOffs.upsert(
          OneOffExpense(
            id: ids[k],
            month: cardBill,
            name: choice.name,
            amountCents: part.cents,
            cardId: house == null ? choice.cardId : null,
            householdId: house,
            companyId: company?.id,
          ),
        );
      }
    }
    // Os itens guardam o primeiro gasto: apagar esse gasto desfaz a compra
    // (o banco devolve os itens para a lista). E o que foi comprado sai da
    // lista da vez e fica no histórico, para a próxima ida ao mercado
    // começar só com o que falta. O que ficou sem check continua na lista.
    final pendingIds = {for (final i in payment.pending) i.id};
    for (final item in listNow) {
      final isPending = pendingIds.contains(item.id);
      final launch = isPending && item.hasLaunchedColumn;
      final archive = item.hasInListColumn && item.checked;
      if (!launch && !archive) continue;
      await repo.shoppingItems.upsert(
        item.copyWith(
          launchedExpenseId: launch ? ids.first : null,
          inList: archive ? false : null,
        ),
      );
    }
  });
  final String text;
  final total = choice.parts.fold<int>(0, (s, p) => s + p.cents);
  final only = choice.parts.length == 1 ? choice.parts.single : null;
  final voucher = only?.voucher;
  if (only == null) {
    text = tr('{0} lançado em {1} partes.', [
      formatCents(total),
      choice.parts.length,
    ]);
  } else if (voucher == null) {
    text = cardBill == month
        ? tr('{0} lançado em Gastos Avulsos.', [formatCents(total)])
        : tr('{0} lançado na fatura de {1}.', [
            formatCents(total),
            cardBill.longLabel(),
          ]);
  } else {
    final cycle = voucherCycleMonth(date, voucher.reloadDay);
    text = cycle == YearMonth.fromDate(date)
        ? tr('{0} lançado no {1}.', [formatCents(total), voucher.name])
        : tr('{0} entrou em {1}: o {2} renova no dia {3}.', [
            choice.name,
            cycle.longLabel(),
            voucher.name,
            voucher.reloadDay,
          ]);
  }
  messenger?.showSnackBar(SnackBar(content: Text(text)));
}

/// Painel do "Paguei": valor pago (começa com o total dos itens marcados),
/// as formas de pagamento (um vale, outro vale, "Outro pagamento"), cada uma
/// com o seu valor, e o nome do gasto. A última forma fica com o resto.
class ListPaymentDialog extends StatefulWidget {
  const ListPaymentDialog({
    super.key,
    required this.payment,
    required this.vouchers,
    required this.expenses,
    required this.date,
    required this.defaultName,
    this.cards = const [],
    this.initialCard,
  });

  final ListPayment payment;
  final List<Voucher> vouchers;
  final List<VoucherExpense> expenses;
  final DateTime date;
  final String defaultName;

  /// Cartões para o gasto avulso (vazio nas casas).
  final List<SpendleCard> cards;
  final String? initialCard;

  @override
  State<ListPaymentDialog> createState() => _ListPaymentDialogState();
}

/// Valor da opção "Outro pagamento" na lista de formas de pagar.
const _otherPayment = '';

class _Part {
  _Part(this.payWith);

  String payWith;

  /// Valor digitado. A última parte não tem: fica com o resto.
  final value = TextEditingController();
}

class _ListPaymentDialogState extends State<ListPaymentDialog> {
  late final _total = TextEditingController(
    text: formatCents(widget.payment.pendingCents),
  );
  late final _name = TextEditingController(text: widget.defaultName);
  late final _parts = [
    _Part(defaultListVoucher(widget.vouchers) ?? _otherPayment),
  ];
  late String? _cardId = widget.cards.any((c) => c.id == widget.initialCard)
      ? widget.initialCard
      : null;
  bool _tried = false;

  @override
  void dispose() {
    _total.dispose();
    _name.dispose();
    for (final p in _parts) {
      p.value.dispose();
    }
    super.dispose();
  }

  Voucher? _voucherOf(String payWith) =>
      widget.vouchers.where((v) => v.id == payWith).firstOrNull;

  int _free(Voucher v) {
    final left = voucherLeftCents(v, widget.expenses, widget.date);
    return left < 0 ? 0 : left;
  }

  /// Formas de pagar ainda não usadas em outra parte.
  List<String> _options({String? keep}) => [
    for (final o in [for (final v in widget.vouchers) v.id, _otherPayment])
      if (o == keep || _parts.every((p) => p.payWith != o)) o,
  ];

  /// Valor de cada parte; a última fica com o que falta do total.
  List<int> _amounts() {
    final total = parseCents(_total.text);
    final out = <int>[];
    var used = 0;
    for (var k = 0; k < _parts.length; k++) {
      final last = k == _parts.length - 1;
      final cents = last ? total - used : parseCents(_parts[k].value.text);
      out.add(cents);
      used += cents;
    }
    return out;
  }

  void _addPart() {
    final free = _options();
    if (free.isEmpty) return;
    final amounts = _amounts();
    final last = _parts.last;
    // A parte que era a última passa a ter valor próprio: o que sobra no
    // vale dela (ou o resto todo, se não for vale), e a nova fica com o resto.
    final v = _voucherOf(last.payWith);
    last.value.text = formatCents(
      suggestedPart(amounts.last, voucher: v, free: v == null ? 0 : _free(v)),
    );
    setState(() => _parts.add(_Part(free.first)));
  }

  void _removePart(int k) {
    setState(() {
      _parts.removeAt(k).value.dispose();
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final small = TextStyle(
      color: c.text.withValues(alpha: 0.75),
      fontSize: 12.5,
      height: 1.35,
    );
    final n = widget.payment.pending.length;
    final total = parseCents(_total.text);
    final amounts = _amounts();
    final split = _parts.length > 1;
    final anyOther = _parts.any((p) => p.payWith == _otherPayment);

    Widget partRow(int k) {
      final part = _parts[k];
      final last = k == _parts.length - 1;
      final voucher = _voucherOf(part.payWith);
      final cents = amounts[k];
      final free = voucher == null ? 0 : _free(voucher);
      final over = voucher == null ? 0 : cents - free;
      final String note;
      if (voucher == null) {
        note = tr('Vai para Gastos Avulsos com o nome do mercado.');
      } else if (over > 0) {
        note = voucher.householdId == null
            ? tr(
                'Sobra {0} no {1}. Os {2} que passarem vão para "A completar", em Vales.',
                [formatCents(free), voucher.name, formatCents(over)],
              )
            : tr(
                'Sobra {0} no {1}. Os {2} que passarem ficam para quem pagou: vocês escolhem em Vales.',
                [formatCents(free), voucher.name, formatCents(over)],
              );
      } else {
        note = tr('Sobra {0} no {1}. Depois desta compra, {2}.', [
          formatCents(free),
          voucher.name,
          formatCents(free - cents),
        ]);
      }
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: PillDropdown<String>(
                    key: ValueKey('lista-pagamento-$k'),
                    label: voucher?.name ?? tr('Outro pagamento'),
                    height: 40,
                    expand: true,
                    items: [
                      for (final o in _options(keep: part.payWith))
                        (o, _voucherOf(o)?.name ?? tr('Outro pagamento')),
                    ],
                    isSelected: (v) => v == part.payWith,
                    onSelected: (v) => setState(() => part.payWith = v),
                  ),
                ),
                if (split) ...[
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 96,
                    child: last
                        ? Tooltip(
                            message: tr('O resto do total'),
                            child: ValuePill(
                              key: ValueKey('lista-resto-$k'),
                              cents: cents,
                              primary: false,
                            ),
                          )
                        : PillTextField(
                            key: ValueKey('lista-parte-$k'),
                            controller: part.value,
                            height: 40,
                            keyboardType: TextInputType.number,
                            inputFormatters: [MoneyInputFormatter()],
                            error: _tried && cents <= 0,
                            onChanged: (_) => setState(() {}),
                          ),
                  ),
                  GhostIconButton(
                    icon: SpendleIcons.x,
                    tooltip: tr('Tirar esta parte'),
                    onPressed: () => _removePart(k),
                  ),
                ],
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(top: 4, left: 4),
              child: Text(
                note,
                style: small.copyWith(
                  color: over > 0 || (_tried && cents <= 0)
                      ? SpendleColors.danger
                      : null,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DialogLabel(tr('Como vocês pagaram?'), size: 18),
        const SizedBox(height: 4),
        Text(
          n == 1
              ? tr('1 item marcado na lista.')
              : tr('{0} itens marcados na lista.', [n]),
          style: small,
        ),
        const SizedBox(height: 12),
        DialogLabel(tr('Valor pago:'), size: 14),
        PillTextField(
          key: const ValueKey('lista-valor'),
          controller: _total,
          height: 40,
          keyboardType: TextInputType.number,
          inputFormatters: [MoneyInputFormatter()],
          error: _tried && total <= 0,
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 12),
        DialogLabel(tr('Pago com:'), size: 14),
        for (var k = 0; k < _parts.length; k++) partRow(k),
        if (_options().isNotEmpty)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const ValueKey('lista-dividir'),
              onPressed: _addPart,
              icon: SpendleIcon(SpendleIcons.plus, color: c.text, size: 12),
              label: Text(
                tr('Dividir em outra forma de pagamento'),
                style: TextStyle(color: c.text, fontSize: 13),
              ),
            ),
          ),
        if (anyOther && widget.cards.isNotEmpty) ...[
          const SizedBox(height: 6),
          DialogLabel(tr('Cartão:'), size: 14),
          PillDropdown<String?>(
            key: const ValueKey('lista-cartao'),
            label:
                widget.cards.where((x) => x.id == _cardId).firstOrNull?.name ??
                tr('Sem cartão definido'),
            height: 40,
            expand: true,
            items: [
              (null, tr('Sem cartão definido')),
              for (final x in widget.cards) (x.id, x.name),
            ],
            isSelected: (id) => id == _cardId,
            onSelected: (id) => setState(() => _cardId = id),
          ),
        ],
        const SizedBox(height: 12),
        DialogLabel(tr('Nome do gasto:'), size: 14),
        PillTextField(controller: _name, height: 40),
        const SizedBox(height: 10),
        Text(
          tr(
            'Só entram os itens com check, e eles ficam marcados como lançados.',
          ),
          style: small,
          textAlign: TextAlign.center,
        ),
        DialogActions(
          okLabel: tr('Lançar'),
          onOk: () {
            setState(() => _tried = true);
            final a = _amounts();
            if (total <= 0 || a.any((x) => x <= 0)) return;
            Navigator.of(context).pop(
              _ListPaymentChoice(
                _name.text.trim().isEmpty
                    ? widget.defaultName
                    : _name.text.trim(),
                [
                  for (var k = 0; k < _parts.length; k++)
                    (voucher: _voucherOf(_parts[k].payWith), cents: a[k]),
                ],
                anyOther ? _cardId : null,
              ),
            );
          },
        ),
      ],
    );
  }
}

/// Linha embaixo dos totais da lista: o botão "Paguei" para lançar o que foi
/// marcado, ou o que já foi lançado, ou uma frase explicando que a lista
/// sozinha não é gasto.
class ListPaymentLine extends StatelessWidget {
  const ListPaymentLine({super.key, required this.items});

  final List<ShoppingItem> items;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final c = SpendleColors.of(context);
    final payment = listPaymentOf(items);
    final small = TextStyle(
      color: c.text.withValues(alpha: 0.75),
      fontSize: 12.5,
      height: 1.35,
    );
    final Widget child;
    if (payment.pending.isNotEmpty) {
      child = Consumer(
        builder: (context, ref, _) => PillButton(
          key: const ValueKey('paguei'),
          label: tr('Paguei {0}', [formatCents(payment.pendingCents)]),
          icon: SpendleIcons.shopcart,
          bold: true,
          onPressed: () => payShoppingList(context, ref),
        ),
      );
    } else if (payment.launchedCents > 0) {
      // Lançado pela nota fiscal (ou antes da migração 0033): dá para tirar
      // da lista e deixar no histórico.
      final canArchive = items.any((i) => i.launched && i.hasInListColumn);
      child = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            tr('{0} desta lista já foi lançado.', [
              formatCents(payment.launchedCents),
            ]),
            textAlign: TextAlign.center,
            style: small,
          ),
          if (canArchive)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Consumer(
                builder: (context, ref, _) => PillButton(
                  key: const ValueKey('lista-para-historico'),
                  label: tr('Tirar o que foi lançado da lista'),
                  primary: false,
                  onPressed: () => runGuarded(context, () async {
                    final repo = ref.read(repositoryProvider);
                    for (final i in items) {
                      if (!i.launched || !i.hasInListColumn) continue;
                      await repo.shoppingItems.upsert(
                        i.copyWith(inList: false),
                      );
                    }
                  }),
                ),
              ),
            ),
        ],
      );
    } else {
      child = Text(
        tr('A lista só anota. Marque o que pegar e toque em Paguei no caixa.'),
        textAlign: TextAlign.center,
        style: small,
      );
    }
    return Padding(padding: const EdgeInsets.only(top: 10), child: child);
  }
}
