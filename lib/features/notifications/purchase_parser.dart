/// Lê o texto das notificações de compra dos apps de banco.
///
/// O Spendle não recebe o formato oficial de nenhum banco: os textos mudam
/// de tempos em tempos e cada banco escreve de um jeito ("Compra de R$ 52,90
/// APROVADA em PADARIA", "Compra aprovada no cartão final 1234 de R$ 52,90
/// em LOJA"...). Por isso a leitura é tolerante: procura o valor, as
/// parcelas, o final do cartão, débito ou crédito e o nome da loja, e recusa
/// tudo o que não for uma compra aprovada (Pix, transferência, estorno,
/// compra negada, fatura...).
library;

import '../../core/card_brands.dart';

/// App de banco cujas notificações o Spendle lê. [package] é o nome do app
/// no Android; [bank] é o nome do banco em [cardBrands], para achar o cartão.
class BankApp {
  const BankApp(this.package, this.bank);

  final String package;
  final String bank;
}

/// Apps de banco aceitos. Qualquer outro app é ignorado pelo serviço do
/// Android antes mesmo de o texto ser lido.
const bankApps = <BankApp>[
  BankApp('com.nu.production', 'Nubank'),
  BankApp('com.itau', 'Itaú'),
  BankApp('br.com.intermedium', 'Inter'),
  BankApp('com.c6bank.app', 'C6 Bank'),
  BankApp('com.santander.app', 'Santander'),
  BankApp('br.com.bb.android', 'Banco do Brasil'),
  BankApp('br.com.gabba.Caixa', 'Caixa'),
  BankApp('com.bradesco', 'Bradesco'),
  BankApp('br.com.bradesco.next', 'Next'),
  BankApp('com.picpay', 'PicPay'),
  BankApp('com.mercadopago.wallet', 'Mercado Pago'),
  BankApp('br.com.uol.ps.myaccount', 'PagBank'),
  BankApp('br.com.neon', 'Neon'),
];

/// Nomes no Android dos apps de [bankApps], para o serviço que lê as
/// notificações.
List<String> get bankPackages => [for (final b in bankApps) b.package];

BankApp? bankAppFor(String package) =>
    bankApps.where((b) => b.package == package).firstOrNull;

/// O que a notificação diz sobre o tipo da compra.
enum PurchaseKind {
  /// Não dá para saber se é avulso ou parcelado: o usuário marca.
  unknown,

  /// Gasto avulso (débito ou crédito à vista dito na notificação).
  oneOff,

  /// Parcelada, com o número de parcelas dito na notificação.
  installments,
}

/// Compra lida de uma notificação.
class ParsedPurchase {
  const ParsedPurchase({
    required this.bank,
    required this.name,
    required this.totalCents,
    required this.date,
    this.kind = PurchaseKind.unknown,
    this.installments,
    this.cardEnding,
    this.debit = false,
  });

  final String bank;

  /// Nome da loja, já arrumado ("Padaria Bom Pão"), ou "Compra no Nubank"
  /// se a notificação não disser a loja.
  final String name;

  /// Valor total da compra (todas as parcelas juntas).
  final int totalCents;
  final DateTime date;
  final PurchaseKind kind;

  /// Número de parcelas quando [kind] é [PurchaseKind.installments].
  final int? installments;

  /// Quatro últimos números do cartão, quando a notificação diz.
  final String? cardEnding;

  /// Compra no débito (não entra em fatura de cartão).
  final bool debit;
}

/// Texto sem acento e em minúsculas, para comparar palavras.
String plainText(String text) {
  const from = 'áàâãäéèêëíìîïóòôõöúùûüçñ';
  const to = 'aaaaaeeeeiiiiooooouuuucn';
  final buffer = StringBuffer();
  for (final ch in text.toLowerCase().split('')) {
    final i = from.indexOf(ch);
    buffer.write(i < 0 ? ch : to[i]);
  }
  return buffer.toString();
}

/// Palavras de notificações que não são compra aprovada.
const _notPurchase = [
  'pix',
  'transfer',
  'ted ',
  'estorn',
  'recusad',
  'negad',
  'nao aprovad',
  'nao foi aprovad',
  'nao autorizad',
  'bloquead',
  'cancelad',
  'reembols',
  'devolu',
  'voce recebeu',
  'recebid',
  'deposito',
  'boleto',
  'pagamento da fatura',
  'pagamento de fatura',
  'fatura fech',
  'fatura dispon',
  'fatura venc',
  'cashback',
  'tentativa',
  'saque',
];

