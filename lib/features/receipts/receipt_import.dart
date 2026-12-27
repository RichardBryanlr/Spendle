import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/billing.dart';
import '../../core/money.dart';
import '../../core/year_month.dart';
import '../../data/models/models.dart';
import '../../state/providers.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/secondary_screen.dart';
import '../../ui/widgets/spendle_widgets.dart';
import '../scanner/scanner_screen.dart';
import '../shopping/list_payment.dart';
import '../shopping/product_memory.dart';
import '../../ui/platform/device_kind.dart';
import 'nfce.dart';
import 'receipt_browser.dart';
import 'receipt_match.dart';
import 'receipt_vs_list.dart';
import '../../core/i18n.dart';
import '../../data/friendly_error.dart';
import '../expenses/installment_value.dart';

enum _Target { oneOff, card, voucher }

class _Choice {
  const _Choice({
    required this.target,
    required this.name,
    required this.cardId,
    required this.installments,
    required this.updatePrices,
    required this.checkList,
    this.voucher,
  });

  final _Target target;

  /// Vale escolhido na opção "No vale".
  final Voucher? voucher;
  final String name;
  final String? cardId;
  final int installments;
  final bool updatePrices;
  final bool checkList;
}

/// Fluxo completo: câmera → baixa a nota → mostra o resumo → lança como
/// gasto avulso, despesa no cartão (à vista ou parcelada) ou gasto com vale,
/// atualiza os preços dos produtos e marca os itens da lista de compras como
/// comprados e já lançados.
Future<void> importReceipt(BuildContext context, WidgetRef ref) async {
  final receipt = await scanReceipt(context);
  if (receipt == null || !context.mounted) return;
  if (await onlyUpdateListIfPaid(context, ref, receipt)) return;
  if (!context.mounted) return;

  final choice = await showSpendleDialog<_Choice>(
    context,
    width: 460,
    builder: (_) => _ReceiptDialog(receipt: receipt),
  );
  if (choice == null || !context.mounted) return;

  final messenger = ScaffoldMessenger.maybeOf(context);
  final data = ref.read(spendleDataProvider).value;
  final repo = ref.read(repositoryProvider);
  final house = ref.read(activeHouseholdProvider);
  final company = house == null ? ref.read(activeCompanyProvider) : null;
  final date = receipt.date ?? DateTime.now();
  if (house == null) {
    ref.read(lastCardsProvider.notifier).remember(company?.id, choice.cardId);
  }

  final launchedId = newId();
  // Gasto avulso no cartão: depois do fechamento vai para a fatura seguinte.
  final oneOffMonth = oneOffMonthFor(
    date,
    house == null ? data?.cardClosingDay(choice.cardId) : null,
  );
  final nextBill =
      choice.target == _Target.oneOff &&
      oneOffMonth != YearMonth.fromDate(date);
  ReceiptVsList? vs;
  await runGuarded(context, () async {
    if (choice.target == _Target.voucher && choice.voucher != null) {
      final expense = listVoucherExpense(
        name: choice.name,
        amountCents: receipt.totalCents,
        voucher: choice.voucher!,
        date: date,
        householdId: ref.read(voucherHouseholdIdProvider),
      );
      await repo.voucherExpenses.upsert(
        VoucherExpense(
          id: launchedId,
          month: expense.month,
          date: expense.date,
          category: expense.category,
          name: expense.name,
          amountCents: expense.amountCents,
          voucherId: expense.voucherId,
          householdId: expense.householdId,
        ),
      );
    } else if (choice.target == _Target.oneOff) {
      await repo.oneOffs.upsert(
        OneOffExpense(
          id: launchedId,
          month: oneOffMonth,
          name: choice.name,
          amountCents: receipt.totalCents,
          cardId: house == null ? choice.cardId : null,
          householdId: house?.id,
          companyId: company?.id,
        ),
      );
    } else {
      final closing =
          data?.closingDayFor(choice.cardId, companyId: company?.id) ?? 1;
      final first = billMonthFor(date, closing);
      final n = choice.installments;
      await repo.expenses.upsert(
        Expense(
          id: launchedId,
          name: choice.name,
          amountCents: installmentFromTotal(receipt.totalCents, n),
          totalCents: n > 1 ? receipt.totalCents : null,
          startMonth: first,
          // À vista: aparece só na fatura da compra.
          endMonth: n == 1 ? first : null,
          installments: n > 1 ? n : null,
          purchaseDate: date,
          cardId: house == null ? choice.cardId : null,
          householdId: house?.id,
          companyId: company?.id,
        ),
      );
    }
    vs = await applyReceiptToShopping(
      ref,
      receipt,
      updatePrices: choice.updatePrices,
      checkList: choice.checkList,
      launchedExpenseId: launchedId,
    );
  });

  if (vs != null && context.mounted) {
    await showReceiptVsList(context, vs!);
    return;
  }
  messenger?.showSnackBar(
    SnackBar(
      content: Text(
        nextBill
            ? tr('{0}: {1} lançado na fatura de {2}.', [
                choice.name,
                formatCents(receipt.totalCents),
                oneOffMonth.longLabel(),
              ])
            : tr('{0}: {1} lançado.', [
                choice.name,
                formatCents(receipt.totalCents),
              ]),
      ),
    ),
  );
}

