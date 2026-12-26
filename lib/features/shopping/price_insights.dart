/// Contas de preço da lista de compras: o histórico de cada produto, a
/// comparação entre mercados, a previsão de quando ele costuma ficar mais
/// barato e quanto a pessoa economizou (ou gastou a mais) em cada ida ao
/// mercado.
///
/// Tudo sai dos próprios itens da lista: cada item guarda o mês, o mercado, o
/// preço pago e o dia em que foi pego, então a lista de cada mês já é o
/// histórico. Funções puras,
/// sem Flutter, testadas em `test/price_insights_test.dart`.
library;

import '../../core/year_month.dart';
import '../../data/models/models.dart';
import '../scanner/product_code.dart';

/// Um preço anotado: em que mês (e dia, quando o item foi pego), em que
/// mercado e quanto.
class PricePoint {
  const PricePoint({
    required this.month,
    required this.marketId,
    required this.cents,
    this.day,
    this.earlierTrip = false,
  });

  final YearMonth month;
  final String? marketId;
  final int cents;

  /// Dia em que foi pego. null em itens sem check ou de antes da migração
  /// 0032.
  final DateTime? day;

  /// Já foi pago numa ida ao mercado que acabou (saiu da lista da vez no
  /// Paguei). Conta como "última vez" mesmo no mesmo mês.
  final bool earlierTrip;

  /// Ordem: mês e, dentro dele, o dia (sem dia vem antes).
  int compareTo(PricePoint o) {
    final m = month.compareTo(o.month);
    if (m != 0) return m;
    return (day?.day ?? 0).compareTo(o.day?.day ?? 0);
  }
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
        PricePoint(
          month: i.month,
          marketId: i.marketId,
          cents: i.priceCents,
          day: i.boughtOn,
          // Fora da lista e com check: comprado numa ida já paga. Sem check
          // foi só tirado da lista, e não conta como compra.
          earlierTrip: !i.inList && i.checked,
        ),
  ]..sort((a, b) => a.compareTo(b));
  return points;
}

