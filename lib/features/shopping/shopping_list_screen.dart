import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../tutorial/tutorial.dart';
import '../../core/money.dart';
import '../../core/year_month.dart';
import '../../data/models/models.dart';
import '../../state/providers.dart';
import '../../ui/platform/device_kind.dart';
import '../../ui/widgets/secondary_screen.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/spendle_widgets.dart';
import '../receipts/receipt_import.dart';
import '../scanner/scanner_screen.dart';
import '../scanner/product_code.dart';
import 'list_payment.dart';
import 'market_bar.dart';
import 'product_memory.dart';
import '../../core/i18n.dart';

/// Lê um código de barras e põe o produto na lista: nome pela memória ou
/// pelas bases abertas da Open Food Facts, preço pelo último pago.
Future<void> scanProductToList(BuildContext context, WidgetRef ref) async {
  final code = await scanCode(context, ScanKind.barcode);
  if (code == null || !context.mounted) return;
  final repo = ref.read(repositoryProvider);
  final month = ref.read(selectedMonthProvider);
  // Num mercado da casa, o item fica na casa.
  final houseId = ref.read(shoppingHouseholdIdProvider);
  final company = houseId == null ? ref.read(activeCompanyProvider) : null;
  final messenger = ScaffoldMessenger.maybeOf(context);
  final products = ref.read(productsProvider).value ?? const <Product>[];
  final market = ref.read(activeMarketProvider)?.id;
  final items =
      ref.read(monthShoppingItemsProvider).value ?? const <ShoppingItem>[];
  final allItems =
      ref.read(shoppingItemsProvider).value ?? const <ShoppingItem>[];

  // Já está na lista: soma 1 na quantidade.
  final existing = items.where((i) => sameBarcode(i.barcode, code)).firstOrNull;
  if (existing != null) {
    await runGuarded(
      context,
      () => repo.shoppingItems.upsert(
        existing.copyWith(quantity: existing.quantity + 1),
      ),
    );
    messenger?.showSnackBar(
      SnackBar(
        content: Text(
          tr('{0}: agora {1} unidades', [existing.name, existing.quantity + 1]),
        ),
      ),
    );
    return;
  }

  final known = findProduct(products, barcode: code);
  var name = known?.name ?? await lookupProductName(code);
  if (name == null && context.mounted) {
    name = await showTextDialog(
      context,
      title: tr('Produto novo! Qual o nome?'),
      hint: tr('Ex.: Café Pilão 500g'),
      okLabel: tr('Adicionar'),
      details: tr(
        'Não achei o código {0} nas bases abertas de produtos. Da próxima vez que você ler esse código, o Spendle já sabe o nome.',
        [code],
      ),
    );
  }
  if (name == null || name.trim().isEmpty || !context.mounted) return;

  // Último preço pago neste mercado; se nunca comprou aqui, o geral.
  final price = suggestedPrice(
    allItems,
    products,
    marketId: market,
    barcode: code,
    name: name,
  );
  await runGuarded(
    context,
    () => repo.shoppingItems.upsert(
      ShoppingItem(
        id: newId(),
        month: month,
        name: name!.trim(),
        priceCents: price,
        barcode: code,
        householdId: houseId,
        companyId: company?.id,
        marketId: market,
      ),
    ),
  );
  // Guarda o nome para a próxima leitura, mesmo sem preço ainda.
  if (known == null) {
    final userId = ref.read(userIdProvider);
    await repo.products.upsert(
      Product(
        id: productId(userId, barcode: code, name: name),
        name: name.trim(),
        barcode: code,
      ),
    );
  }
  messenger?.showSnackBar(
    SnackBar(
      content: Text(
        price > 0
            ? tr('{0}: último preço {1}', [name, formatCents(price)])
            : tr('{0} adicionado', [name]),
      ),
    ),
  );
}

