/// Leitura da nota fiscal do consumidor (NFC-e) pelo QR Code.
///
/// O QR Code da nota é um link para a consulta pública da Sefaz do estado.
/// A página traz a loja, a data e todos os itens com o preço pago; aqui ela
/// é baixada e lida.
///
/// * Android: baixa direto da Sefaz.
/// * Web: o navegador bloqueia páginas de outros sites (CORS), então a
///   página passa pela função `nfce` do Supabase
///   (`supabase/functions/nfce`).
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/app_config.dart';
import '../../core/i18n.dart';

class ReceiptItem {
  const ReceiptItem({
    required this.name,
    required this.quantity,
    required this.unitCents,
    required this.totalCents,
    this.code,
  });

  final String name;
  final double quantity;
  final int unitCents;
  final int totalCents;

  /// Código do produto na nota (às vezes é o código de barras).
  final String? code;

  /// Código de barras válido (EAN-8/12/13/14), se o código da nota for um.
  String? get barcode => code != null && isValidGtin(code!) ? code : null;
}

class Receipt {
  const Receipt({
    required this.store,
    required this.items,
    required this.totalCents,
    this.date,
  });

  final String store;
  final DateTime? date;
  final List<ReceiptItem> items;

  /// Valor pago (já com descontos).
  final int totalCents;
}

