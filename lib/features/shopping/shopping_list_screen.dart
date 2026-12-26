import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../tutorial/tutorial.dart';
import '../../core/money.dart';
import '../../core/year_month.dart';
import '../../data/models/models.dart';
import '../../data/repositories/spendle_repository.dart';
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
import 'price_insights.dart';
import 'price_tag.dart';
import 'price_tag_camera.dart';
import 'price_widgets.dart';
import 'product_memory.dart';
import 'product_name_dialog.dart';
import 'shopping_history.dart';
import '../../core/i18n.dart';

/// Tira [item] da lista da vez sem apagar o que ele ensinou: nome, preço,
/// mês e mercado ficam no histórico de itens e nos preços. O que não foi
/// comprado perde o check, para não contar como compra; o que já foi lançado
/// num gasto continua como compra daquele gasto. Antes da migração 0033 não
/// há como guardar fora da lista, e o item é apagado como antes.
Future<void> removeFromList(SpendleRepository repo, ShoppingItem item) {
  if (!item.hasInListColumn) return repo.shoppingItems.delete(item.id);
  return repo.shoppingItems.upsert(
    item.copyWith(inList: false, checked: item.launched ? null : false),
  );
}

/// Aviso do preço lido, um pouco mais longo que o normal para dar tempo de
/// ler a comparação.
SnackBar priceReadSnack(String text) =>
    SnackBar(content: Text(text), duration: const Duration(seconds: 6));

/// "Sabão: R$ 19,98, baixou R$ 7,92 (28,4%) desde a última compra". Sem
/// compra anterior, só o preço.
String priceComparedText(String name, PriceChange? change, int nowCents) {
  final now = formatCents(nowCents);
  if (change == null) return tr('{0} por {1}', [name, now]);
  if (change.diffCents == 0) {
    return tr('{0}: {1}, o mesmo preço da última compra neste mercado', [
      name,
      now,
    ]);
  }
  return tr(
    change.up
        ? '{0}: {1}, subiu {2} ({3}) desde a última compra neste mercado'
        : '{0}: {1}, baixou {2} ({3}) desde a última compra neste mercado',
    [name, now, formatCents(change.diffCents.abs()), formatPct(change.percent)],
  );
}

/// Logo depois do código de barras, no celular, a câmera já abre na
/// etiqueta de preço: o preço lido vale sozinho, sem tocar em nada, e fica
/// no item. Devolve o item com o preço novo (ou o mesmo, se a pessoa fechar
/// a câmera ou o aparelho não ler etiquetas).
Future<ShoppingItem> readPriceAfterScan(
  BuildContext context,
  WidgetRef ref,
  ShoppingItem item, {
  bool replacesSuggestion = false,
}) async {
  if (!hasPriceTagReader || !context.mounted) return item;
  final tag = await scanPriceTag(context, autoUse: true);
  if (!context.mounted) return item;
  return applyPriceTag(
    context,
    ref,
    item,
    tag,
    replacesSuggestion: replacesSuggestion,
  );
}

/// Põe no item o que a etiqueta trouxe: o preço de uma unidade e, no
/// atacarejo, os preços por quantidade ("a partir de 3, R$ 3,49 cada").
/// Uma etiqueta sem faixas deixa as que o item já tinha. Com
/// [replacesSuggestion], o preço que estava no item era só a sugestão do
/// item novo, e não fica como o preço anterior.
Future<ShoppingItem> applyPriceTag(
  BuildContext context,
  WidgetRef ref,
  ShoppingItem item,
  PriceTag? tag, {
  bool replacesSuggestion = false,
}) async {
  final cents = tag?.priceCents;
  if (cents == null || cents <= 0 || !context.mounted) return item;
  final priced = item.copyWith(
    priceCents: cents,
    priceTiers: tag!.tiers.isNotEmpty
        ? tag.tiers
        : cleanPriceTiers(item.priceTiers, normalCents: cents),
    clearPrevPrice: replacesSuggestion,
  );
  await runGuarded(
    context,
    () => ref.read(repositoryProvider).shoppingItems.upsert(priced),
  );
  await rememberPrice(
    ref,
    name: item.name,
    priceCents: cents,
    barcode: item.barcode,
  );
  return priced;
}