/// Se a compra da nota já foi lançada pelo Paguei, pergunta antes. Na
/// escolha "Só acertar a lista" acerta a lista, mostra o resumo e devolve
/// true (não lançar nada). false = seguir e lançar.
Future<bool> onlyUpdateListIfPaid(
  BuildContext context,
  WidgetRef ref,
  Receipt receipt,
) async {
  final paid = alreadyPaidCents(ref, receipt);
  if (paid == 0) return false;
  final only = await askOnlyUpdateList(context, paid);
  if (only == null) return true; // cancelou: nada a fazer
  if (!only) return false;
  if (!context.mounted) return true;
  ReceiptVsList? vs;
  await runGuarded(context, () async {
    vs = await applyReceiptToShopping(
      ref,
      receipt,
      updatePrices: true,
      checkList: true,
    );
  });
  if (vs != null && context.mounted) await showReceiptVsList(context, vs!);
  return true;
}

/// Abre a câmera no QR Code da nota fiscal e baixa a nota, mostrando
/// "Lendo a nota fiscal..." enquanto isso. Devolve null se a pessoa
/// cancelar ou a nota não puder ser lida (o aviso já aparece na tela).
Future<Receipt?> scanReceipt(BuildContext context) async {
  final code = await scanCode(context, ScanKind.receipt);
  if (code == null || !context.mounted) return null;

  final messenger = ScaffoldMessenger.maybeOf(context);
  void warn(Object e) => messenger?.showSnackBar(
    SnackBar(
      content: Text(e is ReceiptException ? e.message : friendlyError(e)),
      duration: const Duration(seconds: 6),
    ),
  );

  // No celular, a nota abre no navegador do app: o site da Sefaz de SP
  // recusa pedidos que não vêm de um navegador.
  if (hasReceiptBrowser) {
    try {
      final html = await openReceiptInBrowser(context, receiptUri(code));
      if (html == null) return null;
      return parseReceiptHtml(html);
    } catch (e) {
      warn(e);
      return null;
    }
  }

  final navigator = Navigator.of(context);
  showSpendleDialog<void>(
    context,
    builder: (_) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        CircularProgressIndicator(),
        SizedBox(height: 16),
        DialogLabel(tr('Lendo a nota fiscal...')),
      ],
    ),
  );

  try {
    final receipt = await fetchReceipt(code);
    navigator.pop();
    return receipt;
  } catch (e) {
    navigator.pop();
    warn(e);
    return null;
  }
}