class ReceiptException implements Exception {
  const ReceiptException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Confere o dígito verificador de um código GTIN/EAN.
bool isValidGtin(String code) {
  if (!RegExp(r'^\d{8}$|^\d{12,14}$').hasMatch(code)) return false;
  final digits = code.split('').map(int.parse).toList();
  final check = digits.removeLast();
  var sum = 0;
  for (var i = 0; i < digits.length; i++) {
    final fromRight = digits.length - i;
    sum += digits[i] * (fromRight.isOdd ? 3 : 1);
  }
  return (10 - sum % 10) % 10 == check;
}

/// Valida se o texto lido é o link de uma NFC-e (site da Sefaz, .gov.br).
Uri receiptUri(String raw) {
  final uri = Uri.tryParse(raw.trim());
  if (uri == null ||
      !(uri.isScheme('http') || uri.isScheme('https')) ||
      !uri.host.endsWith('.gov.br')) {
    throw ReceiptException(
      tr('Esse QR Code não é de uma nota fiscal (NFC-e).'),
    );
  }
  return uri;
}

/// Baixa e lê a nota.
Future<Receipt> fetchReceipt(String raw) async {
  final uri = receiptUri(raw);
  final String page;
  try {
    page = kIsWeb ? await _fetchViaFunction(uri) : await _fetchDirect(uri);
  } on ReceiptException {
    rethrow;
  } catch (_) {
    throw ReceiptException(
      tr(
        'Não consegui abrir a nota no site da Sefaz. Confira a internet e tente de novo.',
      ),
    );
  }
  return parseReceiptHtml(page);
}

Future<String> _fetchDirect(Uri uri) async {
  final r = await http
      .get(
        uri,
        headers: {
          'User-Agent': 'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Mobile Safari/537.36',
          'Accept-Language': 'pt-BR,pt;q=0.9',
        },
      )
      .timeout(const Duration(seconds: 20));
  if (r.statusCode >= 400) {
    throw ReceiptException(
      tr('A Sefaz respondeu com erro {0}.', [r.statusCode]),
    );
  }
  try {
    return utf8.decode(r.bodyBytes);
  } on FormatException {
    return latin1.decode(r.bodyBytes);
  }
}

Future<String> _fetchViaFunction(Uri uri) async {
  if (!AppConfig.hasBackend) {
    throw ReceiptException(
      tr('Ler nota fiscal pela web precisa do servidor (Supabase).'),
    );
  }
  try {
    final res = await Supabase.instance.client.functions.invoke(
      'nfce',
      body: {'url': uri.toString()},
    );
    final data = res.data;
    if (data is Map && data['html'] is String) return data['html'] as String;
    throw ReceiptException(tr('Resposta inesperada do servidor.'));
  } on FunctionException catch (e) {
    if (e.status == 401) {
      throw ReceiptException(
        tr('Sua sessão expirou. Entre de novo para continuar.'),
      );
    }
    if (e.status == 429) {
      throw ReceiptException(
        tr('Muitas notas em pouco tempo. Tente de novo mais tarde.'),
      );
    }
    if (e.status == 400) {
      throw ReceiptException(
        tr('Esse QR Code não é de uma nota fiscal (NFC-e).'),
      );
    }
    if (e.status == 408 || e.status == 504) {
      throw ReceiptException(
        tr('A Sefaz demorou para responder. Tente de novo.'),
      );
    }
    if (e.status == 502) {
      throw ReceiptException(
        tr('A Sefaz não mandou a página da nota. Tente de novo mais tarde.'),
      );
    }
    if (e.status == 503) {
      throw ReceiptException(
        tr(
          'A leitura de nota pela web está indisponível agora. Use o app no celular.',
        ),
      );
    }
    if (e.status == 404) {
      throw ReceiptException(
        tr(
          'A leitura de nota pela web ainda não foi ativada no servidor. Use o app no celular.',
        ),
      );
    }
    throw ReceiptException(
      tr('O servidor não conseguiu abrir a nota (erro {0}).', [e.status]),
    );
  }
}

/// "27,90" → 2790; "1.234,5" → 123450.
int parseBrMoney(String text) {
  final m = RegExp(r'\d[\d.]*(,\d+)?').firstMatch(text);
  if (m == null) return 0;
  final parts = m.group(0)!.replaceAll('.', '').split(',');
  final whole = int.tryParse(parts[0]) ?? 0;
  final frac = parts.length > 1
      ? int.parse('${parts[1]}00'.substring(0, 2))
      : 0;
  return whole * 100 + frac;
}

double _parseQty(String text) {
  final m = RegExp(r'\d[\d.]*,?\d*').firstMatch(text);
  if (m == null) return 1;
  return double.tryParse(
        m.group(0)!.replaceAll('.', '').replaceAll(',', '.'),
      ) ??
      1;
}

String _clean(String? s) =>
    (s ?? '').replaceAll(' ', ' ').replaceAll(RegExp(r'\s+'), ' ').trim();

String _after(dom.Element? e, String label) =>
    _clean(e?.text)
        .replaceFirst(RegExp(label, caseSensitive: false), '')
        .trim();

/// A página já mostra os itens da nota (tabela `tabResult` do modelo usado
/// pela maioria dos estados, inclusive SP).
bool receiptPageHasItems(String html) =>
    html.contains('tabResult') && html.contains('txtTit');

/// O site da Sefaz recusou o pedido: a página "Request Rejected" que o site
/// de SP manda (com resposta 200) quando não aceita quem pediu.
bool receiptPageRejected(String html) {
  final lower = html.toLowerCase();
  return lower.contains('request rejected') ||
      lower.contains('the requested url was rejected');
}

/// Lê o HTML da consulta pública. Entende o modelo usado pela maioria dos
/// estados (tabela `tabResult`) e, como alternativa, tabelas simples.
Receipt parseReceiptHtml(String page) {
  final doc = html_parser.parse(page);
  final items = <ReceiptItem>[];

  for (final row in doc.querySelectorAll('#tabResult tr')) {
    final name = _clean(row.querySelector('.txtTit')?.text);
    if (name.isEmpty) continue;
    final codeText = _clean(row.querySelector('.RCod')?.text);
    final code = RegExp(r'(\d{6,14})').firstMatch(codeText)?.group(1);
    final qty = _parseQty(_after(row.querySelector('.Rqtd'), r'Qtde\.?:'));
    final unit = parseBrMoney(
      _after(row.querySelector('.RvlUnit'), r'Vl\.? ?Unit\.?:'),
    );
    final total = parseBrMoney(_clean(row.querySelector('.valor')?.text));
    items.add(
      ReceiptItem(
        name: name,
        quantity: qty,
        unitCents: unit > 0 ? unit : (qty > 0 ? (total / qty).round() : total),
        totalCents: total > 0 ? total : (unit * qty).round(),
        code: code,
      ),
    );
  }

  // Alternativa: tabela com descrição, quantidade, unidade e valor.
  if (items.isEmpty) {
    for (final row in doc.querySelectorAll('tr')) {
      final cells = row
          .querySelectorAll('td')
          .map((c) => _clean(c.text))
          .toList();
      if (cells.length < 4) continue;
      final total = parseBrMoney(cells.last);
      final name = cells.first
          .replaceFirst(RegExp(r'\(C[óo]digo.*?\)', caseSensitive: false), '')
          .trim();
      if (name.isEmpty ||
          total <= 0 ||
          !RegExp(r'[A-Za-zÀ-ú]').hasMatch(name)) {
        continue;
      }
      final qty = _parseQty(cells[1]);
      items.add(
        ReceiptItem(
          name: name,
          quantity: qty,
          unitCents: qty > 0 ? (total / qty).round() : total,
          totalCents: total,
        ),
      );
    }
  }

  if (items.isEmpty) {
    if (receiptPageRejected(page)) {
      throw ReceiptException(
        tr(
          'O site da Sefaz recusou a consulta desta nota. Tente de novo em alguns minutos.',
        ),
      );
    }
    final lower = page.toLowerCase();
    if (lower.contains('captcha')) {
      throw ReceiptException(
        tr(
          'O site da Sefaz do seu estado pediu a verificação "não sou robô". Lance esse gasto manualmente.',
        ),
      );
    }
    throw ReceiptException(
      tr('Não reconheci os itens desta nota. Lance esse gasto manualmente.'),
    );
  }

  final store = _clean(
    doc.querySelector('.txtTopo')?.text ?? doc.querySelector('#u20')?.text,
  );

  // "Valor a pagar R$: 145,00" (com desconto) ou o maior total encontrado.
  var total = 0;
  for (final line in doc.querySelectorAll(
    '#linhaTotal, .linhaShade, #totalNota div',
  )) {
    final text = _clean(line.text).toLowerCase();
    if (text.contains('a pagar')) {
      total = parseBrMoney(
        _clean(line.querySelector('.totalNumb')?.text ?? text.split(':').last),
      );
    }
  }
  if (total <= 0) total = items.fold<int>(0, (s, i) => s + i.totalCents);

  DateTime? date;
  final m = RegExp(r'Emiss[ãa]o:?\s*(\d{2})/(\d{2})/(\d{4})')
      .firstMatch(_clean(doc.body?.text));
  if (m != null) {
    date = DateTime(
      int.parse(m.group(3)!),
      int.parse(m.group(2)!),
      int.parse(m.group(1)!),
    );
  }

  return Receipt(
    store: store.isEmpty ? 'Compra' : store,
    date: date,
    items: items,
    totalCents: total,
  );
}