/// Ofertas, lembretes e avisos de limite também falam de "compra" e trazem
/// um valor, mas não são compra feita.
const _notPurchaseOffer = [
  'lembrete',
  'que tal',
  'ganhe',
  'cupom',
  'desconto',
  'oferta',
  'promoc',
  'convite',
  'emprestimo',
  'pre-aprovad',
  'pre aprovad',
  'parcele',
  'parcelar',
  'em ate ',
  'antecip',
  'simul',
  'aumentou',
  'vence',
  'vencimento',
  'proxima compra',
  'suas compras',
  'libere',
];

/// Sinal de que a compra aconteceu: "aprovada", "realizada", "você comprou",
/// "compra no débito"... Sem ele, a notificação não entra.
final _done = RegExp(
  r'aprovad|realizad|efetuad|autorizad|confirmad|comprou|compra (?:no|com|pelo) (?:debito|credito|cartao)',
);

final _amount = RegExp(r'R\$\s*(\d{1,3}(?:\.\d{3})*|\d+),(\d{2})');
final _perInstallment = RegExp(
  r'(\d{1,2})\s*x\s*de\s*R\$\s*(\d{1,3}(?:\.\d{3})*|\d+),(\d{2})',
  caseSensitive: false,
);
final _times = RegExp(r'(?<![\w/])(\d{1,2})\s*x(?![\w])', caseSensitive: false);
final _timesWords = RegExp(
  r'em\s+(\d{1,2})\s+(?:vezes|parcelas)',
  caseSensitive: false,
);
final _ending = RegExp(
  r'final\s*(?:de\s*)?[:*•.]*\s*(\d{4})',
  caseSensitive: false,
);

int _cents(String reais, String cents) =>
    int.parse(reais.replaceAll('.', '')) * 100 + int.parse(cents);

/// Lê uma notificação de [package]. Devolve `null` se o app não for de banco
/// ou se o texto não for de uma compra aprovada.
ParsedPurchase? parsePurchaseNotification({
  required String package,
  required String title,
  required String text,
  required DateTime postedAt,
}) {
  final app = bankAppFor(package);
  if (app == null) return null;
  final full = '${title.trim()}. ${text.trim()}'.replaceAll(
    RegExp(r'\s+'),
    ' ',
  );
  final plain = plainText(full);
  if (!plain.contains('compra') && !plain.contains('comprou')) return null;
  for (final word in _notPurchase) {
    if (plain.contains(word)) return null;
  }
  for (final word in _notPurchaseOffer) {
    if (plain.contains(word)) return null;
  }
  if (!_done.hasMatch(plain)) return null;

  final amounts = _amount.allMatches(full).toList();
  if (amounts.isEmpty) return null;

  // Parcelas: "em 3x", "3x de R$ 100,00", "em 3 vezes".
  int? n;
  int? perInstallment;
  final per = _perInstallment.firstMatch(full);
  if (per != null) {
    n = int.parse(per.group(1)!);
    perInstallment = _cents(per.group(2)!, per.group(3)!);
  } else {
    final m = _times.firstMatch(full) ?? _timesWords.firstMatch(full);
    if (m != null) n = int.parse(m.group(1)!);
  }

  // Valor total: o primeiro valor que não seja o da parcela. Se só houver o
  // valor da parcela, o total é parcela × parcelas.
  int? total;
  for (final m in amounts) {
    if (per != null && m.start > per.start && m.end <= per.end) continue;
    total = _cents(m.group(1)!, m.group(2)!);
    break;
  }
  if (total == null && perInstallment != null && n != null) {
    total = perInstallment * n;
  }
  if (total == null || total <= 0) return null;

  final debit = plain.contains('debito');
  final cashWords =
      plain.contains('a vista') ||
      plain.contains('parcela unica') ||
      plain.contains('em 1 vez') ||
      n == 1;
  final PurchaseKind kind;
  if (n != null && n > 1 && n <= 48 && !debit) {
    kind = PurchaseKind.installments;
  } else if (debit || cashWords) {
    kind = PurchaseKind.oneOff;
    n = null;
  } else {
    kind = PurchaseKind.unknown;
    n = null;
  }

  return ParsedPurchase(
    bank: app.bank,
    name: _merchant(full, app.bank) ?? 'Compra no ${app.bank}',
    totalCents: total,
    date: postedAt,
    kind: kind,
    installments: kind == PurchaseKind.installments ? n : null,
    cardEnding: _ending.firstMatch(full)?.group(1),
    debit: debit,
  );
}

