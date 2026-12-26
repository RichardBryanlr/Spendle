/// Partes da lista de compras que mostram preço: o campo de preço grande, o
/// selo de "subiu / baixou desde a última vez", a economia da compra, a
/// comparação entre mercados, a copiar a lista para outros mercados e o
/// painel de preços de um produto (histórico e previsão).
library;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/services.dart';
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
import 'price_tag.dart';
import 'price_tag_camera.dart';
import 'size_compare.dart';
import '../../ui/platform/device_kind.dart';

/// "8,5%" no idioma do app (sem sinal).
String formatPct(double value) =>
    '${NumberFormat('0.0', currentIntlLocale).format(value.abs())}%';

/// Nome do mês do ano ("março").
String monthOfYearName(int month) =>
    DateFormat.MMMM(currentIntlLocale).format(DateTime(2000, month));

/// Nome do dia da semana ("terça-feira"), de [DateTime.weekday].
String weekdayName(int weekday) =>
    DateFormat.EEEE(currentIntlLocale)
        .format(DateTime(2024, 1, weekday)); // 1/1/2024 foi uma segunda.

/// Parte do mês da previsão: 0, 1 ou 2.
String monthPartName(int part) => switch (part) {
  0 => tr('dias 1 a 10'),
  1 => tr('dias 11 a 20'),
  _ => tr('dia 21 em diante'),
};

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
    this.onSwap,
    this.tiers = const [],
    this.onTiersChanged,
  });

  final int cents;
  final String itemName;
  final ValueChanged<int> onChanged;

  /// Preços por quantidade do item. Com [onTiersChanged], o painel deixa
  /// editar; ele recebe o preço e as faixas juntos, num só salvamento.
  final List<PriceTier> tiers;
  final void Function(int cents, List<PriceTier> tiers)? onTiersChanged;
  final double width;

  /// Trocar o item por outro tamanho (nome com o tamanho novo e o preço
  /// dele), escolhido em "Comparar tamanhos".
  final ValueChanged<SizeSwap>? onSwap;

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
                onSwap: onSwap,
                tiers: tiers,
                editTiers: onTiersChanged != null,
              );
              if (v == null) return;
              final changed = onTiersChanged;
              if (changed != null && !listEquals(v.tiers, tiers)) {
                changed(v.cents, v.tiers);
              } else {
                onChanged(v.cents);
              }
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

/// O que o painel de preço devolve: o preço de uma unidade e os preços por
/// quantidade.
typedef PriceInput = ({int cents, List<PriceTier> tiers});

/// Painel para digitar o preço com números grandes. Com [editTiers], também
/// o preço por quantidade do atacarejo ("a partir de 3, R$ 3,49 cada").
Future<PriceInput?> showPriceDialog(
  BuildContext context, {
  required String name,
  required int cents,
  ValueChanged<SizeSwap>? onSwap,
  List<PriceTier> tiers = const [],
  bool editTiers = false,
}) => showSpendleDialog<PriceInput>(
  context,
  width: 360,
  builder: (_) => _PriceForm(
    name: name,
    cents: cents,
    onSwap: onSwap,
    tiers: tiers,
    editTiers: editTiers,
  ),
);

class _PriceForm extends StatefulWidget {
  const _PriceForm({
    required this.name,
    required this.cents,
    this.onSwap,
    this.tiers = const [],
    this.editTiers = false,
  });

  final String name;
  final int cents;
  final ValueChanged<SizeSwap>? onSwap;
  final List<PriceTier> tiers;
  final bool editTiers;

  @override
  State<_PriceForm> createState() => _PriceFormState();
}

class _PriceFormState extends State<_PriceForm> {
  late final _price = TextEditingController(text: formatCents(widget.cents));
  late var _tiers = widget.tiers;
  // A faixa nova sendo digitada: "a partir de [3] un, [R$ 3,49] cada".
  var _adding = false;
  final _tierQty = TextEditingController();
  final _tierPrice = TextEditingController();

  @override
  void dispose() {
    _price.dispose();
    _tierQty.dispose();
    _tierPrice.dispose();
    super.dispose();
  }