/// Preço de [item] na última vez, em qualquer mercado: uma ida ao mercado já
/// paga neste mês (a mais recente) ou, se não houver, o mês anterior. Se no
/// mesmo mês anterior houver mais de um mercado, vale o do mesmo mercado do
/// item; senão, o mais barato daquele mês.
PricePoint? lastTimePrice(List<ShoppingItem> all, ShoppingItem item) {
  final before = priceHistory(all, item)
      .where(
        (p) =>
            p.month.isBefore(item.month) ||
            (p.month == item.month && p.earlierTrip),
      )
      .toList();
  if (before.isEmpty) return null;
  // Outra ida ao mercado neste mês: vale a mais recente.
  if (before.last.month == item.month) return before.last;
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

/// Comparação de [nowCents] com [beforeCents] (o último preço pago). null
/// sem um dos dois.
PriceChange? priceChangeFrom(int beforeCents, int nowCents) =>
    beforeCents > 0 && nowCents > 0
    ? PriceChange(beforeCents: beforeCents, nowCents: nowCents)
    : null;

/// Comparação pelo produto guardado ([Product]), quando a lista não tem
/// outra compra dele: o preço lido de novo no mesmo item troca o preço da
/// linha, e o anterior fica só no produto.
PriceChange? productPriceChange(Product? product, int nowCents) {
  if (product == null || nowCents <= 0) return null;
  final before = product.lastPriceCents == nowCents
      ? (product.prevPriceCents ?? 0)
      : product.lastPriceCents;
  return priceChangeFrom(before, nowCents);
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
    this.weekday,
    this.monthPart,
    this.datedPoints = 0,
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

  /// Dia da semana mais barato (1 = segunda ... 7 = domingo, como
  /// [DateTime.weekday]), quanto % abaixo dos outros dias e em que mercado
  /// ele rende mais. null sem preços em dias diferentes o bastante.
  final DayDeal? weekday;

  /// Parte do mês mais barata: 0 = dias 1 a 10, 1 = 11 a 20, 2 = 21 em
  /// diante.
  final DayDeal? monthPart;

  /// Quantos preços têm o dia em que foram pegos.
  final int datedPoints;

  /// Nada a prever ainda: sem época, dia, mercado nem tendência.
  bool get empty =>
      cheapestMonth == null &&
      weekday == null &&
      monthPart == null &&
      cheapestMarketId == null &&
      (trendPercentPerMonth == null || trendPercentPerMonth!.abs() < 0.1);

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
  // Época do ano só com um ano inteiro de preços: com menos, a alta ou a
  // queda do período se passa por época.
  final span = history.last.month.index - history.first.month.index;
  if (byMonth.length >= 2 && span >= 11) {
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

  final dated = [
    for (final p in history)
      if (p.day != null) p,
  ];

  return PriceForecast(
    weekday: cheapestDay(history, (d) => d.weekday),
    monthPart: cheapestDay(
      history,
      (d) => d.day <= 10
          ? 0
          : d.day <= 20
          ? 1
          : 2,
    ),
    datedPoints: dated.length,
    points: history.length,
    cheapestMonth: cheapest,
    priciestMonth: priciest,
    nextCheap: next,
    trendPercentPerMonth: trend,
    cheapestMarketId: cheapestMarket,
    averageCents: average,
  );
}

/// Um dia (da semana ou parte do mês) em que o produto sai mais barato.
class DayDeal {
  const DayDeal({
    required this.key,
    required this.percentBelow,
    required this.points,
    this.marketId,
  });

  /// O dia: [DateTime.weekday] ou a parte do mês (0, 1, 2).
  final int key;

  /// Quanto % abaixo da média dos outros dias.
  final double percentBelow;

  /// Quantos preços caíram nesse dia.
  final int points;

  /// Mercado em que esse dia rende mais (ex.: a terça da carne do Assaí).
  final String? marketId;
}

/// Acha o grupo de dias ([group] dá a chave de cada dia) mais barato.
///
/// Cada preço é comparado com a média dos preços do produto no mesmo mês e
/// nos meses vizinhos, em qualquer mercado: assim a inflação e a época do
/// ano não se misturam com o dia. Precisa de pelo menos 4 preços com dia,
/// em 2 grupos diferentes, e de uma diferença de 2% ou mais.
DayDeal? cheapestDay(List<PricePoint> history, int Function(DateTime) group) {
  final dated = [
    for (final p in history)
      if (p.day != null) p,
  ];
  if (dated.length < 4) return null;
  double ratio(PricePoint p) {
    final near = [
      for (final q in history)
        if ((q.month.index - p.month.index).abs() <= 1) q.cents,
    ];
    final avg = near.fold<int>(0, (s, c) => s + c) / near.length;
    return avg == 0 ? 1 : p.cents / avg;
  }

  final byKey = <int, List<(PricePoint, double)>>{};
  for (final p in dated) {
    (byKey[group(p.day!)] ??= []).add((p, ratio(p)));
  }
  if (byKey.length < 2) return null;
  double avgOf(Iterable<(PricePoint, double)> xs) =>
      xs.fold<double>(0, (s, x) => s + x.$2) / xs.length;
  final keys = byKey.keys.toList()
    ..sort((a, b) => avgOf(byKey[a]!).compareTo(avgOf(byKey[b]!)));
  final best = keys.first;
  final others = [for (final k in keys.skip(1)) ...byKey[k]!];
  final percent = (1 - avgOf(byKey[best]!) / avgOf(others)) * 100;
  if (percent < 2) return null;

  // Em que mercado esse dia é mais barato.
  final byMarket = <String, List<(PricePoint, double)>>{};
  for (final x in byKey[best]!) {
    if (x.$1.marketId != null) (byMarket[x.$1.marketId!] ??= []).add(x);
  }
  final market =
      (byMarket.keys.toList()..sort(
            (a, b) => avgOf(byMarket[a]!).compareTo(avgOf(byMarket[b]!)),
          ))
          .firstOrNull;

  return DayDeal(
    key: best,
    percentBelow: percent,
    points: byKey[best]!.length,
    marketId: market,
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