/// A lista que a nota atende: a do mercado com o nome da loja (ou a do
/// mercado aberto), no mês da nota. Os mercados da casa que aparecem no
/// pessoal entram também: a lista da casa é lida de qualquer perfil.
List<ShoppingItem> receiptList(WidgetRef ref, Receipt receipt) {
  final date = receipt.date ?? DateTime.now();
  final month = YearMonth.fromDate(date);
  final all = [
    for (final i
        in ref.read(shoppingItemsProvider).value ?? const <ShoppingItem>[])
      // Tirado da lista sem ser comprado: fica só no histórico, e a nota não
      // o marca como comprado escondido.
      if (i.inList || i.checked) i,
  ];
  final markets = ref.read(spaceMarketsProvider);
  final market =
      marketForStore(markets, receipt.store) ?? ref.read(activeMarketProvider);
  if (market == null) {
    // Banco sem mercados: a lista do perfil aberto, como antes.
    final house = ref.read(activeHouseholdProvider);
    final company = house == null ? ref.read(activeCompanyProvider) : null;
    return [
      for (final i in all)
        if (i.month == month &&
            i.householdId == house?.id &&
            i.companyId == company?.id)
          i,
    ];
  }
  return [
    for (final i in all)
      if (i.month == month &&
          effectiveMarketId(i, markets) == market.id &&
          i.householdId == market.householdId &&
          (market.householdId != null || i.companyId == market.companyId))
        i,
  ];
}

/// Quanto da lista já foi lançado pelo Paguei no dia da nota (0 = nada).
/// Lançar a nota em cima disso contaria a compra duas vezes.
int alreadyPaidCents(WidgetRef ref, Receipt receipt) {
  final d = receipt.date ?? DateTime.now();
  return receiptList(ref, receipt)
      .where(
        (i) =>
            i.launched &&
            i.boughtOn != null &&
            i.boughtOn!.year == d.year &&
            i.boughtOn!.month == d.month &&
            i.boughtOn!.day == d.day,
      )
      .fold(0, (s, i) => s + i.totalCents);
}

/// A compra já foi lançada pelo Paguei: pergunta se é para só acertar a
/// lista com a nota (true) ou lançar de novo (false). null = cancelou.
Future<bool?> askOnlyUpdateList(BuildContext context, int paidCents) =>
    showSpendleDialog<bool>(
      context,
      width: 400,
      builder: (context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DialogLabel(tr('Esta compra já foi lançada'), size: 18),
          const SizedBox(height: 8),
          Text(
            tr(
              'O Paguei já lançou {0} desta lista. Lançar a nota de novo conta a compra duas vezes.',
              [formatCents(paidCents)],
            ),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: SpendleColors.of(context).text,
              fontSize: 13,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 12),
          PillButton(
            key: const ValueKey('nota-so-lista'),
            label: tr('Só acertar a lista'),
            onPressed: () => Navigator.of(context).pop(true),
          ),
          const SizedBox(height: 8),
          PillButton(
            label: tr('Lançar mesmo assim'),
            primary: false,
            onPressed: () => Navigator.of(context).pop(false),
          ),
        ],
      ),
    );

/// Depois de ler uma nota: guarda os preços dos produtos e acerta a lista de
/// compras (check, preço, quantidade e dia de cada item que veio). Nunca
/// cria itens: o que veio fora da lista só aparece no resumo. Com
/// [launchedExpenseId], os itens achados ficam como lançados nesse gasto,
/// para o Paguei não cobrar de novo; os já lançados ficam como estão.
///
/// Devolve a comparação da nota com a lista (null sem [checkList]).
Future<ReceiptVsList?> applyReceiptToShopping(
  WidgetRef ref,
  Receipt receipt, {
  required bool updatePrices,
  required bool checkList,
  String? launchedExpenseId,
}) async {
  final repo = ref.read(repositoryProvider);
  final date = receipt.date ?? DateTime.now();
  if (updatePrices) {
    for (final item in receipt.items) {
      await rememberPrice(
        ref,
        name: item.name,
        priceCents: item.unitCents,
        barcode: item.barcode,
        on: date,
      );
    }
  }
  if (!checkList) return null;

  final list = receiptList(ref, receipt);
  final lines = mergeReceiptLines(receipt.items);
  final match = matchReceipt(list, lines);
  for (final item in list) {
    final line = match.byItemId[item.id];
    if (line == null) continue;
    await repo.shoppingItems.upsert(
      applyReceiptLine(
        item,
        line,
        day: date,
        // Já lançado fica no gasto dele; sem a migração 0030 o banco não
        // guarda a marca.
        launchedExpenseId: item.launched || !item.hasLaunchedColumn
            ? null
            : launchedExpenseId,
      ),
    );
  }
  return compareReceipt(list, match, receipt, lines);
}

