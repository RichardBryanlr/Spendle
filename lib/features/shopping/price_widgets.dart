/// Partes da lista de compras que mostram preço: o campo de preço grande, o
/// selo de "subiu / baixou desde a última vez", a economia da compra, a
/// comparação entre mercados, a copiar a lista para outros mercados e o
/// painel de preços de um produto (histórico e previsão).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/i18n.dart';
import '../../core/money.dart';
import '../../data/models/models.dart';
import '../../state/providers.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/spendle_widgets.dart';
import 'price_insights.dart';

/// "8,5%" no idioma do app (sem sinal).
String formatPct(double value) =>
    '${NumberFormat('0.0', currentIntlLocale).format(value.abs())}%';

/// Nome do mês do ano ("março").
String monthOfYearName(int month) =>
    DateFormat.MMMM(currentIntlLocale).format(DateTime(2000, month));

String _marketName(List<Market> markets, String? id) =>
    markets.where((m) => m.id == id).firstOrNull?.name ?? tr('outro mercado');

/// Preço do item, grande e fácil de tocar. Abre um painel com o número em
/// letra grande e o teclado de números.
class PriceButton extends StatelessWidget {
  const PriceButton({
    super.key,
    required this.cents,
    required this.onChanged,
    required this.itemName,
    this.width = 104,
  });

