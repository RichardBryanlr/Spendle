/// Histórico da lista de compras: todo item que já entrou numa lista do
/// espaço fica guardado, com o último preço pago. Na hora de montar a lista
/// da vez, busca pelo nome ou toca nos mais comprados, e o item volta para a
/// lista com um toque.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/i18n.dart';
import '../../core/money.dart';
import '../../core/year_month.dart';
import '../../data/models/models.dart';
import '../../state/providers.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/spendle_widgets.dart';
import 'product_memory.dart';

/// Um produto do histórico: as vezes em que entrou numa lista, juntas pelo
/// nome.
class HistoryEntry {
  const HistoryEntry({
    required this.name,
    required this.times,
    required this.lastMonth,
    this.barcode,
  });

  /// Nome como foi escrito da última vez.
  final String name;

  /// Quantas vezes o item foi pego (check), em qualquer lista.
  final int times;

  /// Mês da lista mais recente em que ele apareceu.
  final YearMonth lastMonth;
  final String? barcode;
}

/// Histórico do espaço ([householdId] / [companyId]), de todos os mercados e
/// meses: os mais comprados primeiro, depois os mais recentes. Fica de fora
/// o que já está em [current] (a lista da vez). Entra tudo o que já foi
/// anotado, pago ou não, para nada cadastrado se perder.
List<HistoryEntry> shoppingHistory(
  Iterable<ShoppingItem> all, {
  required String? householdId,
  required String? companyId,
  Iterable<ShoppingItem> current = const [],
}) {
  final onList = {for (final i in current) normalizeProductName(i.name)};
  final groups = <String, List<ShoppingItem>>{};
  for (final i in all) {
    if (i.householdId != householdId || i.companyId != companyId) continue;
    final key = normalizeProductName(i.name);
    if (key.isEmpty || onList.contains(key)) continue;
    groups.putIfAbsent(key, () => []).add(i);
  }
  final entries = [
    for (final rows in groups.values)
      () {
        // O mais recente dá o nome e o código de barras.
        final last = rows.reduce((a, b) => _when(b).isAfter(_when(a)) ? b : a);
        return HistoryEntry(
          name: last.name.trim(),
          times: rows.where((r) => r.checked).length,
          lastMonth: rows
              .map((r) => r.month)
              .reduce((a, b) => a.isBefore(b) ? b : a),
          barcode: rows
              .map((r) => r.barcode)
              .firstWhere((b) => b != null && b.isNotEmpty, orElse: () => null),
        );
      }(),
  ];
  entries.sort((a, b) {
    if (a.times != b.times) return b.times.compareTo(a.times);
    if (a.lastMonth != b.lastMonth) {
      return a.lastMonth.isBefore(b.lastMonth) ? 1 : -1;
    }
    return a.name.toLowerCase().compareTo(b.name.toLowerCase());
  });
  return entries;
}

DateTime _when(ShoppingItem i) => i.boughtOn ?? i.month.dateAt(1);

/// Entradas do histórico cujo nome tem todas as palavras de [query] (sem
/// acento, em qualquer ordem).
List<HistoryEntry> searchHistory(List<HistoryEntry> entries, String query) {
  final words = normalizeProductName(query)
      .split(' ')
      .where((w) => w.isNotEmpty)
      .toList();
  if (words.isEmpty) return entries;
  return [
    for (final e in entries)
      if (words.every(normalizeProductName(e.name).contains)) e,
  ];
}

/// Quantos itens do histórico aparecem sem busca.
const historyShown = 30;

/// Abre o histórico da lista aberta.
Future<void> showShoppingHistory(BuildContext context) =>
    showSpendleDialog<void>(
      context,
      width: 440,
      builder: (_) => const _HistoryPanel(),
    );

class _HistoryPanel extends ConsumerStatefulWidget {
  const _HistoryPanel();

  @override
  ConsumerState<_HistoryPanel> createState() => _HistoryPanelState();
}

