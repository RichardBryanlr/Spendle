/// Contas de preço da lista de compras: o histórico de cada produto, a
/// comparação entre mercados, a previsão de quando ele costuma ficar mais
/// barato e quanto a pessoa economizou (ou gastou a mais) em cada ida ao
/// mercado.
///
/// Tudo sai dos próprios itens da lista: cada item guarda o mês, o mercado e
/// o preço pago, então a lista de cada mês já é o histórico. Funções puras,
/// sem Flutter, testadas em `test/price_insights_test.dart`.
library;

import '../../core/year_month.dart';
import '../../data/models/models.dart';
import '../scanner/product_code.dart';

/// Um preço anotado: em que mês, em que mercado e quanto.
class PricePoint {
  const PricePoint({
    required this.month,
    required this.marketId,
    required this.cents,
  });

  final YearMonth month;
  final String? marketId;
  final int cents;
}

/// O mesmo produto: mesmo código de barras ou mesmo nome (sem acento,
/// maiúscula nem espaço a mais).
bool sameProduct(ShoppingItem a, ShoppingItem b) {
  if (sameBarcode(a.barcode, b.barcode)) return true;
  final ka = normalizeProductName(a.name);
  return ka.isNotEmpty && ka == normalizeProductName(b.name);
}

/// Todos os preços anotados de [item] (ele mesmo fora), do mais antigo para
/// o mais novo. Um preço por mês e mercado.
List<PricePoint> priceHistory(List<ShoppingItem> all, ShoppingItem item) {
  final points = [
    for (final i in all)
      if (i.id != item.id && i.priceCents > 0 && sameProduct(i, item))
        PricePoint(month: i.month, marketId: i.marketId, cents: i.priceCents),
  ]..sort((a, b) => a.month.compareTo(b.month));
  return points;
}

/// Preço de [item] na última vez antes do mês dele, em qualquer mercado. Se
/// no mesmo mês anterior houver mais de um mercado, vale o do mesmo mercado
/// do item; senão, o mais barato daquele mês.
PricePoint? lastTimePrice(List<ShoppingItem> all, ShoppingItem item) {
  final before = priceHistory(
    all,
    item,
  ).where((p) => p.month.isBefore(item.month)).toList();
  if (before.isEmpty) return null;
  final month = before.last.month;
  final same = before.where((p) => p.month == month).toList();
  return same.where((p) => p.marketId == item.marketId).firstOrNull ??
      (same..sort((a, b) => a.cents.compareTo(b.cents))).first;
}

/// Variação de preço: quanto e quantos % mudou.
class PriceChange {
  const PriceChange({required this.beforeCents, required this.nowCents});

  final int beforeCents;
  final int nowCents;

  int get diffCents => nowCents - beforeCents;

  /// Em %, com uma casa (positivo = mais caro).
  double get percent =>
      beforeCents == 0 ? 0 : (nowCents - beforeCents) * 100 / beforeCents;

  bool get up => diffCents > 0;
  bool get down => diffCents < 0;
}

/// Comparação do preço de [item] com a última vez. null quando ainda não há
/// preço ou nunca foi comprado antes.
PriceChange? changeSinceLastTime(List<ShoppingItem> all, ShoppingItem item) {
  if (item.priceCents <= 0) return null;
  final last = lastTimePrice(all, item);
  if (last == null) return null;
  return PriceChange(beforeCents: last.cents, nowCents: item.priceCents);
}

/// Como um mercado se sai contra o mercado aberto, nos mesmos produtos.
class MarketCompare {
  const MarketCompare({
    required this.market,
    required this.items,
    required this.hereCents,
    required this.thereCents,
  });

  final Market market;

  /// Quantos itens da lista têm preço nos dois mercados.
  final int items;

  /// Esses itens, com as quantidades da lista, no mercado aberto e neste.
  final int hereCents;
  final int thereCents;

  int get diffCents => thereCents - hereCents;

  /// Em % sobre o mercado aberto (negativo = este é mais barato).
  double get percent => hereCents == 0 ? 0 : diffCents * 100 / hereCents;
}

/// Preço de [item] na lista de [marketId] do mesmo mês.
ShoppingItem? sameItemIn(
  List<ShoppingItem> all,
  ShoppingItem item,
  String marketId,
) => all
    .where(
      (i) =>
          i.marketId == marketId &&
          i.month == item.month &&
          i.priceCents > 0 &&
          sameProduct(i, item),
    )
    .firstOrNull;