  final int cents;
  final String itemName;
  final ValueChanged<int> onChanged;
  final double width;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final empty = cents <= 0;
    return SizedBox(
      width: width,
      child: Tooltip(
        message: tr('Preço de {0}', [itemName]),
        child: Material(
          color: c.fieldFill,
          shape: StadiumBorder(
            side: BorderSide(
              color: empty ? c.icons2 : c.fieldBorder,
              width: empty ? 1.6 : 1.2,
            ),
          ),
          child: InkWell(
            key: const ValueKey('price-button'),
            customBorder: const StadiumBorder(),
            onTap: () async {
              final v = await showPriceDialog(
                context,
                name: itemName,
                cents: cents,
              );
              if (v != null) onChanged(v);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  empty ? tr('Preço') : formatCents(cents),
                  style: TextStyle(
                    color: empty ? c.icons2 : c.text,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Painel para digitar o preço com números grandes.
Future<int?> showPriceDialog(
  BuildContext context, {
  required String name,
  required int cents,
}) => showSpendleDialog<int>(
  context,
  width: 360,
  builder: (_) => _PriceForm(name: name, cents: cents),
);

class _PriceForm extends StatefulWidget {
  const _PriceForm({required this.name, required this.cents});

  final String name;
  final int cents;

  @override
  State<_PriceForm> createState() => _PriceFormState();
}

class _PriceFormState extends State<_PriceForm> {
  late final _price = TextEditingController(text: formatCents(widget.cents));

  @override
  void dispose() {
    _price.dispose();
    super.dispose();
  }

  void _ok() => Navigator.of(context).pop(parseCents(_price.text));

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DialogLabel(widget.name, size: 18),
        const SizedBox(height: 12),
        TextField(
          key: const ValueKey('price-big-field'),
          controller: _price,
          autofocus: true,
          textAlign: TextAlign.center,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [MoneyInputFormatter()],
          onSubmitted: (_) => _ok(),
          style: TextStyle(
            color: c.text,
            fontSize: 34,
            fontWeight: FontWeight.bold,
          ),
          decoration: InputDecoration(
            filled: true,
            fillColor: c.fieldFill,
            contentPadding: const EdgeInsets.symmetric(vertical: 14),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(20),
              borderSide: BorderSide(color: c.fieldBorder),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          tr('Digite só os números: 1299 vira {0}.', [formatCents(1299)]),
          textAlign: TextAlign.center,
          style: TextStyle(color: c.muted, fontSize: 12),
        ),
        DialogActions(onOk: _ok, okLabel: tr('Salvar')),
      ],
    );
  }
}

/// Selo "▲ 8,5%" / "▼ 3,0%" do preço contra a última vez. Toque para ver o
/// histórico e a previsão.
class PriceChangeChip extends StatelessWidget {
  const PriceChangeChip({super.key, required this.change, this.onTap});

  final PriceChange? change;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final ch = change;
    if (ch == null || ch.diffCents == 0) {
      return onTap == null
          ? const SizedBox.shrink()
          : _Tap(
              onTap: onTap!,
              tooltip: tr('Ver preços e previsão'),
              child: Icon(
                Icons.query_stats,
                size: 16,
                color: SpendleColors.of(context).muted,
              ),
            );
    }
    final color = ch.up ? SpendleColors.danger : SpendleColors.ok;
    return _Tap(
      onTap: onTap,
      tooltip: tr('{0} {1} desde a última vez ({2} → {3})', [
        ch.up ? tr('Subiu') : tr('Baixou'),
        formatPct(ch.percent),
        formatCents(ch.beforeCents),
        formatCents(ch.nowCents),
      ]),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          '${ch.up ? '▲' : '▼'} ${formatPct(ch.percent)}',
          style: TextStyle(
            color: color,
            fontSize: 11.5,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }
}

class _Tap extends StatelessWidget {
  const _Tap({required this.child, required this.tooltip, this.onTap});

  final Widget child;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Padding(padding: const EdgeInsets.all(3), child: child),
    ),
  );
}

/// "Economizou 4,2% (R$ 3,10)" ou "Gastou 2,0% a mais (R$ 1,20)".
String savingsShort(TripSavings s) => s.savedCents >= 0
    ? tr('Economizou {0} ({1})', [
        formatPct(s.percent),
        formatCents(s.savedCents),
      ])
    : tr('Gastou {0} a mais ({1})', [
        formatPct(s.percent),
        formatCents(-s.savedCents),
      ]);

/// Frase da economia: "Economizou 4,2% (R$ 3,10) nos 5 itens que já tinha
/// comprado".
String savingsText(TripSavings s) {
  final base = savingsShort(s);
  return s.items == 1
      ? tr('{0} no item que já tinha comprado', [base])
      : tr('{0} nos {1} itens que já tinha comprado', [base, s.items]);
}

/// Linha da economia desta compra, embaixo de "No carrinho". Só conta o que
/// foi pego e já tinha preço de antes.
class TripSavingsLine extends StatelessWidget {
  const TripSavingsLine({super.key, required this.savings, this.onTap});

  final TripSavings? savings;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final s = savings;
    final color = s == null
        ? c.muted
        : s.savedCents > 0
        ? SpendleColors.ok
        : s.savedCents < 0
        ? SpendleColors.danger
        : c.text;
    return InkWell(
      key: const ValueKey('trip-savings'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 6),
        child: Text(
          s == null ? '' : savingsText(s),
          textAlign: TextAlign.center,
          style: TextStyle(
            color: color,
            fontSize: 13,
            fontWeight: s == null ? FontWeight.normal : FontWeight.bold,
          ),
        ),
      ),
    );
  }
}

Widget _closeButton(BuildContext context) => Padding(
  padding: const EdgeInsets.only(top: 14),
  child: PillButton(
    label: tr('Fechar'),
    onPressed: () => Navigator.of(context).pop(),
  ),
);

Widget _section(SpendleColors c, String title) => Padding(
  padding: const EdgeInsets.only(top: 14, bottom: 6),
  child: Text(
    title,
    style: TextStyle(color: c.text, fontSize: 15, fontWeight: FontWeight.bold),
  ),
);

Widget _line(
  SpendleColors c,
  String left,
  String right, {
  Color? color,
  bool bold = false,
}) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 3),
  child: Row(
    children: [
      Expanded(
        child: Text(
          left,
          style: TextStyle(color: c.text.withValues(alpha: 0.85), fontSize: 13),
        ),
      ),
      const SizedBox(width: 10),
      Text(
        right,
        style: TextStyle(
          color: color ?? c.text,
          fontSize: 13.5,
          fontWeight: bold ? FontWeight.bold : FontWeight.w600,
        ),
      ),
    ],
  ),
);