  /// Junta a faixa digitada (se tiver) às que já existem.
  List<PriceTier> _finalTiers() {
    final qty = int.tryParse(_tierQty.text.trim()) ?? 0;
    final cents = parseCents(_tierPrice.text);
    return cleanPriceTiers([
      ..._tiers,
      if (_adding && qty > 1 && cents > 0)
        PriceTier(minQuantity: qty, unitCents: cents),
    ], normalCents: parseCents(_price.text));
  }

  void _ok() =>
      Navigator.of(context)
          .pop((cents: parseCents(_price.text), tiers: _finalTiers()));

  Future<void> _compare() async {
    final swap = await showSizeComparison(
      context,
      name: widget.name,
      cents: parseCents(_price.text),
    );
    if (swap == null || !mounted) return;
    widget.onSwap?.call(swap);
    Navigator.of(context).pop();
  }

  /// Preço por quantidade: as faixas, cada uma com um X para tirar, e o
  /// botão que abre a linha para digitar uma nova.
  List<Widget> _tierSection(SpendleColors c) => [
    for (final t in _tiers)
      Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Row(
          key: ValueKey('tier-${t.minQuantity}'),
          children: [
            Expanded(
              child: Text(
                tr('A partir de {0}: {1} cada', [
                  t.minQuantity,
                  formatCents(t.unitCents),
                ]),
                style: TextStyle(color: c.text, fontWeight: FontWeight.w600),
              ),
            ),
            GhostIconButton(
              icon: SpendleIcons.x,
              tooltip: tr('Tirar preço por quantidade'),
              onPressed: () => setState(
                () => _tiers = [
                  for (final o in _tiers)
                    if (o != t) o,
                ],
              ),
            ),
          ],
        ),
      ),
    if (_adding)
      Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Row(
          children: [
            Text(tr('A partir de'), style: TextStyle(color: c.text)),
            const SizedBox(width: 6),
            SizedBox(
              width: 56,
              child: TextField(
                key: const ValueKey('tier-qty'),
                controller: _tierQty,
                autofocus: true,
                textAlign: TextAlign.center,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  isDense: true,
                  hintText: '3',
                  filled: true,
                  fillColor: c.fieldFill,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: c.fieldBorder),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            Text(tr('un.'), style: TextStyle(color: c.text)),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                key: const ValueKey('tier-price'),
                controller: _tierPrice,
                textAlign: TextAlign.center,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [MoneyInputFormatter()],
                onSubmitted: (_) => _ok(),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: tr('cada'),
                  filled: true,
                  fillColor: c.fieldFill,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: c.fieldBorder),
                  ),
                ),
              ),
            ),
          ],
        ),
      )
    else
      Padding(
        padding: const EdgeInsets.only(top: 10),
        child: OutlinedButton.icon(
          key: const ValueKey('add-tier'),
          style: OutlinedButton.styleFrom(
            foregroundColor: c.text,
            side: BorderSide(color: c.fieldBorder),
            shape: const StadiumBorder(),
            padding: const EdgeInsets.symmetric(vertical: 12),
          ),
          icon: const Icon(Icons.inventory_2_outlined, size: 18),
          label: Text(tr('Preço por quantidade')),
          onPressed: () => setState(() => _adding = true),
        ),
      ),
  ];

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
          onChanged: (_) => setState(() {}),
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
        // Preço por kg ou litro, quando o nome traz o tamanho ("990g").
        if (unitPriceText(widget.name, parseCents(_price.text))
            case final perUnit?)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              perUnit,
              key: const ValueKey('price-per-unit'),
              textAlign: TextAlign.center,
              style: TextStyle(color: c.text.withValues(alpha: 0.7)),
            ),
          ),
        if (widget.onSwap != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: OutlinedButton.icon(
              key: const ValueKey('compare-sizes-button'),
              style: OutlinedButton.styleFrom(
                foregroundColor: c.text,
                side: BorderSide(color: c.fieldBorder),
                shape: const StadiumBorder(),
                padding: const EdgeInsets.symmetric(vertical: 12),
              ),
              icon: const Icon(Icons.balance_outlined, size: 18),
              label: Text(tr('Comparar com outro tamanho')),
              onPressed: _compare,
            ),
          ),
        // Foto da etiqueta da prateleira: o preço vem sozinho.
        if (hasPriceTagReader)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: PriceTagButton(
              onRead: (tag) {
                setState(() {
                  if (tag.priceCents != null) {
                    _price.text = formatCents(tag.priceCents!);
                  }
                  if (widget.editTiers && tag.tiers.isNotEmpty) {
                    _tiers = tag.tiers;
                    _adding = false;
                  }
                });
              },
            ),
          ),
        if (widget.editTiers) ..._tierSection(c),
        DialogActions(onOk: _ok, okLabel: tr('Salvar')),
      ],
    );
  }
}

