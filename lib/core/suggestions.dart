/// Sugestões do Spendle: ideias curtas para guardar ou gastar melhor, feitas
/// só com os dados do próprio usuário, no aparelho (nada vai para fora).
///
/// São só sugestões: cada uma diz de onde vem o número ("why"), e a pessoa
/// escolhe quantas quer ver ([SuggestionLevel]), dispensa uma ou cala um
/// tipo inteiro. É uma função pura, testável, sem acesso ao banco.
library;

import '../data/models/models.dart';
import 'i18n.dart';
import 'money.dart';
import 'month_summary.dart';
import 'year_month.dart';

/// Quantas sugestões aparecem. O padrão é [light].
enum SuggestionLevel {
  off('off', 'Desligadas', 'Nenhuma sugestão aparece.'),
  light('light', 'Leve', 'Só o que mais chama a atenção, no máximo 2.'),
  normal('normal', 'Normal', 'Até 4 sugestões, com avisos um pouco mais cedo.'),
  frequent(
    'frequent',
    'Mais frequente',
    'Todas as sugestões, mesmo as pequenas.',
  );

  const SuggestionLevel(this.code, this.label, this.description);

  final String code;
  final String label;
  final String description;

  static const SuggestionLevel standard = light;

  static SuggestionLevel fromCode(String? code) =>
      values.where((l) => l.code == code).firstOrNull ?? standard;

  /// Força mínima para aparecer neste nível.
  SuggestionStrength get minStrength => switch (this) {
    off || light => SuggestionStrength.strong,
    normal => SuggestionStrength.medium,
    frequent => SuggestionStrength.weak,
  };

  int get maxCount => switch (this) {
    off => 0,
    light => 2,
    normal => 4,
    frequent => 8,
  };
}

/// Quanto a sugestão chama a atenção. Níveis mais leves só mostram as fortes.
enum SuggestionStrength { weak, medium, strong }

/// Tipos de sugestão. Cada tipo pode ser silenciado nos Ajustes.
enum SuggestionKind {
  emergency('emergency', 'Reserva de emergência'),
  delivery('delivery', 'Delivery e fast food'),
  smallSpends('small', 'Gastos pequenos'),
  rising('rising', 'Gastos que subiram'),
  subscriptions('subscriptions', 'Assinaturas');

  const SuggestionKind(this.code, this.label);

  final String code;
  final String label;

  static SuggestionKind? fromCode(String code) =>
      values.where((k) => k.code == code).firstOrNull;
}

class Suggestion {
  const Suggestion({
    required this.kind,
    required this.id,
    required this.title,
    required this.why,
    required this.strength,
  });

  final SuggestionKind kind;

  /// Chave para "Dispensar": muda quando o mês ou o assunto mudam, então uma
  /// sugestão dispensada pode voltar no mês seguinte.
  final String id;
  final String title;

  /// De onde vem a sugestão, com os números.
  final String why;
  final SuggestionStrength strength;
}

/// Tudo de que as sugestões precisam. [summaryFor] é o mesmo cálculo da
/// tela inicial (resumo pessoal de um mês).
class SuggestionInput {
  const SuggestionInput({
    required this.month,
    required this.today,
    required this.summaryFor,
    this.emergencySavedCents,
  });

  final YearMonth month;
  final DateTime today;
  final MonthSummary Function(YearMonth month) summaryFor;

  /// Quanto já está guardado para emergência (null = o Spendle não sabe).
  final int? emergencySavedCents;
}

/// Texto que acompanha toda lista de sugestões.
String suggestionsDisclaimer() => tr(
  'São só sugestões, calculadas neste aparelho com os seus próprios dados. '
  'Quem decide é você.',
);

String _pct(num value) => '${value.round()}%';

// ---------------------------------------------------------------------------
// Palavras dos nomes
// ---------------------------------------------------------------------------

/// Nomes de delivery e de redes de fast food, já normalizados (sem acento,
/// minúsculos). Um nome conta quando tem uma dessas palavras inteiras.
const _deliveryWords = [
  'ifood',
  'i food',
  'rappi',
  'uber eats',
  'ubereats',
  '99food',
  '99 food',
  'aiqfome',
  'ze delivery',
  'delivery',
  'mcdonalds',
  'mcdonald s',
  'mc donalds',
  'mcdonald',
  'mc donald',
  'burger king',
  'bk',
  'subway',
  'habibs',
  'habib s',
  'giraffas',
  'kfc',
  'popeyes',
  'bobs',
  'bob s',
  'pizza hut',
  'dominos',
  'domino s',
  'spoleto',
  'china in box',
  'jeronimo',
  'lanche',
  'lanches',
  'lanchonete',
  'hamburguer',
  'hamburgueria',
  'burger',
  'pizza',
  'pizzaria',
  'esfiha',
  'esfirra',
  'hot dog',
  'cachorro quente',
  'fast food',
];