/// Painel de preços de um produto: este mês em cada mercado, o histórico e
/// a previsão de quando costuma ficar mais barato.
Future<void> showProductPrices(
  BuildContext context, {
  required ShoppingItem item,
  required List<ShoppingItem> all,
  required List<Market> markets,
}) => showSpendleDialog<void>(
  context,
  width: 440,
  builder: (context) => _ProductPrices(item: item, all: all, markets: markets),
);

class _ProductPrices extends StatelessWidget {
  const _ProductPrices({
    required this.item,
    required this.all,
    required this.markets,
  });

  final ShoppingItem item;
  final List<ShoppingItem> all;
  final List<Market> markets;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final history = priceHistory(all, item);
    final withNow = [
      ...history,
      if (item.priceCents > 0)
        PricePoint(
          month: item.month,
          marketId: item.marketId,
          cents: item.priceCents,
        ),
    ]..sort((a, b) => a.month.compareTo(b.month));
    final f = forecastPrice(withNow, item.month);
    final change = changeSinceLastTime(all, item);
    final thisMonth = [
      for (final m in markets)
        if (m.id == item.marketId && item.priceCents > 0)
          (m, item.priceCents)
        else if (sameItemIn(all, item, m.id) case final o?)
          (m, o.priceCents),
    ]..sort((a, b) => a.$2.compareTo(b.$2));

    final children = <Widget>[
      DialogLabel(item.name, size: 18),
      if (change != null)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            change.diffCents == 0
                ? tr('Mesmo preço da última vez ({0}).', [
                    formatCents(change.beforeCents),
                  ])
                : tr('{0} {1} desde a última vez: {2} → {3}.', [
                    change.up ? tr('Subiu') : tr('Baixou'),
                    formatPct(change.percent),
                    formatCents(change.beforeCents),
                    formatCents(change.nowCents),
                  ]),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: change.up
                  ? SpendleColors.danger
                  : change.down
                  ? SpendleColors.ok
                  : c.text,
              fontSize: 13,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      if (thisMonth.length > 1) ...[
        _section(c, tr('Em {0}, por mercado', [item.month.longLabel()])),
        for (final (i, (m, cents)) in thisMonth.indexed)
          _line(
            c,
            m.id == item.marketId ? tr('{0} (esta lista)', [m.name]) : m.name,
            formatCents(cents),
            color: i == 0
                ? SpendleColors.ok
                : i == thisMonth.length - 1
                ? SpendleColors.danger
                : null,
            bold: i == 0,
          ),
      ],
      _section(c, tr('Previsão')),
      if (f == null)
        Text(
          tr('Anote o preço para o Spendle começar a acompanhar.'),
          style: TextStyle(color: c.muted, fontSize: 13),
        )
      else ...[
        if (f.cheapestMonth != null)
          _line(
            c,
            tr('Costuma ficar mais barato em'),
            monthOfYearName(f.cheapestMonth!),
            color: SpendleColors.ok,
            bold: true,
          ),
        if (f.priciestMonth != null && f.priciestMonth != f.cheapestMonth)
          _line(
            c,
            tr('Costuma ficar mais caro em'),
            monthOfYearName(f.priciestMonth!),
            color: SpendleColors.danger,
          ),
        if (f.nextCheap != null)
          _line(c, tr('Próxima época boa'), f.nextCheap!.longLabel()),
        if (f.trendPercentPerMonth != null)
          _line(
            c,
            tr('Tendência'),
            f.trendPercentPerMonth!.abs() < 0.1
                ? tr('estável')
                : f.trendPercentPerMonth! > 0
                ? tr('subindo {0} por mês', [
                    formatPct(f.trendPercentPerMonth!),
                  ])
                : tr('caindo {0} por mês', [
                    formatPct(f.trendPercentPerMonth!),
                  ]),
          ),
        if (f.cheapestMarketId != null)
          _line(
            c,
            tr('Mercado que costuma cobrar menos'),
            _marketName(markets, f.cheapestMarketId),
          ),
        _line(c, tr('Preço médio'), formatCents(f.averageCents)),
        if (f.weak)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              tr(
                'Ainda são poucos preços ({0}). A cada compra anotada a previsão fica mais certa; a época do ano fica boa depois de um ano de compras.',
                [f.points],
              ),
              style: TextStyle(color: c.muted, fontSize: 12, height: 1.35),
            ),
          ),
      ],
      if (withNow.isNotEmpty) ...[
        _section(c, tr('Histórico')),
        for (final p in withNow.reversed.take(12))
          _line(
            c,
            '${p.month.longLabel()} · ${_marketName(markets, p.marketId)}',
            formatCents(p.cents),
          ),
      ],
      _closeButton(context),
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
  }
}