/// "📷 Ler etiqueta": tira a foto da etiqueta de preço e entrega o que leu.
class PriceTagButton extends StatelessWidget {
  const PriceTagButton({super.key, required this.onRead});

  final ValueChanged<PriceTag> onRead;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return OutlinedButton.icon(
      key: const ValueKey('price-tag-button'),
      style: OutlinedButton.styleFrom(
        foregroundColor: c.text,
        side: BorderSide(color: c.fieldBorder),
        shape: const StadiumBorder(),
        padding: const EdgeInsets.symmetric(vertical: 12),
      ),
      icon: const Icon(Icons.photo_camera_outlined, size: 18),
      label: Text(tr('Ler etiqueta')),
      onPressed: () async {
        final tag = await scanPriceTag(context);
        if (tag != null) onRead(tag);
      },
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
      tooltip: tr('{0} {1} desde a última vez neste mercado ({2} → {3})', [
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

/// Selo do preço por quantidade no item: "+2: R$ 3,49" quando faltam 2 para
/// a faixa (o toque já leva a quantidade até ela), ou "R$ 3,49 cada" em
/// verde quando a faixa já vale.
class TierChip extends StatelessWidget {
  const TierChip({super.key, required this.item, this.onReach});

  final ShoppingItem item;

  /// Leva a quantidade do item até a próxima faixa.
  final ValueChanged<int>? onReach;

  @override
  Widget build(BuildContext context) {
    final next = item.nextTier;
    if (!item.tierApplied && next == null) return const SizedBox.shrink();
    final applied = next == null;
    final color = applied ? SpendleColors.ok : SpendleColors.of(context).text;
    final missing = applied ? 0 : next.minQuantity - item.quantity;
    return _Tap(
      key: const ValueKey('tier-chip'),
      onTap: applied || onReach == null
          ? null
          : () => onReach!(next.minQuantity),
      tooltip: applied
          ? tr('Preço por quantidade: {0} cada (normal {1})', [
              formatCents(item.unitCents),
              formatCents(item.priceCents),
            ])
          : tr('Leve mais {0} e pague {1} cada', [
              missing,
              formatCents(next.unitCents),
            ]),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          applied
              ? tr('{0} cada', [formatCents(item.unitCents)])
              : tr('+{0}: {1}', [missing, formatCents(next.unitCents)]),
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
  const _Tap({
    super.key,
    required this.child,
    required this.tooltip,
    this.onTap,
  });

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
      ? tr('{0} em 1 item já comprado antes', [base])
      : tr('{0} em {1} itens já comprados antes', [base, s.items]);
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

/// "terça-feira · −12% no Assaí".
String _deal(String day, DayDeal deal, List<Market> markets) => [
  day,
  deal.marketId == null
      ? '−${formatPct(deal.percentBelow)}'
      : tr('−{0} no {1}', [
          formatPct(deal.percentBelow),
          _marketName(markets, deal.marketId),
        ]),
].join(' · ');

/// Painel de preços de um produto: este mês em cada mercado, o histórico e
/// a previsão de quando costuma ficar mais barato.
Future<void> showProductPrices(
  BuildContext context, {
  required ShoppingItem item,
  required List<ShoppingItem> all,
  required List<Market> markets,
  PriceChange? change,
}) => showSpendleDialog<void>(
  context,
  width: 440,
  builder: (context) =>
      _ProductPrices(item: item, all: all, markets: markets, change: change),
);

class _ProductPrices extends StatelessWidget {
  const _ProductPrices({
    required this.item,
    required this.all,
    required this.markets,
    this.change,
  });

  final ShoppingItem item;
  final List<ShoppingItem> all;
  final List<Market> markets;

  /// A comparação já feita na lista (com o preço guardado do produto
  /// quando a lista não tem outra compra dele).
  final PriceChange? change;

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
          day: item.boughtOn,
        ),
    ]..sort((a, b) => a.compareTo(b));
    final f = forecastPrice(withNow, item.month);
    final change = this.change ?? changeInThisMarket(all, item);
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
                ? tr('Mesmo preço da última vez neste mercado ({0}).', [
                    formatCents(change.beforeCents),
                  ])
                : tr('{0} {1} desde a última vez neste mercado: {2} → {3}.', [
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
      // Previsão: só o que já dá para dizer (menos, porém melhor).
      if (f != null && !f.empty) ...[
        _section(c, tr('Previsão')),
        if (f.cheapestMonth != null)
          _line(
            c,
            tr('Mês mais barato'),
            monthOfYearName(f.cheapestMonth!),
            color: SpendleColors.ok,
            bold: true,
          ),
        if (f.weekday case final w?)
          _line(
            c,
            tr('Dia mais barato'),
            _deal(weekdayName(w.key), w, markets),
            color: SpendleColors.ok,
            bold: true,
          ),
        if (f.monthPart case final m?)
          _line(
            c,
            tr('Parte do mês mais barata'),
            _deal(monthPartName(m.key), m, markets),
            color: SpendleColors.ok,
            bold: true,
          ),
        if (f.cheapestMarketId != null)
          _line(
            c,
            tr('Mercado mais barato'),
            _marketName(markets, f.cheapestMarketId),
          ),
        if (f.trendPercentPerMonth case final t? when t.abs() >= 0.1)
          _line(
            c,
            tr('Tendência'),
            t > 0
                ? tr('▲ {0} por mês', [formatPct(t)])
                : tr('▼ {0} por mês', [formatPct(t)]),
            color: t > 0 ? SpendleColors.danger : SpendleColors.ok,
          ),
        if (f.weak)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              tr('Palpite: só {0} preços até agora.', [f.points]),
              style: TextStyle(color: c.muted, fontSize: 12),
            ),
          ),
      ],
      if (withNow.isNotEmpty) ...[
        _section(c, tr('Histórico')),
        for (final p in withNow.reversed.take(12))
          _line(
            c,
            '${p.day == null ? p.month.longLabel() : DateFormat('EEE, d MMM yyyy', currentIntlLocale).format(p.day!)} · ${_marketName(markets, p.marketId)}',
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
    // Só as idas que dá para comparar com a anterior.
    final trips = pastTrips(all)
        .where((t) => t.savings != null)
        .take(6)
        .toList();

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DialogLabel(tr('Comparar mercados'), size: 18),
        _section(c, tr('Os mesmos produtos em outros mercados')),
        if (compared.isEmpty)
          Text(
            tr('Copie a lista e anote os preços de lá.'),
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
        if (now != null || trips.isNotEmpty) ...[
          _section(c, tr('Cada ida, contra a vez anterior')),
          if (now != null) _signedLine(c, tr('Agora'), now, bold: true),
          for (final t in trips)
            _signedLine(
              c,
              '${t.month.longLabel()} · ${_marketName(markets, t.marketId)}',
              t.savings!,
            ),
        ],
        _closeButton(context),
      ],
    );
  }
}

/// "−2,6%" em verde (economizou) ou "+3,1%" em vermelho (gastou a mais).
Widget _signedLine(
  SpendleColors c,
  String label,
  TripSavings s, {
  bool bold = false,
}) => _line(
  c,
  label,
  s.savedCents == 0
      ? tr('mesmo preço')
      : '${s.savedCents > 0 ? '−' : '+'}${formatPct(s.percent)}',
  color: s.savedCents > 0
      ? SpendleColors.ok
      : s.savedCents < 0
      ? SpendleColors.danger
      : c.muted,
  bold: bold,
);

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
          tr('{0} itens, sem os preços.', [widget.count]),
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