/// Fim do nome da loja: o que vem depois dela na frase.
final _merchantEnd = RegExp(
  r'\s+(?:aprovad[ao]|foi aprovad[ao]|para o cart|para seu cart|no cart|no seu cart|com o cart|com seu cart|com final|final\s*\d|no valor|no dia|hoje|as\s+\d|às\s+\d|em\s+\d{1,2}/\d{1,2}|no debito|no débito|no credito|no crédito|de\s+R\$|valor|em\s+\d{1,2}\s*(?:x|vezes|parcelas)\b|parcelad|a vista|à vista|em uma vez|em 1 vez)',
  caseSensitive: false,
);

/// Procura o nome da loja: "em LOJA", "no LOJA", "na LOJA" depois do valor;
/// ou o último pedaço da frase ("..., 15/12, 10:30, LOJA.").
String? _merchant(String full, String bank) {
  final candidates = <String>[];
  // Depois de um "em/no/na" que não seja "em 3x", "no cartão", "no débito".
  for (final m in RegExp(
    r'\b(?:em|no|na)\s+(?!\d|cart|debito|débito|credito|crédito|seu\b|sua\b|valor|dia\b|app\b|aplicativo)([^.,;!\n]+)',
    caseSensitive: false,
  ).allMatches(full)) {
    var s = m.group(1)!;
    final end = _merchantEnd.firstMatch(' $s');
    if (end != null) s = ' $s'.substring(0, end.start);
    candidates.add(s);
  }
  // Último pedaço separado por vírgula (formato "cartão final 1234, R$ 9,90,
  // 15/12/26, 10:30, LOJA").
  final parts = full.split(RegExp(r'[,;]\s+'));
  if (parts.length >= 2) candidates.add(parts.last);

  for (final raw in candidates) {
    final name = _tidyName(raw);
    if (name == null) continue;
    // "Compra aprovada no Nubank" não diz a loja.
    if (brandForNickname(name)?.name == bank) continue;
    return name;
  }
  return null;
}

String? _tidyName(String raw) {
  var s = raw
      .replaceAll(RegExp(r'[.!:]+$'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (s.length < 2 || s.length > 60) return null;
  final p = plainText(s);
  // Datas, horas, valores e frases do banco não são loja.
  if (RegExp(r'^[\d/:\s.,hR$x-]+$').hasMatch(s)) return null;
  if (s.contains(r'R$')) return null;
  for (final bad in [
    'compra',
    'cartao',
    'aprovad',
    'credito',
    'debito',
    'fatura',
    'parcela',
  ]) {
    if (p.startsWith(bad)) return null;
  }
  // Tudo em maiúsculas (como vem da maquininha): só a primeira letra de
  // cada palavra fica maiúscula.
  if (s == s.toUpperCase() && s != s.toLowerCase()) {
    s = s.toLowerCase().replaceAllMapped(
      RegExp(r'(^|[\s*/-])(\p{L})', unicode: true),
      (m) => '${m[1]}${m[2]!.toUpperCase()}',
    );
  }
  return s;
}

/// Escolhe o cartão da compra entre [cards] (id e apelido): o do mesmo banco
/// e, se houver mais de um, o que tiver o final no apelido ("Nubank 1234").
/// Devolve `null` se nenhum cartão for desse banco.
String? matchCardId({
  required String bank,
  String? ending,
  required List<(String, String)> cards,
}) {
  final sameBank = [
    for (final (id, name) in cards)
      if (brandForNickname(name)?.name == bank) (id, name),
  ];
  if (sameBank.isEmpty) return null;
  if (ending != null) {
    for (final (id, name) in sameBank) {
      if (name.contains(ending)) return id;
    }
  }
  return sameBank.first.$1;
}