/// Serviços de assinatura mais comuns.
const _subscriptionWords = [
  'netflix',
  'spotify',
  'disney',
  'hbo',
  'prime video',
  'amazon prime',
  'globoplay',
  'youtube premium',
  'youtube music',
  'deezer',
  'apple music',
  'apple tv',
  'icloud',
  'paramount',
  'star plus',
  'crunchyroll',
  'chatgpt',
  'xbox game pass',
  'game pass',
  'playstation plus',
  'ps plus',
  'tidal',
  'audible',
  'kindle unlimited',
  'canva',
  'google one',
];

bool _hasWord(String normalized, List<String> words) {
  final padded = ' $normalized ';
  return words.any((w) => padded.contains(' $w '));
}

bool isDeliveryName(String name) =>
    _hasWord(normalizeProductName(name), _deliveryWords);

bool isSubscriptionName(String name) =>
    _hasWord(normalizeProductName(name), _subscriptionWords);

/// Nome sem números, para juntar "Uber 12/03" e "Uber" no mesmo grupo.
String _groupKey(String name) =>
    normalizeProductName(name)
        .replaceAll(RegExp(r'[0-9]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

/// Gastos do dia a dia de um mês: avulsos e gastos de vale, como
/// (nome do grupo, nome para mostrar, valor).
List<(String, String, int)> _dayToDay(MonthSummary s) => [
  for (final o in s.oneOffs)
    if (o.amountCents > 0) (_groupKey(o.name), o.name.trim(), o.amountCents),
  // Nos vales o tipo (Mercado, Restaurante...) agrupa melhor que o nome.
  for (final v in s.voucherExpenses)
    if (v.amountCents > 0)
      ('vale:${normalizeProductName(v.category)}', v.category, v.amountCents),
];

/// Gastos de delivery de um mês: (quantidade, total).
(int, int) _deliveryOf(MonthSummary s) {
  var count = 0;
  var total = 0;
  for (final o in s.oneOffs) {
    if (o.amountCents > 0 && isDeliveryName(o.name)) {
      count++;
      total += o.amountCents;
    }
  }
  for (final v in s.voucherExpenses) {
    if (v.amountCents > 0 && isDeliveryName(v.name)) {
      count++;
      total += v.amountCents;
    }
  }
  return (count, total);
}

int _avg(List<int> values) =>
    values.isEmpty ? 0 : values.reduce((a, b) => a + b) ~/ values.length;

// ---------------------------------------------------------------------------
// Regras
// ---------------------------------------------------------------------------

/// Todas as sugestões possíveis do mês, da mais forte para a mais fraca, sem
/// olhar o nível escolhido. Use [pickSuggestions] para filtrar.
List<Suggestion> buildSuggestions(SuggestionInput input) {
  final out = <Suggestion>[];
  final month = input.month;
  final now = input.summaryFor(month);
  final past = [
    for (var i = 1; i <= 3; i++) input.summaryFor(month.addMonths(-i)),
  ];
  final income = now.income;
  final key = month.toKey();

  // 1. Reserva de emergência ------------------------------------------------
  // Regra prática comum: guardar de 3 a 6 meses das despesas fixas.
  int fixedOf(MonthSummary s) =>
      s.expenses
          .where((e) => !e.isInstallment)
          .fold<int>(0, (t, e) => t + e.amountCents) +
      s.financingTotal +
      s.householdShare;
  final fixedMonths = [
    for (final s in [now, ...past]) fixedOf(s),
  ].where((v) => v > 0).toList();
  final fixed = _avg(fixedMonths);
  if (fixed > 0 && income > 0) {
    final low = fixed * 3;
    final high = fixed * 6;
    final saved = input.emergencySavedCents;
    final monthly = [
      income ~/ 10,
      if (now.balance > 0) now.balance,
    ].reduce((a, b) => a < b ? a : b);
    final parts = <String>[
      tr(
        'Uma regra prática comum é ter de 3 a 6 meses das suas despesas fixas '
        'guardados. As suas dão cerca de {0} por mês.',
        [formatCents(fixed)],
      ),
    ];
    if (saved != null && saved > 0) {
      parts.add(
        tr('Você já tem {0} guardados para isso ({1} meses).', [
          formatCents(saved),
          (saved / fixed).toStringAsFixed(1).replaceAll('.', ','),
        ]),
      );
    }
    final missing = low - (saved ?? 0);
    if (missing > 0 && monthly > 0) {
      final months = (missing / monthly).ceil();
      parts.add(
        tr(
          'Guardando {0} por mês, você junta o mínimo de 3 meses em {1} {2}.',
          [formatCents(monthly), months, months == 1 ? tr('mês') : tr('meses')],
        ),
      );
    }
    final done = saved != null && saved >= low;
    out.add(
      Suggestion(
        kind: SuggestionKind.emergency,
        id: 'emergency:$key',
        title: done
            ? tr('Sua reserva de emergência já cobre 3 meses')
            : tr('Reserva de emergência: de {0} a {1}', [
                formatCents(low),
                formatCents(high),
              ]),
        why: parts.join(' '),
        strength: done
            ? SuggestionStrength.weak
            : (saved != null && saved > 0
                  ? SuggestionStrength.medium
                  : SuggestionStrength.strong),
      ),
    );
  }

  // 2. Delivery e fast food --------------------------------------------------
  final (dCount, dTotal) = _deliveryOf(now);
  if (dTotal > 0) {
    final dayToDayTotal = now.oneOffTotal + now.voucherExpensesTotal;
    final share = dayToDayTotal > 0 ? dTotal * 100 / dayToDayTotal : 0.0;
    final pastAvg = _avg(
      [for (final s in past) _deliveryOf(s).$2].where((v) => v > 0).toList(),
    );
    final rise = pastAvg > 0 ? (dTotal - pastAvg) * 100 / pastAvg : 0.0;
    final ofIncome = income > 0 ? dTotal * 100 / income : 0.0;
    final strength = (ofIncome >= 10 || (rise >= 30 && share >= 20))
        ? SuggestionStrength.strong
        : (share >= 25 || rise >= 20 || ofIncome >= 5)
        ? SuggestionStrength.medium
        : dCount >= 3
        ? SuggestionStrength.weak
        : null;
    if (strength != null) {
      final parts = <String>[
        tr('{0} {1}, {2} dos seus gastos avulsos e de vale.', [
          dCount,
          dCount == 1 ? tr('pedido') : tr('pedidos'),
          _pct(share),
        ]),
        if (rise >= 100)
          tr('É mais que o dobro da média dos últimos meses ({0}).', [
            formatCents(pastAvg),
          ])
        else if (rise >= 20)
          tr('Está {0} acima da média dos últimos meses ({1}).', [
            _pct(rise),
            formatCents(pastAvg),
          ]),
        tr(
          'Trocar alguns pedidos por comida feita em casa pode deixar uns {0} livres no mês.',
          [formatCents(dTotal ~/ 3)],
        ),
      ];
      out.add(
        Suggestion(
          kind: SuggestionKind.delivery,
          id: 'delivery:$key',
          title: tr('Delivery e fast food: {0} este mês', [
            formatCents(dTotal),
          ]),
          why: parts.join(' '),
          strength: strength,
        ),
      );
    }
  }

  // 3. Gastos pequenos que se somam -----------------------------------------
  // "Pequeno" é 1% da renda, entre 15 e 50 (na moeda escolhida); sem renda, 30.
  final small = income > 0 ? (income ~/ 100).clamp(1500, 5000) : 3000;
  final smallOnes = [
    for (final o in now.oneOffs)
      if (o.amountCents > 0 &&
          o.amountCents <= small &&
          !isDeliveryName(o.name))
        o.amountCents,
  ];
  if (smallOnes.length >= 8) {
    final sum = smallOnes.fold<int>(0, (a, b) => a + b);
    final ofIncome = income > 0 ? sum * 100 / income : 0.0;
    final strength = (smallOnes.length >= 20 && ofIncome >= 8)
        ? SuggestionStrength.strong
        : (smallOnes.length >= 12 && ofIncome >= 5)
        ? SuggestionStrength.medium
        : SuggestionStrength.weak;
    out.add(
      Suggestion(
        kind: SuggestionKind.smallSpends,
        id: 'small:$key',
        title: tr('{0} gastos pequenos somaram {1}', [
          smallOnes.length,
          formatCents(sum),
        ]),
        why: [
          tr('Cada um foi de até {0}, mas juntos pesam no mês.', [
            formatCents(small),
          ]),
          if (income > 0) tr('São {0} da sua renda.', [_pct(ofIncome)]),
          tr('Vale olhar se algum deles pode ficar de fora no mês que vem.'),
        ].join(' '),
        strength: strength,
      ),
    );
  }

  // 4. Gasto que subiu -----------------------------------------------------
  Map<String, (String, int)> groups(MonthSummary s) {
    final out = <String, (String, int)>{};
    for (final (k, name, v) in _dayToDay(s)) {
      if (k.isEmpty || k == 'vale:' || isDeliveryName(name)) continue;
      final prev = out[k];
      out[k] = (prev?.$1 ?? name, (prev?.$2 ?? 0) + v);
    }
    return out;
  }

  final nowGroups = groups(now);
  final pastGroups = [for (final s in past) groups(s)];
  final minDiff = income > 0 ? income * 2 ~/ 100 : 5000;
  final rising = <(String, String, int, int, double)>[];
  for (final MapEntry(key: k, value: (name, total)) in nowGroups.entries) {
    final before = [
      for (final g in pastGroups)
        if (g[k] != null) g[k]!.$2,
    ];
    // Só conta como "subindo" o que já aparecia em pelo menos 2 meses.
    if (before.length < 2) continue;
    final avg = _avg(before);
    if (avg <= 0) continue;
    final diff = total - avg;
    final pct = diff * 100 / avg;
    if (pct >= 20 && diff >= minDiff) rising.add((k, name, total, avg, pct));
  }
  rising.sort((a, b) => (b.$3 - b.$4).compareTo(a.$3 - a.$4));
  for (final (k, name, total, avg, pct) in rising.take(2)) {
    final diff = total - avg;
    final strength = (pct >= 50 && income > 0 && diff * 100 / income >= 5)
        ? SuggestionStrength.strong
        : pct >= 30
        ? SuggestionStrength.medium
        : SuggestionStrength.weak;
    out.add(
      Suggestion(
        kind: SuggestionKind.rising,
        id: 'rising:$k:$key',
        title: tr('{0} subiu {1} este mês', [name, _pct(pct)]),
        why: tr(
          'Foram {0}. Nos meses anteriores a média era {1}. Se foi algo '
          'pontual, tudo bem; se virou rotina, vale acompanhar.',
          [formatCents(total), formatCents(avg)],
        ),
        strength: strength,
      ),
    );
  }

  // 5. Assinaturas ------------------------------------------------------------
  final subs = now.expenses
      .where((e) => !e.isInstallment && isSubscriptionName(e.name))
      .toList();
  if (subs.length >= 2) {
    final total = subs.fold<int>(0, (t, e) => t + e.amountCents);
    final ofIncome = income > 0 ? total * 100 / income : 0.0;
    out.add(
      Suggestion(
        kind: SuggestionKind.subscriptions,
        id: 'subscriptions:${subs.length}:$total',
        title: tr('{0} assinaturas somam {1} por mês', [
          subs.length,
          formatCents(total),
        ]),
        why: tr('{0}. Vale conferir se você ainda usa todas.', [
          subs.map((e) => e.name.trim()).take(4).join(', '),
        ]),
        strength: (subs.length >= 4 || ofIncome >= 5)
            ? SuggestionStrength.medium
            : SuggestionStrength.weak,
      ),
    );
  }

  // Mais fortes primeiro; no empate, a ordem das regras acima.
  final order = {for (var i = 0; i < out.length; i++) out[i]: i};
  out.sort(
    (a, b) => a.strength != b.strength
        ? b.strength.index.compareTo(a.strength.index)
        : order[a]!.compareTo(order[b]!),
  );
  return out;
}

/// Filtra pelo nível escolhido, tira os tipos silenciados e as dispensadas.
List<Suggestion> pickSuggestions(
  List<Suggestion> all,
  SuggestionLevel level, {
  Set<SuggestionKind> muted = const {},
  Set<String> dismissed = const {},
}) {
  if (level == SuggestionLevel.off) return const [];
  return all
      .where(
        (s) =>
            s.strength.index >= level.minStrength.index &&
            !muted.contains(s.kind) &&
            !dismissed.contains(s.id),
      )
      .take(level.maxCount)
      .toList();
}