/// Os outros mercados, comparados com a lista aberta ([list], do mercado
/// [here]) só nos produtos que têm preço nos dois. Do mais barato para o
/// mais caro. Mercados sem nenhum produto em comum ficam de fora.
List<MarketCompare> compareMarkets(
  List<ShoppingItem> all,
  List<ShoppingItem> list,
  String here,
  List<Market> markets,
) {
  final out = <MarketCompare>[];
  for (final m in markets) {
    if (m.id == here) continue;
    var count = 0, mine = 0, theirs = 0;
    for (final item in list) {
      if (item.priceCents <= 0) continue;
      final other = sameItemIn(all, item, m.id);
      if (other == null) continue;
      count++;
      mine += item.priceCents * item.quantity;
      theirs += other.priceCents * item.quantity;
    }
    if (count > 0) {
      out.add(
        MarketCompare(
          market: m,
          items: count,
          hereCents: mine,
          thereCents: theirs,
        ),
      );
    }
  }
  out.sort((a, b) => a.percent.compareTo(b.percent));
  return out;
}

/// O mercado mais barato para [item] neste mês, quando outro mercado cobra
/// menos que o da lista aberta.
({Market market, int cents})? cheaperElsewhere(
  List<ShoppingItem> all,
  ShoppingItem item,
  List<Market> markets,
) {
  if (item.priceCents <= 0) return null;
  ({Market market, int cents})? best;
  for (final m in markets) {
    if (m.id == item.marketId) continue;
    final other = sameItemIn(all, item, m.id);
    if (other == null || other.priceCents >= item.priceCents) continue;
    if (best == null || other.priceCents < best.cents) {
      best = (market: m, cents: other.priceCents);
    }
  }
  return best;
}

/// Quanto uma ida ao mercado saiu mais barata ou mais cara que da última
/// vez, contando só o que foi pego e já tinha sido comprado antes.
class TripSavings {
  const TripSavings({
    required this.items,
    required this.picked,
    required this.beforeCents,
    required this.nowCents,
  });

  /// Itens pegos que dá para comparar (já tinham preço antes).
  final int items;

  /// Itens pegos no total.
  final int picked;

  /// Esses itens, com as mesmas quantidades, pelo preço da última vez e
  /// pelo de agora.
  final int beforeCents;
  final int nowCents;

  /// Positivo = economizou.
  int get savedCents => beforeCents - nowCents;

  /// Em % sobre a última vez (positivo = economizou).
  double get percent => beforeCents == 0 ? 0 : savedCents * 100 / beforeCents;
}

/// Economia da compra [picked] (os itens pegos de uma ida ao mercado).
/// null quando nenhum item pego tinha sido comprado antes.
TripSavings? tripSavings(List<ShoppingItem> all, List<ShoppingItem> picked) {
  var count = 0, before = 0, now = 0;
  for (final item in picked) {
    final change = changeSinceLastTime(all, item);
    if (change == null) continue;
    count++;
    before += change.beforeCents * item.quantity;
    now += change.nowCents * item.quantity;
  }
  if (count == 0) return null;
  return TripSavings(
    items: count,
    picked: picked.length,
    beforeCents: before,
    nowCents: now,
  );
}

/// Uma ida ao mercado já paga: os itens lançados juntos no mesmo gasto.
class Trip {
  const Trip({
    required this.expenseId,
    required this.month,
    required this.marketId,
    required this.items,
    this.savings,
  });

  final String expenseId;
  final YearMonth month;
  final String? marketId;
  final List<ShoppingItem> items;
  final TripSavings? savings;

  int get totalCents => items.fold(0, (s, i) => s + i.totalCents);
}

/// As idas ao mercado já pagas (itens com o mesmo gasto), da mais nova para
/// a mais antiga, com a economia de cada uma.
List<Trip> pastTrips(List<ShoppingItem> all) {
  final groups = <String, List<ShoppingItem>>{};
  for (final i in all) {
    final id = i.launchedExpenseId;
    if (id != null && i.checked) (groups[id] ??= []).add(i);
  }
  final trips = [
    for (final e in groups.entries)
      Trip(
        expenseId: e.key,
        month: e.value.first.month,
        marketId: e.value.first.marketId,
        items: e.value,
        savings: tripSavings(all, e.value),
      ),
  ]..sort((a, b) => b.month.compareTo(a.month));
  return trips;
}

/// Previsão de preço de um produto, pelo que já foi anotado.
class PriceForecast {
  const PriceForecast({
    required this.points,
    required this.cheapestMonth,
    required this.priciestMonth,
    required this.nextCheap,
    required this.trendPercentPerMonth,
    required this.cheapestMarketId,
    required this.averageCents,
  });

  /// Quantos preços entraram na conta.
  final int points;

  /// Mês do ano (1 a 12) em que costuma estar mais barato e mais caro. null
  /// quando só há preços de um mês do ano.
  final int? cheapestMonth;
  final int? priciestMonth;

  /// Próxima vez (a partir do mês de referência) que chega o mês mais
  /// barato.
  final YearMonth? nextCheap;

  /// Quanto o preço tem mudado por mês, em % (positivo = subindo). null com
  /// menos de dois meses diferentes.
  final double? trendPercentPerMonth;

  /// Mercado que costuma cobrar menos (pela média de cada um).
  final String? cheapestMarketId;