class _HistoryPanelState extends ConsumerState<_HistoryPanel> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// Põe o item de volta na lista da vez, com o último preço pago neste
  /// mercado (ou em qualquer lugar, se nunca comprou aqui).
  Future<void> _add({required String name, String? barcode}) async {
    final house = ref.read(shoppingHouseholdIdProvider);
    final company = house == null ? ref.read(activeCompanyProvider) : null;
    final market = ref.read(activeMarketProvider)?.id;
    final price = suggestedPrice(
      ref.read(shoppingItemsProvider).value ?? const <ShoppingItem>[],
      ref.read(productsProvider).value ?? const <Product>[],
      marketId: market,
      barcode: barcode,
      name: name,
    );
    final messenger = ScaffoldMessenger.maybeOf(context);
    await runGuarded(
      context,
      () => ref
          .read(repositoryProvider)
          .shoppingItems
          .upsert(
            ShoppingItem(
              id: newId(),
              month: ref.read(selectedMonthProvider),
              name: name.trim(),
              priceCents: price,
              barcode: barcode,
              householdId: house,
              companyId: company?.id,
              marketId: market,
            ),
          ),
    );
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(tr('{0} voltou para a lista', [name.trim()])),
          duration: const Duration(seconds: 2),
        ),
      );
    if (_search.text.isNotEmpty) {
      _search.clear();
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final house = ref.watch(shoppingHouseholdIdProvider);
    final company = house == null ? ref.watch(activeCompanyProvider) : null;
    final all = ref.watch(shoppingItemsProvider).value ?? const [];
    final current = ref.watch(monthShoppingItemsProvider).value ?? const [];
    final market = ref.watch(activeMarketProvider);
    final history = shoppingHistory(
      all,
      householdId: house,
      companyId: company?.id,
      current: current,
    );
    final query = _search.text.trim();
    final found = searchHistory(history, query);
    final shown = query.isEmpty ? found.take(historyShown).toList() : found;
    final small = TextStyle(color: c.text.withValues(alpha: 0.7), fontSize: 12);
    final typedIsNew =
        query.isNotEmpty &&
        !found.any(
          (e) => normalizeProductName(e.name) == normalizeProductName(query),
        ) &&
        !current.any(
          (i) => normalizeProductName(i.name) == normalizeProductName(query),
        );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DialogLabel(tr('Histórico de itens'), size: 18),
        const SizedBox(height: 4),
        Text(
          tr(
            'Toque num item para pôr de volta na lista. Os mais comprados ficam em cima.',
          ),
          style: small,
        ),
        const SizedBox(height: 10),
        PillTextField(
          key: const ValueKey('historico-busca'),
          controller: _search,
          hint: tr('Buscar no histórico'),
          textAlign: TextAlign.start,
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) {
            if (shown.length == 1) {
              _add(name: shown.single.name, barcode: shown.single.barcode);
            } else if (shown.isEmpty && typedIsNew) {
              _add(name: query);
            }
          },
        ),
        const SizedBox(height: 10),
        if (typedIsNew)
          _HistoryRow(
            key: const ValueKey('historico-novo'),
            title: tr('Adicionar "{0}"', [query]),
            subtitle: tr('Item novo na lista'),
            onTap: () => _add(name: query),
          ),
        if (history.isEmpty && !typedIsNew)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Text(
              tr(
                'Os itens que você comprar ficam aqui para a próxima ida ao mercado.',
              ),
              textAlign: TextAlign.center,
              style: small,
            ),
          )
        else if (shown.isEmpty && !typedIsNew)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Text(
              tr('Nada no histórico com esse nome.'),
              textAlign: TextAlign.center,
              style: small,
            ),
          ),
        for (final e in shown)
          _HistoryRow(
            key: ValueKey('historico-${normalizeProductName(e.name)}'),
            title: e.name,
            subtitle: _subtitle(e, market?.id),
            onTap: () => _add(name: e.name, barcode: e.barcode),
          ),
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: PillButton(
            label: tr('Pronto'),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ),
      ],
    );
  }

  String _subtitle(HistoryEntry e, String? marketId) {
    final price = suggestedPrice(
      ref.read(shoppingItemsProvider).value ?? const <ShoppingItem>[],
      ref.read(productsProvider).value ?? const <Product>[],
      marketId: marketId,
      barcode: e.barcode,
      name: e.name,
    );
    final times = switch (e.times) {
      0 => tr('Ainda não comprado'),
      1 => tr('Comprado 1 vez'),
      _ => tr('Comprado {0} vezes', [e.times]),
    };
    return price > 0
        ? tr('{0} · último preço {1}', [times, formatCents(price)])
        : times;
  }
}

class _HistoryRow extends StatelessWidget {
  const _HistoryRow({
    super.key,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: c.fieldFill,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: c.fieldBorder, width: 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(color: c.text, fontSize: 15),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: TextStyle(
                          color: c.text.withValues(alpha: 0.65),
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                SpendleIcon(SpendleIcons.plus, color: c.icons2, size: 18),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