/// Painel "Comparar": os outros mercados contra a lista aberta, nos mesmos
/// produtos, e quanto cada ida ao mercado economizou.
Future<void> showMarketComparison(BuildContext context, WidgetRef ref) {
  final market = ref.read(activeMarketProvider);
  final markets = ref.read(spaceMarketsProvider);
  final list =
      ref.read(monthShoppingItemsProvider).value ?? const <ShoppingItem>[];
  final all = ref.read(shoppingItemsProvider).value ?? const <ShoppingItem>[];
  return showSpendleDialog<void>(
    context,
    width: 460,
    builder: (context) =>
        _MarketComparison(here: market, markets: markets, list: list, all: all),
  );
}

class _MarketComparison extends StatelessWidget {
  const _MarketComparison({
    required this.here,
    required this.markets,
    required this.list,
    required this.all,
  });

  final Market? here;
  final List<Market> markets;
  final List<ShoppingItem> list;
  final List<ShoppingItem> all;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final h = here;
    final compared = h == null
        ? const <MarketCompare>[]
        : compareMarkets(all, list, h.id, markets);
    final now = tripSavings(all, [
      for (final i in list)
        if (i.checked && !i.launched) i,
    ]);
    final trips = pastTrips(all).take(8).toList();

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DialogLabel(tr('Comparar mercados'), size: 18),
        if (h != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              tr(
                'A lista de {0} contra os outros mercados, só nos produtos com preço nos dois.',
                [h.name],
              ),
              textAlign: TextAlign.center,
              style: TextStyle(color: c.muted, fontSize: 12.5, height: 1.35),
            ),
          ),
        _section(c, tr('Esta lista em outros mercados')),
        if (compared.isEmpty)
          Text(
            tr(
              'Copie a lista para outro mercado e anote os preços de lá para comparar.',
            ),
            style: TextStyle(color: c.muted, fontSize: 13),
          )
        else
          for (final m in compared)
            _line(
              c,
              m.items == 1
                  ? tr('{0} · 1 item', [m.market.name])
                  : tr('{0} · {1} itens', [m.market.name, m.items]),
              m.diffCents == 0
                  ? tr('mesmo preço')
                  : m.diffCents < 0
                  ? tr('{0} mais barato ({1})', [
                      formatPct(m.percent),
                      formatCents(-m.diffCents),
                    ])
                  : tr('{0} mais caro ({1})', [
                      formatPct(m.percent),
                      formatCents(m.diffCents),
                    ]),
              color: m.diffCents < 0
                  ? SpendleColors.ok
                  : m.diffCents > 0
                  ? SpendleColors.danger
                  : null,
              bold: m == compared.first && m.diffCents < 0,
            ),
        _section(c, tr('Suas idas ao mercado')),
        if (now != null)
          _line(
            c,
            tr('Agora · {0}', [h?.name ?? tr('Mercado')]),
            savingsShort(now),
            color: now.savedCents >= 0
                ? SpendleColors.ok
                : SpendleColors.danger,
            bold: true,
          ),
        if (trips.isEmpty && now == null)
          Text(
            tr(
              'Depois de tocar em Paguei, cada compra aparece aqui com quanto economizou ou gastou a mais, só nos itens que você pegou.',
            ),
            style: TextStyle(color: c.muted, fontSize: 13),
          ),
        for (final t in trips)
          _line(
            c,
            '${t.month.longLabel()} · ${_marketName(markets, t.marketId)}',
            t.savings == null
                ? tr('primeira vez')
                : t.savings!.savedCents == 0
                ? tr('mesmo preço')
                : t.savings!.savedCents > 0
                ? tr('economizou {0}', [formatPct(t.savings!.percent)])
                : tr('{0} a mais', [formatPct(t.savings!.percent)]),
            color: t.savings == null || t.savings!.savedCents == 0
                ? c.muted
                : t.savings!.savedCents >= 0
                ? SpendleColors.ok
                : SpendleColors.danger,
          ),
        _closeButton(context),
      ],
    );
  }
}