/// "Lista de compras" (antiga squarearea4):
/// [Nome] [R$ 0,00] [Qtd] (✔) [lixeira] ... Total (+) No carrinho
class ShoppingListScreen extends ConsumerWidget {
  const ShoppingListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(monthShoppingItemsProvider);
    final month = ref.watch(selectedMonthProvider);
    final repo = ref.read(repositoryProvider);
    final house = ref.watch(activeHouseholdProvider);
    final company = ref.watch(activeCompanyProvider);
    final space = house?.name ?? company?.name;
    final market = ref.watch(activeMarketProvider);
    final products = ref.watch(productsProvider).value ?? const <Product>[];
    final allItems =
        ref.watch(shoppingItemsProvider).value ?? const <ShoppingItem>[];
    final c = SpendleColors.of(context);
    // Gastos com vale, para a etiqueta dos itens lançados dizer "No vale".
    final voucherIds = {
      for (final e
          in ref.watch(voucherExpensesProvider).value ??
              const <VoucherExpense>[])
        e.id,
    };
    Widget launchedBadge(ShoppingItem item) => RowBadge(
      text: voucherIds.contains(item.launchedExpenseId)
          ? tr('No vale')
          : tr('Lançado'),
      tint: SpendleColors.ok,
    );

    return SecondaryScreen(
      title: space == null
          ? tr('Lista de compras')
          : tr('Lista de compras · {0}', [space]),
      body: WithTip(
        tip: SpendleTip.shoppingList,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Os atalhos ficam ao lado do cartão do mercado, e não mais no
            // topo junto do mês.
            MarketBar(
              shortcuts: [
                MarketShortcut(
                  icon: SpendleIcons.barcode,
                  label: tr('Código'),
                  tooltip: hasCameraScanner
                      ? tr('Ler código de barras')
                      : tr('Digitar o código'),
                  onPressed: () => scanProductToList(context, ref),
                ),
                MarketShortcut(
                  icon: SpendleIcons.receipt,
                  iconSize: 16,
                  label: tr('Nota'),
                  tooltip: hasCameraScanner
                      ? tr('Ler nota fiscal e marcar itens')
                      : tr('Colar o link da nota'),
                  onPressed: () => importReceipt(context, ref),
                ),
              ],
            ),
            Expanded(
              child: AsyncBody(
                value: items,
                builder: (list) {
                  final sorted = [...list]
                    ..sort(
                      (a, b) => a.checked == b.checked
                          ? a.name.compareTo(b.name)
                          : (a.checked ? 1 : -1),
                    );
                  final total = list.fold<int>(0, (s, i) => s + i.totalCents);
                  final inCart = list
                      .where((i) => i.checked)
                      .fold<int>(0, (s, i) => s + i.totalCents);
                  Future<void> save(ShoppingItem i) =>
                      runGuarded(context, () => repo.shoppingItems.upsert(i));

                  return SquareArea(
                    empty: market == null
                        ? tr('Lista vazia')
                        : tr('Nada anotado para {0}', [market.name]),
                    emptyArt: SpendleArt.emptyCart,
                    emptyHint: tr(
                      'Toque no + para anotar o primeiro item, ou leia o código de barras de um produto.',
                    ),
                    rows: [
                      for (final item in sorted)
                        ItemRow(
                          key: ValueKey(item.id),
                          // Já no carrinho: apagado, como as despesas pagas.
                          done: item.checked,
                          name: NameCell(
                            value: item.name,
                            focusTitle: tr('Renomear item'),
                            details: item.quantity == 1
                                ? formatCents(item.priceCents)
                                : '${item.quantity} × ${formatCents(item.priceCents)}',
                            onRename: (t) {
                              // Produto já comprado antes: preenche o último preço
                              // (deste mercado, se já comprou aqui).
                              final known = item.priceCents == 0
                                  ? suggestedPrice(
                                      allItems,
                                      products,
                                      marketId: market?.id,
                                      name: t,
                                      excludeId: item.id,
                                    )
                                  : 0;
                              save(
                                item.copyWith(
                                  name: t,
                                  priceCents: known > 0 ? known : null,
                                ),
                              );
                            },
                          ),
                          details: (phone) => [
                            // Já virou gasto no vale (ou pela nota fiscal). No
                            // celular a etiqueta vai no fim da linha.
                            if (item.launched && !phone)
                              Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: launchedBadge(item),
                              ),
                            if (!phone)
                              _PriceTrend(
                                product: findProduct(
                                  products,
                                  barcode: item.barcode,
                                  name: item.name,
                                ),
                                c: c,
                              ),
                            SizedBox(
                              width: phone ? 104 : 86,
                              child: InlineField(
                                value: formatCents(item.priceCents),
                                money: true,
                                textAlign: phone
                                    ? TextAlign.start
                                    : TextAlign.center,
                                padding: phone
                                    ? phoneDetailPadding
                                    : InlineField.defaultPadding,
                                onCommit: (t) {
                                  final cents = parseCents(t);
                                  save(item.copyWith(priceCents: cents));
                                  rememberPrice(
                                    ref,
                                    name: item.name,
                                    priceCents: cents,
                                    barcode: item.barcode,
                                  );
                                },
                              ),
                            ),
                            if (phone)
                              _PriceTrend(
                                product: findProduct(
                                  products,
                                  barcode: item.barcode,
                                  name: item.name,
                                ),
                                c: c,
                              ),
                            if (phone && !item.launched)
                              Text(
                                tr('  qtd.'),
                                style: TextStyle(
                                  color: c.text.withValues(alpha: 0.6),
                                  fontSize: 12,
                                ),
                              ),
                            SizedBox(
                              width: 40,
                              child: Tooltip(
                                message: tr('Quantidade'),
                                child: InlineField(
                                  value: '${item.quantity}',
                                  textAlign: TextAlign.center,
                                  keyboardType: TextInputType.number,
                                  padding: phone
                                      ? phoneDetailPadding
                                      : InlineField.defaultPadding,
                                  inputFormatters: [
                                    FilteringTextInputFormatter.digitsOnly,
                                  ],
                                  onCommit: (t) {
                                    final q = int.tryParse(t) ?? 1;
                                    save(
                                      item.copyWith(quantity: q < 1 ? 1 : q),
                                    );
                                  },
                                ),
                              ),
                            ),
                            if (phone && item.launched)
                              Flexible(
                                child: Padding(
                                  padding: const EdgeInsets.only(left: 8),
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: Alignment.centerLeft,
                                    child: launchedBadge(item),
                                  ),
                                ),
                              ),
                            if (!phone) const SizedBox(width: 6),
                          ],
                          actions: [
                            RoundCheck(
                              value: item.checked,
                              tooltip: item.launched
                                  ? tr('Já lançado')
                                  : tr('Já peguei'),
                              onChanged: (v) {
                                // Desmarcar um item lançado deixaria o gasto
                                // com um valor que a lista não mostra mais.
                                if (item.launched) {
                                  ScaffoldMessenger.maybeOf(context)
                                      ?.showSnackBar(
                                        SnackBar(
                                          content: Text(
                                            tr(
                                              'Esse item já foi lançado. Para desfazer, apague o gasto em Vales ou em Gastos Avulsos.',
                                            ),
                                          ),
                                        ),
                                      );
                                  return;
                                }
                                save(item.copyWith(checked: v));
                              },
                            ),
                            if (!isPhoneLayout(context))
                              const SizedBox(width: 6),
                            GhostIconButton(
                              icon: SpendleIcons.trash,
                              tooltip: tr('Excluir'),
                              onPressed: () async {
                                if (await confirmDelete(context, item.name) &&
                                    context.mounted) {
                                  await runGuarded(
                                    context,
                                    () => repo.shoppingItems.delete(item.id),
                                  );
                                }
                              },
                            ),
                          ],
                        ),
                    ],
                    footer: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Expanded(
                              child: Labeled(
                                label: tr('Total'),
                                child: ValuePill(cents: total),
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              child: CircleIconButton(
                                icon: SpendleIcons.plus,
                                size: 32,
                                tooltip: tr('Adicionar item'),
                                // No app do celular o + abre um painel com nome, preço
                                // e quantidade, em vez de criar um item em branco.
                                onPressed: isMobileApp(context)
                                    ? () => _showNewItemSheet(
                                        context,
                                        ref,
                                        products,
                                      )
                                    : () => save(
                                        ShoppingItem(
                                          id: newId(),
                                          month: month,
                                          name: tr('Item de mercado'),
                                          householdId: ref.read(
                                            shoppingHouseholdIdProvider,
                                          ),
                                          companyId:
                                              ref.read(
                                                    shoppingHouseholdIdProvider,
                                                  ) ==
                                                  null
                                              ? company?.id
                                              : null,
                                          marketId: market?.id,
                                        ),
                                      ),
                              ),
                            ),
                            Expanded(
                              child: Labeled(
                                label: tr('No carrinho'),
                                child: ValuePill(cents: inCart, primary: false),
                              ),
                            ),
                          ],
                        ),
                        // Ao pagar, o que foi marcado vira gasto (no vale ou avulso).
                        ListPaymentLine(items: list),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Setinha ↑/↓ quando o último preço pago mudou em relação ao anterior.
class _PriceTrend extends StatelessWidget {
  const _PriceTrend({required this.product, required this.c});

  final Product? product;
  final SpendleColors c;

  @override
  Widget build(BuildContext context) {
    final change = product?.priceChangeCents ?? 0;
    if (change == 0) return const SizedBox.shrink();
    final up = change > 0;
    return Tooltip(
      message: tr('{0} {1} desde a compra anterior ({2} → {3})', [
        up ? tr('Subiu') : tr('Baixou'),
        formatCents(change.abs()),
        formatCents(product!.prevPriceCents!),
        formatCents(product!.lastPriceCents),
      ]),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: Text(
          up ? '▲' : '▼',
          style: TextStyle(
            color: up ? SpendleColors.danger : SpendleColors.ok,
            fontSize: 10,
          ),
        ),
      ),
    );
  }
}

/// Painel do + da lista de compras no celular.
Future<void> _showNewItemSheet(
  BuildContext context,
  WidgetRef ref,
  List<Product> products,
) async {
  final item = await showSpendleDialog<ShoppingItem>(
    context,
    builder: (_) => _NewItemForm(
      month: ref.read(selectedMonthProvider),
      householdId: ref.read(shoppingHouseholdIdProvider),
      companyId: ref.read(activeCompanyProvider)?.id,
      marketId: ref.read(activeMarketProvider)?.id,
      products: products,
      items: ref.read(shoppingItemsProvider).value ?? const [],
    ),
  );
  if (item == null || !context.mounted) return;
  await runGuarded(
    context,
    () => ref.read(repositoryProvider).shoppingItems.upsert(item),
  );
  if (item.priceCents > 0) {
    await rememberPrice(ref, name: item.name, priceCents: item.priceCents);
  }
}

class _NewItemForm extends StatefulWidget {
  const _NewItemForm({
    required this.month,
    required this.householdId,
    required this.marketId,
    required this.products,
    required this.items,
    this.companyId,
  });

  final YearMonth month;
  final String? householdId;
  final String? companyId;
  final String? marketId;
  final List<Product> products;

  /// Todos os itens já anotados, para lembrar o preço de cada mercado.
  final List<ShoppingItem> items;

  @override
  State<_NewItemForm> createState() => _NewItemFormState();
}

class _NewItemFormState extends State<_NewItemForm> {
  final _name = TextEditingController();
  final _price = TextEditingController(text: formatCents(0));
  final _qty = TextEditingController(text: '1');
  bool _tried = false;
  bool _priceTouched = false;

  bool get _nameOk => _name.text.trim().isNotEmpty;

  @override
  void dispose() {
    _name.dispose();
    _price.dispose();
    _qty.dispose();
    super.dispose();
  }

  void _nameChanged(String t) {
    // Produto já comprado antes: sugere o último preço pago neste mercado
    // (ou em qualquer lugar, se nunca comprou aqui).
    if (!_priceTouched) {
      _price.text = formatCents(
        suggestedPrice(
          widget.items,
          widget.products,
          marketId: widget.marketId,
          name: t,
        ),
      );
    }
    setState(() {});
  }

  void _ok() {
    setState(() => _tried = true);
    if (!_nameOk) return;
    final q = int.tryParse(_qty.text) ?? 1;
    Navigator.of(context).pop(
      ShoppingItem(
        id: newId(),
        month: widget.month,
        name: _name.text.trim(),
        priceCents: parseCents(_price.text),
        quantity: q < 1 ? 1 : q,
        householdId: widget.householdId,
        companyId: widget.householdId == null ? widget.companyId : null,
        marketId: widget.marketId,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      DialogLabel(tr('Novo item'), size: 18),
      const SizedBox(height: 10),
      DialogLabel(tr('Nome:'), size: 14),
      PillTextField(
        controller: _name,
        autofocus: true,
        hint: tr('Ex.: Arroz'),
        error: _tried && !_nameOk,
        onChanged: _nameChanged,
      ),
      const SizedBox(height: 12),
      Row(
        children: [
          Expanded(
            flex: 3,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DialogLabel(tr('Preço:'), size: 14),
                PillTextField(
                  controller: _price,
                  keyboardType: TextInputType.number,
                  inputFormatters: [MoneyInputFormatter()],
                  onChanged: (_) => _priceTouched = true,
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 2,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DialogLabel(tr('Quantidade:'), size: 14),
                PillTextField(
                  controller: _qty,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                ),
              ],
            ),
          ),
        ],
      ),
      DialogActions(onOk: _ok, okLabel: tr('Adicionar')),
    ],
  );
}