String _titleCase(String s) => s
    .toLowerCase()
    .split(' ')
    .map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1))
    .join(' ');

/// Mercado cadastrado cujo nome aparece no nome da loja da nota
/// ("Atacadão" em "ATACADAO S.A."). O nome mais comprido ganha.
Market? marketForStore(List<Market> markets, String store) {
  final s = normalizeProductName(store);
  Market? best;
  for (final m in markets) {
    final n = normalizeProductName(m.name);
    if (n.length < 3 || !s.contains(n)) continue;
    if (best == null || n.length > normalizeProductName(best.name).length) {
      best = m;
    }
  }
  return best;
}

/// Nome curto da loja: tira "LTDA", "S/A", "EIRELI"...
String shortStoreName(String store) {
  final cleaned = store
      .replaceAll(
        RegExp(
          r'\b(LTDA|S\.?/?A\.?|EIRELI|ME|EPP|COMERCIO DE|COM\.?)\b',
          caseSensitive: false,
        ),
        '',
      )
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return _titleCase(cleaned.isEmpty ? store : cleaned);
}

class _ReceiptDialog extends ConsumerStatefulWidget {
  const _ReceiptDialog({required this.receipt});

  final Receipt receipt;

  @override
  ConsumerState<_ReceiptDialog> createState() => _ReceiptDialogState();
}

class _ReceiptDialogState extends ConsumerState<_ReceiptDialog> {
  late final _name = TextEditingController(
    text: shortStoreName(widget.receipt.store),
  );
  final _installments = TextEditingController(text: '1');
  _Target _target = _Target.oneOff;
  late String? _cardId = ref.read(newExpenseCardProvider);

  /// Vales que servem para Mercado (empresa não recebe vale).
  late final List<Voucher> _vouchers = ref.read(activeCompanyProvider) != null
      ? const []
      : listVouchers(ref.read(spaceVouchersProvider).value ?? const []);
  late String? _voucherId = defaultListVoucher(_vouchers);
  bool _updatePrices = true;
  bool _checkList = true;

  @override
  void dispose() {
    _name.dispose();
    _installments.dispose();
    super.dispose();
  }