/// Copiar a lista aberta para outros mercados, sem os preços (cada mercado
/// tem o seu). Itens que já estão lá não se repetem.
Future<void> copyListToMarkets(BuildContext context, WidgetRef ref) async {
  final here = ref.read(activeMarketProvider);
  final list =
      ref.read(monthShoppingItemsProvider).value ?? const <ShoppingItem>[];
  if (here == null) return;
  final others = ref
      .read(spaceMarketsProvider)
      .where((m) => m.id != here.id)
      .toList();
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (list.isEmpty || others.isEmpty) {
    messenger?.showSnackBar(
      SnackBar(
        content: Text(
          list.isEmpty
              ? tr('A lista está vazia: não há o que copiar.')
              : tr('Crie outro mercado para copiar a lista para ele.'),
        ),
      ),
    );
    return;
  }
  final chosen = await showSpendleDialog<Set<String>>(
    context,
    width: 400,
    builder: (_) => _CopyForm(here: here, others: others, count: list.length),
  );
  if (chosen == null || chosen.isEmpty || !context.mounted) return;
  final all = ref.read(shoppingItemsProvider).value ?? const <ShoppingItem>[];
  final repo = ref.read(repositoryProvider);
  var copied = 0;
  await runGuarded(context, () async {
    for (final m in others.where((m) => chosen.contains(m.id))) {
      for (final item in copyListTo(all, list, m, newId: newId)) {
        await repo.shoppingItems.upsert(item);
        copied++;
      }
    }
  });
  messenger?.showSnackBar(
    SnackBar(
      content: Text(
        copied == 0
            ? tr('Esses mercados já tinham todos os itens.')
            : tr(
                '{0} itens copiados, sem os preços. Anote os preços de lá para comparar.',
                [copied],
              ),
      ),
    ),
  );
}

class _CopyForm extends StatefulWidget {
  const _CopyForm({
    required this.here,
    required this.others,
    required this.count,
  });

  final Market here;
  final List<Market> others;
  final int count;

  @override
  State<_CopyForm> createState() => _CopyFormState();
}

class _CopyFormState extends State<_CopyForm> {
  late final _chosen = {for (final m in widget.others) m.id};

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DialogLabel(tr('Copiar a lista'), size: 18),
        const SizedBox(height: 4),
        Text(
          tr(
            'Os {0} itens de {1} vão para os mercados marcados, sem os preços: cada mercado tem o seu.',
            [widget.count, widget.here.name],
          ),
          textAlign: TextAlign.center,
          style: TextStyle(color: c.muted, fontSize: 12.5, height: 1.35),
        ),
        const SizedBox(height: 8),
        for (final m in widget.others)
          CheckboxListTile(
            key: ValueKey('copy-${m.id}'),
            value: _chosen.contains(m.id),
            dense: true,
            title: Text(m.name, style: TextStyle(color: c.text)),
            onChanged: (v) => setState(
              () => v == true ? _chosen.add(m.id) : _chosen.remove(m.id),
            ),
          ),
        DialogActions(
          onOk: () => Navigator.of(context).pop(_chosen),
          okLabel: tr('Copiar'),
          okEnabled: _chosen.isNotEmpty,
        ),
      ],
    );
  }
}
