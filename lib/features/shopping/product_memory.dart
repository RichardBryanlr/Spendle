/// Memória de produtos: nome pelo código de barras e último preço pago.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../data/models/models.dart';
import '../../state/providers.dart';
import '../scanner/product_code.dart';

/// Produto já conhecido pelo código de barras ou pelo nome.
Product? findProduct(List<Product> products, {String? barcode, String? name}) {
  if (barcode != null && barcode.isNotEmpty) {
    final byCode = products
        .where((p) => sameBarcode(p.barcode, barcode))
        .firstOrNull;
    if (byCode != null) return byCode;
  }
  if (name != null && name.trim().isNotEmpty) {
    final key = normalizeProductName(name);
    return products
        .where((p) => normalizeProductName(p.name) == key)
        .firstOrNull;
  }
  return null;
}

/// Último preço do produto neste mercado: o item do mês mais recente (antes
/// de [before], se dado) com o mesmo código de barras ou nome e preço maior
/// que zero. Cada mercado cobra o seu preço, então este vem antes do último
/// preço geral do produto.
int? lastPriceInMarket(
  List<ShoppingItem> items, {
  required String? marketId,
  String? barcode,
  String? name,
  String? excludeId,
}) {
  if (marketId == null) return null;
  final key = name == null || name.trim().isEmpty
      ? null
      : normalizeProductName(name);
  ShoppingItem? best;
  for (final i in items) {
    if (i.marketId != marketId || i.priceCents <= 0 || i.id == excludeId) {
      continue;
    }
    final same =
        sameBarcode(i.barcode, barcode) ||
        (key != null && normalizeProductName(i.name) == key);
    if (!same) continue;
    if (best == null || best.month.isBefore(i.month)) best = i;
  }
  return best?.priceCents;
}

/// Preço para sugerir ao pôr um produto na lista: o último pago neste
/// mercado; se nunca foi comprado aqui, o último pago em qualquer lugar.
int suggestedPrice(
  List<ShoppingItem> items,
  List<Product> products, {
  required String? marketId,
  String? barcode,
  String? name,
  String? excludeId,
}) =>
    lastPriceInMarket(
      items,
      marketId: marketId,
      barcode: barcode,
      name: name,
      excludeId: excludeId,
    ) ??
    findProduct(products, barcode: barcode, name: name)?.lastPriceCents ??
    0;

/// Grava o preço pago (cria o produto se for a primeira vez).
Future<void> rememberPrice(
  WidgetRef ref, {
  required String name,
  required int priceCents,
  String? barcode,
  DateTime? on,
}) async {
  if (priceCents <= 0 || name.trim().isEmpty) return;
  final products = ref.read(productsProvider).value ?? const <Product>[];
  final userId = ref.read(userIdProvider);
  final existing = findProduct(products, barcode: barcode, name: name);
  final product =
      (existing ??
              Product(
                id: productId(userId, barcode: barcode, name: name),
                name: name.trim(),
                barcode: barcode,
              ))
          .withNewPrice(
            priceCents,
            on: on,
            name: existing?.name ?? name.trim(),
          );
  await ref.read(repositoryProvider).products.upsert(product);
}

/// Bases abertas de produtos, todas da Open Food Facts e com a mesma API:
/// comida, cosméticos e higiene (onde ficam Colgate e Palmolive), outros
/// produtos (limpeza, casa) e comida de bicho. Antes só a primeira era
/// consultada, e quase nada de higiene e limpeza era achado.
const productDatabases = [
  'world.openfoodfacts.org',
  'world.openbeautyfacts.org',
  'world.openproductsfacts.org',
  'world.openpetfoodfacts.org',
];

/// Cliente HTTP da busca de nomes; os testes trocam por um de mentira.
@visibleForTesting
http.Client Function() productLookupClient = http.Client.new;

/// Busca o nome do produto nas bases abertas de [productDatabases], todas
/// ao mesmo tempo: fica com o primeiro nome que chegar. Devolve null se
/// nenhuma conhece o código ou se estiver sem internet.
Future<String?> lookupProductName(String barcode, {http.Client? client}) async {
  final code = searchBarcode(barcode);
  if (code.length < 8) return null;
  final c = client ?? productLookupClient();
  try {
    final found = Completer<String?>();
    var pending = productDatabases.length;
    for (final host in productDatabases) {
      unawaited(
        _lookupIn(c, host, code).then((name) {
          pending--;
          if (found.isCompleted) return;
          if (name != null) {
            found.complete(name);
          } else if (pending == 0) {
            found.complete(null);
          }
        }),
      );
    }
    return await found.future;
  } finally {
    if (client == null) c.close();
  }
}

Future<String?> _lookupIn(http.Client client, String host, String code) async {
  try {
    final uri = Uri.https(host, '/api/v2/product/$code.json', {
      'fields':
          'product_name_pt,product_name,generic_name_pt,generic_name,'
          'brands,quantity',
    });
    final r = await client
        .get(
          uri,
          headers: kIsWeb
              ? const {}
              : const {'User-Agent': 'Spendle/1.0 (financas pessoais)'},
        )
        .timeout(const Duration(seconds: 8));
    if (r.statusCode != 200) return null;
    final json = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    if (json['status'] != 1) return null;
    return productNameFrom(json['product'] as Map<String, dynamic>);
  } catch (_) {
    return null;
  }
}

/// Monta o nome a partir do produto da base: o nome em português, se tiver,
/// mais a marca e o tamanho quando o nome não os traz.
@visibleForTesting
String? productNameFrom(Map<String, dynamic> p) {
  String text(String key) => ((p[key] as String?) ?? '').trim();
  var name = [
    'product_name_pt',
    'product_name',
    'generic_name_pt',
    'generic_name',
  ].map(text).firstWhere((n) => n.isNotEmpty, orElse: () => '');
  final brand = text('brands').split(',').first.trim();
  final qty = text('quantity');
  if (name.isEmpty) return null;
  if (brand.isNotEmpty && !name.toLowerCase().contains(brand.toLowerCase())) {
    name = '$name $brand';
  }
  if (qty.isNotEmpty && !name.toLowerCase().contains(qty.toLowerCase())) {
    name = '$name $qty';
  }
  return name;
}

/// O item da lista de compras e o item da nota são o mesmo produto?
/// Compara as palavras (sem acento, ignorando palavras curtas).
bool namesMatch(String listName, String receiptName) {
  Set<String> words(String s) =>
      normalizeProductName(s).split(' ').where((w) => w.length >= 3).toSet();
  final a = words(listName);
  final b = words(receiptName);
  if (a.isEmpty || b.isEmpty) return false;
  final common = a.intersection(b).length;
  // Nota costuma abreviar: "LEITE INTEG ITALAC 1L" x "Leite integral".
  final prefix = a
      .where((w) => b.any((x) => x.startsWith(w) || w.startsWith(x)))
      .length;
  return common / a.length >= 0.6 || prefix / a.length >= 0.75;
}
