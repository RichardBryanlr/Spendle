import 'package:flutter_test/flutter_test.dart';
import 'package:spendle/core/year_month.dart';
import 'package:spendle/data/models/models.dart';
import 'package:spendle/features/shopping/price_insights.dart';

const assai = Market(id: 'assai', name: 'Assaí');
const atacadao = Market(id: 'atacadao', name: 'Atacadão');
const sams = Market(id: 'sams', name: 'Sams');

var _n = 0;
ShoppingItem item(
  String name,
  int cents, {
  required YearMonth month,
  String market = 'assai',
  int qty = 1,
  bool checked = false,
  String? launched,
}) => ShoppingItem(
  id: 'i${_n++}',
  month: month,
  name: name,
  priceCents: cents,
  quantity: qty,
  checked: checked,
  marketId: market,
  launchedExpenseId: launched,
  hasLaunchedColumn: true,
);

void main() {
  const nov = YearMonth(2026, 11);
  const dez = YearMonth(2026, 12);

  test('compara com a última vez, mesmo com o nome escrito diferente', () {
    final antes = item('Arroz 5kg', 2500, month: nov);
    final agora = item('arroz  5KG', 2750, month: dez);
    final change = changeSinceLastTime([antes, agora], agora)!;
    expect(change.up, isTrue);
    expect(change.diffCents, 250);
    expect(change.percent, closeTo(10, 0.01));
  });

  test('sem compra anterior não há comparação', () {
    final agora = item('Café', 1800, month: dez);
    expect(changeSinceLastTime([agora], agora), isNull);
  });

  test('compara só com o mesmo mercado, mesmo que outro seja mais novo', () {
    final antes = item('Leite', 500, month: const YearMonth(2026, 10));
    final outro = item('Leite', 450, month: nov, market: 'sams');
    final agora = item('Leite', 520, month: dez);
    expect(lastTimePrice([antes, outro, agora], agora)!.cents, 500);
    expect(lastTimePrice([outro, agora], agora), isNull);
  });

  test('no mesmo mês anterior vale o preço do mesmo mercado', () {
    final a = item('Leite', 500, month: nov);
    final b = item('Leite', 450, month: nov, market: 'sams');
    final agora = item('Leite', 520, month: dez);
    expect(lastTimePrice([a, b, agora], agora)!.cents, 500);
  });

  test('compara mercados só nos produtos que os dois têm', () {
    final aqui = [
      item('Arroz', 2500, month: dez, qty: 2),
      item('Feijão', 900, month: dez),
      item('Sabão', 1200, month: dez),
    ];
    final todos = [
      ...aqui,
      item('Arroz', 2300, month: dez, market: 'atacadao'),
      item('Feijão', 1000, month: dez, market: 'atacadao'),
      item('Arroz', 2700, month: dez, market: 'sams'),
    ];
    final r = compareMarkets(todos, aqui, 'assai', [assai, atacadao, sams]);
    expect(r.map((m) => m.market.id), ['atacadao', 'sams']);
    // Atacadão: 2×23 + 10 = 56 contra 2×25 + 9 = 59 aqui.
    expect(r.first.items, 2);
    expect(r.first.hereCents, 5900);
    expect(r.first.thereCents, 5600);
    expect(r.first.percent, lessThan(0));
    expect(r.last.percent, closeTo(8, 0.01));
    expect(
      cheaperElsewhere(todos, aqui.first, [assai, atacadao, sams])!.market.id,
      'atacadao',
    );
  });

  test('economia da compra conta só o que foi pego e já tinha preço', () {
    final todos = [
      item('Arroz', 2500, month: nov),
      item('Feijão', 1000, month: nov),
    ];
    final pegos = [
      item('Arroz', 2300, month: dez, qty: 2, checked: true),
      item('Feijão', 1100, month: dez, checked: true),
      item('Novidade', 999, month: dez, checked: true),
    ];
    final s = tripSavings([...todos, ...pegos], pegos)!;
    expect(s.items, 2);
    expect(s.picked, 3);
    // Antes 2×25 + 10 = 60; agora 2×23 + 11 = 57: economizou 5%.
    expect(s.beforeCents, 6000);
    expect(s.nowCents, 5700);
    expect(s.percent, closeTo(5, 0.01));
  });

  test('cada ida ao mercado já paga tem a sua economia', () {
    final todos = [
      item('Arroz', 2500, month: nov, checked: true, launched: 'g1'),
      item('Arroz', 2750, month: dez, checked: true, launched: 'g2'),
      item('Feijão', 900, month: dez, checked: true, launched: 'g2'),
    ];
    final trips = pastTrips(todos);
    expect(trips.map((t) => t.expenseId), ['g2', 'g1']);
    expect(trips.first.savings!.percent, closeTo(-10, 0.01));
    expect(trips.last.savings, isNull);
  });

  test('previsão aponta o mês do ano mais barato e a tendência', () {
    final pontos = [
      for (final (y, m, c) in [
        (2025, 3, 2000),
        (2025, 6, 2200),
        (2025, 9, 2400),
        (2026, 3, 2100),
        (2026, 6, 2400),
        (2026, 9, 2600),
      ])
        PricePoint(month: YearMonth(y, m), marketId: 'assai', cents: c),
    ];
    final f = forecastPrice(pontos, const YearMonth(2026, 12))!;
    expect(f.cheapestMonth, 3);
    expect(f.priciestMonth, 9);
    expect(f.nextCheap, const YearMonth(2027, 3));
    expect(f.trendPercentPerMonth, greaterThan(0));
    expect(f.weak, isFalse);
  });

  test('mercado mais barato só conta os meses com dois mercados', () {
    // O Assaí tem preços de meses baratos, mas em dezembro é o mais caro.
    final pontos = [
      for (var m = 1; m <= 11; m++)
        PricePoint(month: YearMonth(2026, m), marketId: 'assai', cents: 2000),
      const PricePoint(month: dez, marketId: 'assai', cents: 2900),
      const PricePoint(month: dez, marketId: 'atacadao', cents: 2700),
    ];
    expect(forecastPrice(pontos, dez)!.cheapestMarketId, 'atacadao');
  });

  test('acha o dia da semana mais barato e o mercado dele', () {
    // Terça (dia da carne no Assaí) sai R$ 34,90; sábado, R$ 39,90.
    final pontos = [
      for (var m = 9; m <= 12; m++) ...[
        PricePoint(
          month: YearMonth(2026, m),
          marketId: 'assai',
          cents: 3490,
          day: DateTime(2026, m, 1).add(
            Duration(days: (DateTime.tuesday - DateTime(2026, m).weekday) % 7),
          ),
        ),
        PricePoint(
          month: YearMonth(2026, m),
          marketId: 'atacadao',
          cents: 3990,
          day: DateTime(2026, m, 1).add(
            Duration(
              days: (DateTime.saturday - DateTime(2026, m).weekday) % 7 + 14,
            ),
          ),
        ),
      ],
    ];
    final f = forecastPrice(pontos, dez)!;
    expect(f.weekday!.key, DateTime.tuesday);
    expect(f.weekday!.marketId, 'assai');
    expect(f.weekday!.percentBelow, closeTo(12.5, 0.5));
    // As terças caem no começo do mês e os sábados depois do dia 14.
    expect(f.monthPart!.key, 0);
    expect(f.datedPoints, 8);
    // Só 4 meses de preços: ainda não diz o mês mais barato do ano.
    expect(f.cheapestMonth, isNull);
  });

  test('sem dias diferentes o bastante não inventa dia mais barato', () {
    final pontos = [
      for (var m = 9; m <= 11; m++)
        PricePoint(
          month: YearMonth(2026, m),
          marketId: 'assai',
          cents: 3000 + m,
          day: DateTime(2026, m, 3),
        ),
    ];
    final f = forecastPrice(pontos, dez)!;
    expect(f.weekday, isNull);
    expect(f.monthPart, isNull);
    expect(f.datedPoints, 3);
  });

  test('o dia da compra só vai ao banco quando ele tem a coluna', () {
    final novo = ShoppingItem(id: 'x', month: dez, name: 'Carne');
    final pego = novo.copyWith(checked: true, boughtOn: DateTime(2026, 12, 8));
    expect(pego.boughtOn, DateTime(2026, 12, 8));
    expect(pego.toMap().containsKey('bought_on'), isFalse);
    final doBanco = ShoppingItem.fromMap({
      ...pego.toMap(),
      'bought_on': '2026-12-08',
    });
    expect(doBanco.boughtOn, DateTime(2026, 12, 8));
    expect(doBanco.toMap()['bought_on'], '2026-12-08');
    final desmarcado = doBanco.copyWith(checked: false, clearBoughtOn: true);
    expect(desmarcado.boughtOn, isNull);
    expect(desmarcado.toMap().containsKey('bought_on'), isTrue);
    expect(desmarcado.toMap()['bought_on'], isNull);
  });

  test('com poucos preços a previsão avisa que é fraca', () {
    final f = forecastPrice([
      const PricePoint(month: YearMonth(2026, 12), marketId: 'a', cents: 100),
    ], const YearMonth(2026, 12))!;
    expect(f.weak, isTrue);
    expect(f.cheapestMonth, isNull);
  });

  test('copiar a lista leva os itens sem preço e sem repetir', () {
    final lista = [
      item('Arroz', 2500, month: dez, checked: true, launched: 'g'),
      item('Feijão', 900, month: dez, qty: 3),
    ];
    final todos = [...lista, item('arroz', 0, month: dez, market: 'sams')];
    var k = 0;
    final copia = copyListTo(todos, lista, sams, newId: () => 'novo${k++}');
    expect(copia, hasLength(1));
    final c = copia.single;
    expect(c.name, 'Feijão');
    expect(c.quantity, 3);
    expect(c.priceCents, 0);
    expect(c.checked, isFalse);
    expect(c.launchedExpenseId, isNull);
    expect(c.marketId, 'sams');
  });
}
