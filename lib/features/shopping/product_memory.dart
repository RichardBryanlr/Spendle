/// Memória de produtos: nome pelo código de barras e último preço pago.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../data/models/models.dart';
import '../../state/providers.dart';

/// Produto já conhecido pelo código de barras ou pelo nome.
Product? findProduct(List<Product> products, {String? barcode, String? name}) {
  if (barcode != null && barcode.isNotEmpty) {
    final byCode = products.where((p) => p.barcode == barcode).firstOrNull;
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
        (barcode != null && barcode.isNotEmpty && i.barcode == barcode) ||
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

/// Busca o nome do produto na base aberta Open Food Facts.
/// Devolve null se não encontrar ou se estiver sem internet.
Future<String?> lookupProductName(String barcode) async {
  try {
    final uri = Uri.parse(
      'https://world.openfoodfacts.org/api/v2/product/$barcode.json'
      '?fields=product_name,product_name_pt,brands,quantity',
    );
    final r = await http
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
    final p = json['product'] as Map<String, dynamic>;
    var name = ((p['product_name_pt'] as String?)?.trim().isNotEmpty ?? false)
        ? (p['product_name_pt'] as String).trim()
        : ((p['product_name'] as String?) ?? '').trim();
    if (name.isEmpty) return null;
    final brand = ((p['brands'] as String?) ?? '').split(',').first.trim();
    final qty = ((p['quantity'] as String?) ?? '').trim();
    if (brand.isNotEmpty && !name.toLowerCase().contains(brand.toLowerCase())) {
      name = '$name $brand';
    }
    if (qty.isNotEmpty && !name.toLowerCase().contains(qty.toLowerCase())) {
      name = '$name $qty';
    }
    return name;
  } catch (_) {
    return null;
  }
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