/// Põe na lista um pacote da balança (queijo, frios, carne). Cada pacote é
/// um item, com o valor que veio no código; o nome vem da memória pelo
/// código do produto, igual em todos os pacotes dele.
Future<void> addScaleItem(
  BuildContext context,
  WidgetRef ref,
  ScaleLabel scale,
) async {
  final repo = ref.read(repositoryProvider);
  final houseId = ref.read(shoppingHouseholdIdProvider);
  final company = houseId == null ? ref.read(activeCompanyProvider) : null;
  final messenger = ScaffoldMessenger.maybeOf(context);
  final products = ref.read(productsProvider).value ?? const <Product>[];
  final known = findProduct(products, barcode: scale.productCode);
  final name =
      known?.name ??
      await showProductNameDialog(
        context,
        code: scale.productCode,
        // As bases abertas não conhecem códigos de balança.
        lookup: Future.value(null),
      );
  if (name == null || name.trim().isEmpty || !context.mounted) return;
  final item = ShoppingItem(
    id: newId(),
    month: ref.read(selectedMonthProvider),
    name: name.trim(),
    priceCents: scale.totalCents,
    barcode: scale.productCode,
    householdId: houseId,
    companyId: company?.id,
    marketId: ref.read(activeMarketProvider)?.id,
  );
  await runGuarded(context, () => repo.shoppingItems.upsert(item));
  if (known == null) {
    final userId = ref.read(userIdProvider);
    await repo.products.upsert(
      Product(
        id: productId(userId, barcode: scale.productCode, name: name),
        name: name.trim(),
        barcode: scale.productCode,
      ),
    );
  }
  if (!context.mounted) return;
  // O código não trouxe o valor (balança que grava o peso): lê na etiqueta.
  final priced = scale.totalCents > 0
      ? item
      : await readPriceAfterScan(context, ref, item);
  messenger?.showSnackBar(
    SnackBar(
      content: Text(
        priced.priceCents > 0
            ? tr('{0}: pacote de {1}', [
                item.name,
                formatCents(priced.priceCents),
              ])
            : tr('{0} adicionado', [item.name]),
      ),
    ),
  );
}