  final int averageCents;

  /// Com menos de um ano de preços a época do ano ainda é um palpite.
  bool get weak =>
      points < 4 || cheapestMonth == null || trendPercentPerMonth == null;
}

/// Monta a previsão de [history] (de [priceHistory], com o item atual se ele
/// tiver preço). null sem nenhum preço.
PriceForecast? forecastPrice(List<PricePoint> history, YearMonth today) {
  if (history.isEmpty) return null;
  final average = (history.fold<int>(0, (s, p) => s + p.cents) / history.length)
      .round();

  // Cada mês do ano pela média dos preços dele, comparada à média geral do
  // ano em que caiu (para a inflação não esconder a época barata).
  final yearAvg = <int, double>{};
  for (final y in {for (final p in history) p.month.year}) {
    final ps = history.where((p) => p.month.year == y);
    yearAvg[y] = ps.fold<int>(0, (s, p) => s + p.cents) / ps.length;
  }
  final byMonth = <int, List<double>>{};
  for (final p in history) {
    (byMonth[p.month.month] ??= []).add(p.cents / yearAvg[p.month.year]!);
  }
  int? cheapest, priciest;
  if (byMonth.length >= 2) {
    double avg(int m) =>
        byMonth[m]!.fold<double>(0, (s, v) => s + v) / byMonth[m]!.length;
    final months = byMonth.keys.toList()
      ..sort((a, b) => avg(a).compareTo(avg(b)));
    cheapest = months.first;
    priciest = months.last;
  }
  YearMonth? next;
  if (cheapest != null) {
    next = YearMonth(today.year, cheapest);
    if (next.isBefore(today)) next = YearMonth(today.year + 1, cheapest);
  }

  // Tendência: reta pelos preços ao longo dos meses (mínimos quadrados).
  double? trend;
  final firstIndex = history.first.month.year * 12 + history.first.month.month;
  final xs = [
    for (final p in history) (p.month.year * 12 + p.month.month - firstIndex),
  ];
  if (xs.toSet().length >= 2) {
    final n = history.length;
    final mx = xs.fold<int>(0, (s, x) => s + x) / n;
    final my = history.fold<int>(0, (s, p) => s + p.cents) / n;
    var num = 0.0, den = 0.0;
    for (var k = 0; k < n; k++) {
      num += (xs[k] - mx) * (history[k].cents - my);
      den += (xs[k] - mx) * (xs[k] - mx);
    }
    trend = den == 0 || my == 0 ? null : (num / den) * 100 / my;
  }

  // Mercado mais barato: só nos meses em que há preço de dois ou mais
  // mercados, cada um contra a média daquele mês (um mercado com preços de
  // meses baratos não ganha só por isso).
  final ratios = <String, List<double>>{};
  for (final month in {for (final p in history) p.month}) {
    final ps = [
      for (final p in history)
        if (p.month == month && p.marketId != null) p,
    ];
    if ({for (final p in ps) p.marketId}.length < 2) continue;
    final avg = ps.fold<int>(0, (s, p) => s + p.cents) / ps.length;
    for (final p in ps) {
      (ratios[p.marketId!] ??= []).add(p.cents / avg);
    }
  }
  String? cheapestMarket;
  if (ratios.length >= 2) {
    double avg(String m) =>
        ratios[m]!.fold<double>(0, (s, v) => s + v) / ratios[m]!.length;
    cheapestMarket =
        (ratios.keys.toList()..sort((a, b) => avg(a).compareTo(avg(b)))).first;
  }

  return PriceForecast(
    points: history.length,
    cheapestMonth: cheapest,
    priciestMonth: priciest,
    nextCheap: next,
    trendPercentPerMonth: trend,
    cheapestMarketId: cheapestMarket,
    averageCents: average,
  );
}

/// Itens de [list] que ainda não estão na lista de [market] (mesmo mês),
/// prontos para copiar: sem preço (cada mercado tem o seu), sem check e sem
/// marca de lançado. [newId] gera o id de cada cópia.
List<ShoppingItem> copyListTo(
  List<ShoppingItem> all,
  List<ShoppingItem> list,
  Market market, {
  required String Function() newId,
}) {
  final marketId = market.id;
  final out = <ShoppingItem>[];
  for (final item in list) {
    final already =
        all.any(
          (i) =>
              i.marketId == marketId &&
              i.month == item.month &&
              sameProduct(i, item),
        ) ||
        out.any((i) => sameProduct(i, item));
    if (already) continue;
    out.add(
      ShoppingItem(
        id: newId(),
        month: item.month,
        name: item.name,
        quantity: item.quantity,
        barcode: item.barcode,
        householdId: market.householdId,
        companyId: market.householdId == null ? market.companyId : null,
        marketId: marketId,
        hasLaunchedColumn: item.hasLaunchedColumn,
      ),
    );
  }
  return out;
}