  int get _n => (int.tryParse(_installments.text) ?? 1).clamp(1, 48);

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final r = widget.receipt;
    final company = ref.watch(activeCompanyProvider)?.id;
    final cards = (ref.watch(cardsProvider).value ?? const <SpendleCard>[])
        .where((x) => x.companyId == company)
        .toList();
    final house = ref.watch(activeHouseholdProvider);
    final small = TextStyle(color: c.text.withValues(alpha: 0.7), fontSize: 12);
    final cardLabel =
        cards.where((x) => x.id == _cardId).firstOrNull?.name ??
        tr('Sem cartão definido');

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ReceiptSummary(receipt: r),
        const SizedBox(height: 14),
        DialogLabel(tr('Nome do lançamento:'), size: 14),
        PillTextField(controller: _name, height: 40),
        const SizedBox(height: 14),
        PillTabs(
          labels: [
            'Gasto avulso',
            'No cartão',
            if (_vouchers.isNotEmpty) 'No vale',
          ],
          index: _target.index,
          onChanged: (i) => setState(() => _target = _Target.values[i]),
        ),
        const SizedBox(height: 12),
        if (_target == _Target.voucher)
          Row(
            children: [
              Text(tr('Vale: '), style: small),
              Expanded(
                child: PillDropdown<String>(
                  key: const ValueKey('nota-lista-vale'),
                  label:
                      _vouchers
                          .where((v) => v.id == _voucherId)
                          .firstOrNull
                          ?.name ??
                      tr('Vales'),
                  items: [for (final v in _vouchers) (v.id, v.name)],
                  onSelected: (id) => setState(() => _voucherId = id),
                  isSelected: (id) => id == _voucherId,
                ),
              ),
            ],
          ),
        if (_target != _Target.voucher && house == null && cards.isNotEmpty)
          Row(
            children: [
              Text(tr('Cartão: '), style: small),
              Expanded(
                child: PillDropdown<String?>(
                  label: cardLabel,
                  items: [
                    (null, tr('Sem cartão definido')),
                    for (final x in cards) (x.id, x.name),
                  ],
                  onSelected: (id) => setState(() => _cardId = id),
                  isSelected: (id) => id == _cardId,
                ),
              ),
            ],
          ),
        if (_target == _Target.card) ...[
          const SizedBox(height: 10),
          Row(
            children: [
              Text(tr('Parcelas: '), style: small),
              SizedBox(
                width: 80,
                child: PillTextField(
                  controller: _installments,
                  height: 36,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  _n == 1
                      ? tr('À vista')
                      : tr('{0}× de {1}', [
                          _n,
                          formatCents((r.totalCents / _n).round()),
                        ]),
                  style: small,
                ),
              ),
            ],
          ),
        ],
        if (house != null && _target != _Target.voucher)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              tr('Vai ser lançado na casa "{0}".', [house.name]),
              textAlign: TextAlign.center,
              style: small,
            ),
          ),
        const SizedBox(height: 12),
        ReceiptCheckLine(
          label: tr('Guardar os preços para a lista de compras'),
          value: _updatePrices,
          onChanged: (v) => setState(() => _updatePrices = v),
        ),
        ReceiptCheckLine(
          label: tr('Marcar os itens comprados na lista'),
          value: _checkList,
          onChanged: (v) => setState(() => _checkList = v),
        ),
        DialogActions(
          okLabel: tr('Lançar'),
          onOk: () => Navigator.of(context).pop(
            _Choice(
              target: _target,
              name: _name.text.trim().isEmpty ? 'Compra' : _name.text.trim(),
              cardId: _cardId,
              installments: _target == _Target.card ? _n : 1,
              updatePrices: _updatePrices,
              checkList: _checkList,
              voucher: _vouchers.where((v) => v.id == _voucherId).firstOrNull,
            ),
          ),
        ),
      ],
    );
  }
}

class ReceiptCheckLine extends StatelessWidget {
  const ReceiptCheckLine({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: () => onChanged(!value),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          RoundCheck(value: value, onChanged: onChanged),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              tr(label),
              style: TextStyle(
                color: SpendleColors.of(context).text,
                fontSize: 13,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Topo dos painéis de nota fiscal: o total, a loja, a data e os itens.
class ReceiptSummary extends StatelessWidget {
  const ReceiptSummary({super.key, required this.receipt});

  final Receipt receipt;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final r = receipt;
    final small = TextStyle(color: c.text.withValues(alpha: 0.7), fontSize: 12);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          formatCents(r.totalCents),
          textAlign: TextAlign.center,
          style: TextStyle(
            color: c.text,
            fontWeight: FontWeight.bold,
            fontSize: 26,
          ),
        ),
        Text(
          '${shortStoreName(r.store)}${r.date != null ? ' · ${formatBrDate(r.date!)}' : ''} · '
          '${r.items.length == 1 ? tr('1 item') : tr('{0} itens', [r.items.length])}',
          textAlign: TextAlign.center,
          style: small,
        ),
        const SizedBox(height: 12),
        ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.22,
          ),
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final item in r.items)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          _titleCase(item.name),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: c.text, fontSize: 12.5),
                        ),
                      ),
                      if (item.quantity != 1)
                        Text(
                          ' ${item.quantity.toStringAsFixed(item.quantity % 1 == 0 ? 0 : 3).replaceAll('.', ',')}× ',
                          style: small,
                        ),
                      Text(
                        formatCents(item.totalCents),
                        style: TextStyle(color: c.text, fontSize: 12.5),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