/// Lê um código de barras e põe o produto na lista: nome pela memória ou
/// pelas bases abertas da Open Food Facts, preço pelo último pago. No
/// celular, em seguida lê o preço na etiqueta ([readPriceAfterScan]).
Future<void> scanProductToList(BuildContext context, WidgetRef ref) async {
  final code = await scanCode(context, ScanKind.barcode);
  if (code == null || !context.mounted) return;
  // Etiqueta da balança: o preço do pacote já vem no código.
  final scale = scaleLabelOf(code);
  if (scale != null) return addScaleItem(context, ref, scale);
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
    final more = existing.copyWith(quantity: existing.quantity + 1);
    await runGuarded(context, () => repo.shoppingItems.upsert(more));
    if (!context.mounted) return;
    // O preço de antes: o da linha ou, sem ele, a última compra neste
    // mercado.
    final before = more.priceCents > 0
        ? more.priceCents
        : (lastTimePrice(allItems, more)?.cents ?? 0);
    final priced = await readPriceAfterScan(context, ref, more);
    // A unidade a mais alcançou o preço por quantidade: avisa.
    final quantity = more.tierApplied && !existing.tierApplied
        ? tr('{0}: agora {1} unidades, {2} cada no preço por quantidade', [
            existing.name,
            more.quantity,
            formatCents(more.unitCents),
          ])
        : tr('{0}: agora {1} unidades', [existing.name, more.quantity]);
    messenger?.showSnackBar(
      priceReadSnack(
        priced.priceCents != more.priceCents
            ? priceComparedText(
                existing.name,
                priceChangeFrom(before, priced.priceCents),
                priced.priceCents,
              )
            : quantity,
      ),
    );
    return;
  }

  final known = findProduct(products, barcode: code);
  // Produto já guardado: entra na lista na hora. Produto novo: a janela do
  // nome abre na hora e a busca nas bases abertas preenche o nome por trás.
  // Se a busca não achar, a câmera da etiqueta abre sozinha e o nome vem
  // dela (com o preço junto, sem ler a etiqueta de novo).
  PriceTag? tag;
  String? name = known?.name;
  if (name == null) {
    final typed = await showProductNameDialogWithTag(
      context,
      code: code,
      lookup: lookupProductName(code),
      readTag: hasPriceTagReader
          ? (ctx) => scanPriceTag(ctx, autoUse: true)
          : null,
    );
    name = typed?.name;
    tag = typed?.tag;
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
  final item = ShoppingItem(
    id: newId(),
    month: month,
    name: name.trim(),
    priceCents: price,
    barcode: code,
    householdId: houseId,
    companyId: company?.id,
    marketId: market,
  );
  await runGuarded(context, () => repo.shoppingItems.upsert(item));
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
  if (!context.mounted) return;
  // A comparação é com a última compra neste mercado; a sugestão pode ter
  // vindo de outro.
  final lastHere = lastTimePrice(allItems, item)?.cents ?? 0;
  final priced = tag?.priceCents != null
      ? await applyPriceTag(context, ref, item, tag, replacesSuggestion: true)
      : await readPriceAfterScan(context, ref, item, replacesSuggestion: true);
  if (priced.priceCents != price) {
    messenger?.showSnackBar(
      priceReadSnack(
        priceComparedText(
          name.trim(),
          priceChangeFrom(lastHere, priced.priceCents),
          priced.priceCents,
        ),
      ),
    );
    return;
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

/// Aviso de item já lançado que está na tela agora, e o messenger que o
/// mostra.
ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? _launchedNotice;
ScaffoldMessengerState? _launchedNoticeMessenger;

/// Mostra o aviso de item já lançado uma vez só. Cada toque no check punha
/// mais um aviso na fila do ScaffoldMessenger, de 4 s cada; tocando algumas
/// vezes, o mesmo aviso voltava sem parar depois de sumir. Enquanto um está
/// na tela, os toques seguintes não enfileiram outro.
void _showLaunchedNotice(BuildContext context) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  if (_launchedNotice != null &&
      identical(_launchedNoticeMessenger, messenger) &&
      messenger.mounted) {
    return;
  }
  final notice = messenger.showSnackBar(
    SnackBar(
      content: Text(
        tr(
          'Esse item já foi lançado. Para desfazer, apague o gasto em Vales ou em Gastos Avulsos.',
        ),
      ),
    ),
  );
  _launchedNotice = notice;
  _launchedNoticeMessenger = messenger;
  notice.closed.whenComplete(() {
    if (identical(_launchedNotice, notice)) {
      _launchedNotice = null;
      _launchedNoticeMessenger = null;
    }
  });
}

/// "Lista de compras" (antiga squarearea4):
/// [Nome] [▲ 8%] [R$ 0,00] [Qtd] (✔) [lixeira] ... No carrinho (+), a
/// economia da compra e o Paguei.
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
    final markets = ref.watch(spaceMarketsProvider);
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
            // Levar a lista para outros mercados e comparar os preços.
            if (markets.length > 1)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Tooltip(
                        message: tr('Copiar a lista para outros mercados'),
                        child: PillButton(
                          key: const ValueKey('copy-list'),
                          label: tr('Copiar lista'),
                          icon: SpendleIcons.copy,
                          primary: false,
                          height: 30,
                          fontSize: 12.5,
                          onPressed: () => copyListToMarkets(context, ref),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Tooltip(
                        message: tr('Comparar preços entre mercados'),
                        child: PillButton(
                          key: const ValueKey('compare-markets'),
                          label: tr('Comparar preços'),
                          icon: SpendleIcons.sparkle,
                          primary: false,
                          height: 30,
                          fontSize: 12.5,
                          onPressed: () => showMarketComparison(context, ref),
                        ),
                      ),
                    ),
                  ],
                ),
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
                  // Sem total da lista: só vale o que foi pego.
                  final inCart = list
                      .where((i) => i.checked)
                      .fold<int>(0, (s, i) => s + i.totalCents);
                  // Economia desta ida: só os itens pegos e ainda não pagos.
                  final savings = tripSavings(allItems, [
                    for (final i in list)
                      if (i.checked && !i.launched) i,
                  ]);
                  // Subiu ou baixou desde a última compra neste mercado: o
                  // preço que a linha tinha antes ou a última ida ali. Os
                  // outros mercados ficam no painel de preços.
                  PriceChange? changeOf(ShoppingItem i) =>
                      changeInThisMarket(allItems, i);
                  void openPrices(ShoppingItem i) => showProductPrices(
                    context,
                    item: i,
                    all: allItems,
                    markets: markets,
                    change: changeOf(i),
                  );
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
                            details: [
                              item.quantity == 1
                                  ? formatCents(item.unitCents)
                                  : '${item.quantity} × ${formatCents(item.unitCents)}',
                              // Atacarejo: o preço da faixa já vale, ou
                              // quantas faltam para ele.
                              if (item.tierApplied)
                                tr('preço por quantidade (normal {0})', [
                                  formatCents(item.priceCents),
                                ])
                              else if (item.nextTier case final next?)
                                tr('leve mais {0}: {1} cada', [
                                  next.minQuantity - item.quantity,
                                  formatCents(next.unitCents),
                                ]),
                              if (cheaperElsewhere(allItems, item, markets)
                                  case final best?)
                                tr('{0} no {1}', [
                                  formatCents(best.cents),
                                  best.market.name,
                                ]),
                            ].join(' · '),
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
                              PriceChangeChip(
                                change: changeOf(item),
                                onTap: () => openPrices(item),
                              ),
                            // Preço grande: toque abre o painel com o número
                            // em letra grande e o teclado de números.
                            PriceButton(
                              width: phone ? 100 : 96,
                              cents: item.priceCents,
                              itemName: item.name,
                              tiers: item.priceTiers,
                              onTiersChanged: (cents, tiers) {
                                save(
                                  item.copyWith(
                                    priceCents: cents,
                                    priceTiers: tiers,
                                  ),
                                );
                                rememberPrice(
                                  ref,
                                  name: item.name,
                                  priceCents: cents,
                                  barcode: item.barcode,
                                );
                              },
                              onChanged: (cents) {
                                save(item.copyWith(priceCents: cents));
                                rememberPrice(
                                  ref,
                                  name: item.name,
                                  priceCents: cents,
                                  barcode: item.barcode,
                                );
                              },
                              // Outro tamanho saiu mais em conta: o item
                              // fica com o tamanho e o preço dele.
                              onSwap: (swap) {
                                save(
                                  item.copyWith(
                                    name: swap.name,
                                    priceCents: swap.cents,
                                    replaceBarcode: true,
                                    newBarcode: swap.barcode,
                                  ),
                                );
                                rememberPrice(
                                  ref,
                                  name: swap.name,
                                  priceCents: swap.cents,
                                  barcode: swap.barcode,
                                );
                              },
                            ),
                            // Atacarejo: quanto falta para o preço por
                            // quantidade, ou o preço dele já valendo.
                            if (item.priceTiers.isNotEmpty)
                              Flexible(
                                child: Padding(
                                  padding: const EdgeInsets.only(left: 4),
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: TierChip(
                                      item: item,
                                      onReach: item.launched
                                          ? null
                                          : (q) => save(
                                              item.copyWith(quantity: q),
                                            ),
                                    ),
                                  ),
                                ),
                              ),
                            if (phone)
                              Flexible(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: PriceChangeChip(
                                    change: changeOf(item),
                                    onTap: () => openPrices(item),
                                  ),
                                ),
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
                                  _showLaunchedNotice(context);
                                  return;
                                }
                                // Guarda o dia em que pegou: a previsão
                                // acha o dia mais barato (ex.: dia da carne).
                                save(
                                  item.copyWith(
                                    checked: v,
                                    boughtOn: v ? DateTime.now() : null,
                                    clearBoughtOn: !v,
                                  ),
                                );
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
                                    () => removeFromList(repo, item),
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
                                label: tr('No carrinho'),
                                child: ValuePill(cents: inCart),
                              ),
                            ),
                            // O que já foi comprado volta para a lista
                            // com um toque.
                            Padding(
                              padding: const EdgeInsets.only(left: 8),
                              child: CircleIconButton(
                                key: const ValueKey('historico'),
                                icon: SpendleIcons.book,
                                size: 32,
                                tooltip: tr('Histórico de itens'),
                                onPressed: () => showShoppingHistory(context),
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
                          ],
                        ),
                        // Quanto esta compra saiu mais barata ou mais cara
                        // que da última vez, só no que foi pego.
                        if (savings != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: TripSavingsLine(
                              savings: savings,
                              onTap: () => showMarketComparison(context, ref),
                            ),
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
  String? _barcode;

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
        barcode: _barcode,
      ),
    );
  }

  /// Foto da etiqueta: nome (se ainda vazio), preço e código.
  void _fromTag(PriceTag tag) => setState(() {
    if (_name.text.trim().isEmpty && tag.name != null) _name.text = tag.name!;
    if (tag.priceCents != null) {
      _price.text = formatCents(tag.priceCents!);
      _priceTouched = true;
    }
    _barcode = tag.barcode ?? _barcode;
  });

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
      if (hasPriceTagReader)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: PriceTagButton(onRead: _fromTag),
        ),
      DialogActions(onOk: _ok, okLabel: tr('Adicionar')),
    ],
  );
}
