import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/i18n.dart';
import '../expenses/expense_rows.dart' show householdTint;
import '../../core/money.dart';
import '../../core/month_summary.dart';
import '../../core/voucher_cycle.dart';
import '../../core/year_month.dart';
import '../../data/models/models.dart';
import '../../state/providers.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/secondary_screen.dart';
import '../../ui/widgets/spendle_widgets.dart';
import '../../ui/platform/device_kind.dart';
import '../scanner/scanner_screen.dart';
import '../shopping/product_memory.dart';
import 'company_vouchers_screen.dart';
import 'manage_vouchers_screen.dart';
import 'voucher_form.dart';
import 'voucher_card.dart';
import 'voucher_receipt.dart';
import 'voucher_uses.dart';

export 'voucher_uses.dart' show defaultCategories;

/// "Gastos Gerais Relacionados a Vales" (antiga squarearea3).
///
/// [Nome]        [R$ 0,00]      [dd/mm/aaaa]
/// [Tipo ▼]      [Vales ▼]              (+)
/// ▼ Tipo                          R$ total
///    ▼ 18 de agosto de 2025
///       [Nome  R$ 0,00  Sem vale ▼  lixeira]
/// Total                        A completar
///
/// Com uma casa aberta na tela inicial, mostra os vales e os gastos da casa:
/// o que alguém da casa lança aparece na hora para os outros.
///
/// Com uma empresa aberta, mostra os vales que ela paga para as pessoas
/// ([CompanyVouchersScreen]): uma empresa não recebe vales.
class VoucherExpensesScreen extends ConsumerWidget {
  const VoucherExpensesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final company = ref.watch(activeCompanyProvider);
    if (company != null) return CompanyVouchersScreen(company: company);
    final summary = ref.watch(voucherSummaryProvider);
    final vouchers =
        ref.watch(spaceVouchersProvider).value ?? const <Voucher>[];
    final house = ref.watch(activeHouseholdProvider);
    final s = summary.value;
    final categories = {
      ...defaultCategories,
      ...?s?.voucherTotalsByCategory.keys,
    }.toList();
    return SecondaryScreen(
      title: house == null
          ? tr('Gastos Gerais Relacionados a Vales')
          : tr('Gastos com vales · {0}', [house.name]),
      trailing: [
        // A nota fiscal lança o total da compra num vale (como nos gastos
        // e na lista de compras). O código de barras fica no gasto novo.
        CircleIconButton(
          icon: SpendleIcons.receipt,
          iconSize: 15,
          tooltip: hasCameraScanner
              ? tr('Ler nota fiscal (QR Code)')
              : tr('Colar o link da nota'),
          onPressed: () => importReceiptAsVoucherExpense(
            context,
            ref,
            vouchers: vouchers,
            categories: categories,
          ),
        ),
        CircleIconButton(
          icon: SpendleIcons.gear,
          tooltip: tr('Gerenciar vales'),
          onPressed: () => pushScreen(context, const ManageVouchersScreen()),
        ),
      ],
      body: AsyncBody(
        value: summary,
        builder: (s) {
          // Os vales em cartões 3D, com o que sobra de cada um no mês.
          final spent = <String, int>{};
          for (final e in s.voucherExpenses) {
            final id = e.voucherId;
            if (id != null) spent[id] = (spent[id] ?? 0) + e.amountCents;
          }
          final cards = VoucherCardRow(
            vouchers: vouchers,
            spentByVoucher: spent,
            onAdd: () => showNewVoucherDialog(context, ref),
          );
          // No app do celular a tela mostra só a lista e os totais; o + abre
          // o formulário num painel de baixo.
          if (isMobileApp(context)) {
            final list = _GroupedList(
              summary: s,
              vouchers: vouchers,
              onAdd: ref.watch(voucherReadOnlyMonthProvider)
                  ? null
                  : () => showSpendleDialog<void>(
                      context,
                      builder: (_) => _NewVoucherExpenseForm(
                        month: s.month,
                        vouchers: vouchers,
                        categories: categories,
                        inSheet: true,
                      ),
                    ),
            );
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                cards,
                Expanded(child: list),
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              cards,
              _NewVoucherExpenseForm(
                key: ValueKey(s.month),
                month: s.month,
                vouchers: vouchers,
                categories: categories,
              ),
              const SizedBox(height: 16),
              Expanded(
                child: _GroupedList(summary: s, vouchers: vouchers),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _NewVoucherExpenseForm extends ConsumerStatefulWidget {
  const _NewVoucherExpenseForm({
    super.key,
    required this.month,
    required this.vouchers,
    required this.categories,
    this.inSheet = false,
  });

  final YearMonth month;
  final List<Voucher> vouchers;
  final List<String> categories;

  /// Dentro do painel do + (celular): campos um embaixo do outro, com
  /// rótulos, e o painel fecha ao adicionar.
  final bool inSheet;

  @override
  ConsumerState<_NewVoucherExpenseForm> createState() =>
      _NewVoucherExpenseFormState();
}

class _NewVoucherExpenseFormState
    extends ConsumerState<_NewVoucherExpenseForm> {
  final _name = TextEditingController();
  final _value = TextEditingController(text: formatCents(0));
  final _category = TextEditingController();
  late final _date = TextEditingController(text: formatBrDate(_defaultDate()));
  String? _voucherId;

  /// A pessoa escolheu o vale: o tipo não troca mais o vale sozinho.
  bool _voucherPicked = false;
  bool _tried = false;

  /// Código lido que nenhuma memória nem base conhecia: o nome que a
  /// pessoa digitar fica guardado para a próxima leitura.
  String? _newBarcode;

  /// A última leitura não achou o produto: no painel, o aviso fica embaixo
  /// do nome (o aviso de rodapé ficaria escondido atrás do painel).
  bool _notFound = false;

  /// O código lido que está sendo procurado nas bases abertas de produtos.
  /// Enquanto houver um, o formulário avisa que está procurando.
  String? _searching;

  /// Lê o código de barras do produto e preenche o nome e o último preço
  /// pago (pela memória de produtos da lista de compras). O formulário
  /// responde na hora; o nome que vem das bases abertas entra quando a busca
  /// termina, sem apagar o que a pessoa já digitou.
  Future<void> _scanProduct() async {
    final code = await scanCode(context, ScanKind.barcode);
    if (code == null || !mounted) return;
    final products = ref.read(productsProvider).value ?? const <Product>[];
    final known = findProduct(products, barcode: code);
    _newBarcode = known == null ? code : null;
    if (known != null) {
      _fillScanned(code, known.name);
      return;
    }
    // Produto novo: o nome fica livre para digitar enquanto a busca roda.
    setState(() {
      _searching = code;
      _notFound = false;
      if (_name.text.trim().isEmpty) _name.clear();
    });
    final typedBefore = _name.text;
    final name = await lookupProductName(code);
    // Saiu da tela ou leu outro código no meio: esta busca não vale mais.
    if (!mounted || _searching != code) return;
    final typed = _name.text.trim().isNotEmpty && _name.text != typedBefore;
    _fillScanned(code, typed ? null : name, typed: typed);
  }

  /// Põe na tela o resultado de uma leitura: nome (se veio), último preço e
  /// o aviso de produto não encontrado.
  void _fillScanned(String code, String? name, {bool typed = false}) {
    final items =
        ref.read(shoppingItemsProvider).value ?? const <ShoppingItem>[];
    final products = ref.read(productsProvider).value ?? const <Product>[];
    final found = name != null && name.trim().isNotEmpty;
    final price = suggestedPrice(
      items,
      products,
      marketId: null,
      barcode: code,
      name: found ? name : (typed ? _name.text : null),
    );
    final notFound = !found && !typed;
    setState(() {
      _searching = null;
      if (found) _name.text = name.trim();
      if (price > 0) _value.text = formatCents(price);
      _notFound = notFound;
    });
    if (notFound && !widget.inSheet) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Não achei esse produto. Digite o nome dele, que o Spendle guarda para a próxima vez.',
            ),
          ),
        ),
      );
    }
  }

  /// Guarda o nome do produto lido que ninguém conhecia, para a próxima
  /// leitura do mesmo código já trazer o nome.
  Future<void> _rememberNewProduct(String name) async {
    final code = _newBarcode;
    _newBarcode = null;
    if (code == null || name.trim().isEmpty) return;
    final products = ref.read(productsProvider).value ?? const <Product>[];
    if (findProduct(products, barcode: code) != null) return;
    final userId = ref.read(userIdProvider);
    await runGuarded(
      context,
      () => ref
          .read(repositoryProvider)
          .products
          .upsert(
            Product(
              id: productId(userId, barcode: code, name: name),
              name: name.trim(),
              barcode: code,
            ),
          ),
    );
  }

  /// Trocou o tipo: se só um vale está marcado para ele, já fica escolhido.
  void _typeChanged() {
    if (_voucherPicked) return;
    _voucherId = autoVoucherFor(widget.vouchers, _category.text);
  }

  DateTime _defaultDate() {
    final now = DateTime.now();
    return widget.month == YearMonth.fromDate(now)
        ? now
        : widget.month.dateAt(1);
  }

  @override
  void dispose() {
    _name.dispose();
    _value.dispose();
    _category.dispose();
    _date.dispose();
    super.dispose();
  }

  bool get _nameOk => _name.text.trim().isNotEmpty;
  bool get _valueOk => parseCents(_value.text) > 0;
  bool get _dateOk => parseBrDate(_date.text) != null;
  bool get _categoryOk => _category.text.trim().isNotEmpty;

  Future<void> _add() async {
    setState(() => _tried = true);
    if (!(_nameOk && _valueOk && _dateOk && _categoryOk)) return;
    final date = parseBrDate(_date.text)!;
    final expense = VoucherExpense(
      id: newId(),
      month: YearMonth.fromDate(date),
      date: date,
      category: _category.text.trim(),
      name: _name.text.trim(),
      amountCents: parseCents(_value.text),
      voucherId: _voucherId,
      // Um gasto num vale da casa fica na casa, para quem divide o vale ver.
      householdId:
          widget.vouchers
              .where((v) => v.id == _voucherId)
              .firstOrNull
              ?.householdId ??
          ref.read(voucherHouseholdIdProvider),
    );
    await runGuarded(
      context,
      () => ref.read(repositoryProvider).voucherExpenses.upsert(expense),
    );
    if (!mounted) return;
    await _rememberNewProduct(expense.name);
    if (!mounted) return;
    // Um vale que cai no dia 5 e um gasto do dia 3: o gasto sai do saldo do
    // mês anterior do vale, e a pessoa precisa saber onde ele foi parar.
    final voucher = widget.vouchers
        .where((v) => v.id == _voucherId)
        .firstOrNull;
    final cycle = voucherCycleMonth(date, voucher?.reloadDay ?? 1);
    if (voucher != null && cycle != widget.month) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(
            tr('{0} entrou em {1}: o {2} renova no dia {3}.', [
              expense.name,
              cycle.longLabel(),
              voucher.name,
              voucher.reloadDay,
            ]),
          ),
        ),
      );
    }
    if (widget.inSheet) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _tried = false;
      _name.clear();
      _value.text = formatCents(0);
    });
  }

  @override
  Widget build(BuildContext context) {
    final voucherName = widget.vouchers
        .where((v) => v.id == _voucherId)
        .firstOrNull
        ?.name;
    final sheet = widget.inSheet;
    // O nome com o botão do código de barras, que preenche nome e preço.
    final name = Row(
      children: [
        Expanded(
          child: PillTextField(
            controller: _name,
            hint: _searching != null ? tr('Procurando o nome…') : tr('Nome'),
            autofocus: sheet,
            height: sheet ? 44 : 36,
            error: _tried && !_nameOk,
            onChanged: (_) => setState(() {}),
          ),
        ),
        const SizedBox(width: 8),
        CircleIconButton(
          icon: SpendleIcons.barcode,
          size: 32,
          iconSize: 15,
          tooltip: hasCameraScanner
              ? tr('Ler código de barras')
              : tr('Digitar o código'),
          onPressed: _scanProduct,
        ),
      ],
    );
    final value = PillTextField(
      controller: _value,
      height: sheet ? 44 : 36,
      keyboardType: TextInputType.number,
      inputFormatters: [MoneyInputFormatter()],
      error: _tried && !_valueOk,
      onChanged: (_) => setState(() {}),
    );
    final date = PillTextField(
      controller: _date,
      height: sheet ? 44 : 36,
      hint: 'dd/mm/aaaa',
      keyboardType: TextInputType.datetime,
      inputFormatters: [DateInputFormatter()],
      error: _tried && !_dateOk,
      onChanged: (_) => setState(() {}),
    );
    final category = Stack(
      alignment: Alignment.centerRight,
      children: [
        PillTextField(
          controller: _category,
          hint: tr('Tipo *'),
          height: sheet ? 44 : 36,
          textAlign: TextAlign.start,
          error: _tried && !_categoryOk,
          onChanged: (_) => setState(_typeChanged),
        ),
        PopupMenuButton<String>(
          tooltip: tr('Tipos'),
          onSelected: (v) => setState(() {
            _category.text = v;
            _typeChanged();
          }),
          itemBuilder: (_) => [
            for (final c in widget.categories)
              PopupMenuItem(value: c, child: Text(tr(c))),
          ],
          icon: SpendleIcon(
            SpendleIcons.downArrow,
            color: SpendleColors.of(context).icons2,
            size: 12,
          ),
        ),
      ],
    );
    final voucher = PillDropdown<String?>(
      label: voucherName ?? tr('Vales'),
      height: sheet ? 44 : (isPhoneLayout(context) ? 40 : 36),
      // Só os vales que servem para o tipo escolhido.
      items: [
        (null, tr('Sem vale')),
        for (final v in vouchersForCategory(
          widget.vouchers,
          _category.text,
          keep: _voucherId,
        ))
          (v.id, v.name),
      ],
      onSelected: (v) => setState(() {
        _voucherId = v;
        _voucherPicked = true;
      }),
      isSelected: (v) => v == _voucherId,
      expand: sheet,
    );
    final add = CircleIconButton(
      icon: SpendleIcons.plus,
      size: 32,
      tooltip: tr('Adicionar gasto'),
      onPressed: _add,
    );

    if (sheet) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DialogLabel(tr('Novo gasto com vale'), size: 18),
          const SizedBox(height: 10),
          DialogLabel(tr('Nome:'), size: 14),
          name,
          if (_searching != null)
            Padding(
              padding: const EdgeInsets.only(top: 6, left: 4),
              child: Row(
                children: [
                  SizedBox(
                    width: 12,
                    height: 12,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: SpendleColors.of(context).labelColor,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      tr(
                        'Procurando o nome do código {0}. Se souber, já pode digitar.',
                        [_searching!],
                      ),
                      style: TextStyle(
                        color: SpendleColors.of(context).labelColor,
                        fontSize: 12.5,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            )
          else if (_notFound)
            Padding(
              padding: const EdgeInsets.only(top: 6, left: 4),
              child: Text(
                tr(
                  'Não achei esse produto. Digite o nome dele, que o Spendle guarda para a próxima vez.',
                ),
                style: TextStyle(
                  color: SpendleColors.of(context).labelColor,
                  fontSize: 12.5,
                  height: 1.35,
                ),
              ),
            ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [DialogLabel(tr('Valor:'), size: 14), value],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [DialogLabel(tr('Data:'), size: 14), date],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          DialogLabel(tr('Tipo:'), size: 14),
          category,
          const SizedBox(height: 12),
          DialogLabel(tr('Vale:'), size: 14),
          voucher,
          DialogActions(onOk: _add, okLabel: tr('Adicionar')),
        ],
      );
    }

    // Celular: nome numa linha só, valor e data lado a lado, e tipo, vale e
    // o botão de adicionar embaixo. Assim nenhum campo fica estreito demais
    // e a data aparece inteira.
    if (isPhoneLayout(context)) {
      return Column(
        children: [
          name,
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: value),
              const SizedBox(width: 8),
              Expanded(child: date),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(flex: 4, child: category),
              const SizedBox(width: 8),
              Expanded(flex: 3, child: voucher),
              const SizedBox(width: 8),
              add,
            ],
          ),
        ],
      );
    }
    return Column(
      children: [
        Row(
          children: [
            Expanded(flex: isCompactWidth(context) ? 3 : 4, child: name),
            const SizedBox(width: 8),
            Expanded(flex: 3, child: value),
            const SizedBox(width: 8),
            Expanded(flex: 3, child: date),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(flex: 4, child: category),
            const SizedBox(width: 8),
            Expanded(flex: 3, child: voucher),
            const SizedBox(width: 8),
            Expanded(flex: 3, child: Center(child: add)),
          ],
        ),
      ],
    );
  }
}

class _GroupedList extends ConsumerStatefulWidget {
  const _GroupedList({
    required this.summary,
    required this.vouchers,
    this.onAdd,
  });

  final MonthSummary summary;
  final List<Voucher> vouchers;

  /// No app do celular: o + no rodapé, que abre o formulário.
  final VoidCallback? onAdd;

  @override
  ConsumerState<_GroupedList> createState() => _GroupedListState();
}

class _GroupedListState extends ConsumerState<_GroupedList> {
  final Set<String> _collapsed = {};

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final s = widget.summary;
    final totals = s.voucherTotalsByCategory;
    final categories = totals.keys.toList()..sort();
    final dayFormat = DateFormat.yMMMMd(currentIntlLocale);

    final children = <Widget>[];
    if (widget.vouchers.isNotEmpty) {
      children.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            voucherCycleNote(widget.vouchers, s.month),
            style: TextStyle(color: c.muted, fontSize: 12),
          ),
        ),
      );
    }
    for (final category in categories) {
      final open = !_collapsed.contains(category);
      children.add(
        InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => setState(
            () => open ? _collapsed.add(category) : _collapsed.remove(category),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                SpendleIcon(
                  open
                      ? SpendleIcons.openDownArrow
                      : SpendleIcons.openRightArrow,
                  color: c.icons2,
                  size: 14,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    tr(category),
                    style: TextStyle(
                      color: c.text,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                Text(
                  formatCents(totals[category]!),
                  style: TextStyle(color: c.text, fontWeight: FontWeight.bold),
                ),
              ],
            ),
          ),
        ),
      );
      if (!open) continue;
      final items =
          s.voucherExpenses.where((e) => e.category == category).toList()
            ..sort((a, b) => a.date.compareTo(b.date));
      DateTime? lastDay;
      for (final e in items) {
        final day = DateTime(e.date.year, e.date.month, e.date.day);
        if (day != lastDay) {
          lastDay = day;
          children.add(
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 2, 0, 6),
              child: Text(
                dayFormat.format(day),
                style: TextStyle(color: c.text, fontSize: 12),
              ),
            ),
          );
        }
        children.add(
          Padding(
            padding: const EdgeInsets.only(left: 16),
            child: _VoucherExpenseRow(
              key: ValueKey(e.id),
              expense: e,
              vouchers: widget.vouchers,
            ),
          ),
        );
      }
    }

    return SquareArea(
      empty: tr('Nenhum gasto com vale neste mês'),
      emptyArt: SpendleArt.emptyVouchers,
      emptyHint: tr(
        'O que você pagar com o vale entra aqui e sai do saldo dele.',
      ),
      rows: children,
      footer: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Labeled(
              label: tr('Total'),
              child: ValuePill(cents: s.voucherExpensesTotal),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Tooltip(
              message: tr(
                'O que passa do valor dos vales ({0}) e entra na fatura',
                [formatCents(s.voucherBudget)],
              ),
              child: Labeled(
                label: tr('A completar'),
                child: ValuePill(cents: s.voucherOverflow),
              ),
            ),
          ),
          if (isMobileApp(context)) ...[
            const SizedBox(width: 12),
            CircleIconButton(
              icon: SpendleIcons.plus,
              tooltip: tr('Adicionar gasto'),
              onPressed: widget.onAdd,
            ),
          ],
        ],
      ),
    );
  }
}

class _VoucherExpenseRow extends ConsumerWidget {
  const _VoucherExpenseRow({
    super.key,
    required this.expense,
    required this.vouchers,
  });

  final VoucherExpense expense;
  final List<Voucher> vouchers;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.read(repositoryProvider);
    final readOnly = ref.watch(voucherReadOnlyMonthProvider);
    final c = SpendleColors.of(context);
    Future<void> save(VoucherExpense e) =>
        runGuarded(context, () => repo.voucherExpenses.upsert(e));
    final voucherName =
        vouchers.where((v) => v.id == expense.voucherId).firstOrNull?.name ??
        tr('Sem vale');
    // Gasto da casa: mostra quem lançou (pelo nome que a pessoa usa na casa).
    final house = expense.householdId;
    final who = house == null
        ? null
        : ref
              .watch(spendleDataProvider)
              .value
              ?.memberName(house, expense.userId);

    final compact = isCompactWidth(context);
    // No pessoal, os gastos dos vales da casa vêm numa bolha azul.
    final inHouseBubble =
        house != null && ref.watch(activeHouseholdProvider) == null;
    return ItemRow(
      nameFlex: 3,
      tint: inHouseBubble ? householdTint(c) : null,
      leading: who == null
          ? null
          : Tooltip(
              message: tr('Lançado por {0}', [who]),
              child: CircleAvatar(
                radius: 11,
                backgroundColor: c.mainButtons,
                child: Text(
                  who.characters.first.toUpperCase(),
                  style: TextStyle(color: c.icons1, fontSize: 11),
                ),
              ),
            ),
      name: NameCell(
        value: expense.name,
        readOnly: readOnly,
        focusTitle: tr('Renomear compra'),
        details: [
          formatCents(expense.amountCents),
          voucherName,
          ?who,
        ].join('  ·  '),
        onRename: (t) => save(expense.copyWith(name: t)),
      ),
      details: (phone) {
        final voucher = readOnly
            ? Text(
                voucherName,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: c.muted, fontSize: 12),
              )
            : PillDropdown<String?>(
                label: voucherName,
                height: phone ? 32 : 28,
                // Só os vales que servem para o tipo deste gasto.
                items: [
                  (null, tr('Sem vale')),
                  for (final v in vouchersForCategory(
                    vouchers,
                    expense.category,
                    keep: expense.voucherId,
                  ))
                    (v.id, v.name),
                ],
                onSelected: (v) {
                  // Trocar para um vale de outro lugar (pessoal ou casa) leva
                  // o gasto junto, se foi a própria pessoa que lançou.
                  final to = vouchers.where((x) => x.id == v).firstOrNull;
                  final me = ref.read(userIdProvider);
                  final mine = expense.userId == null || expense.userId == me;
                  final move =
                      to != null &&
                      mine &&
                      to.householdId != expense.householdId;
                  save(
                    expense.copyWith(
                      voucherId: v,
                      clearVoucher: v == null,
                      householdId: move ? to.householdId : null,
                      clearHousehold: move && to.householdId == null,
                    ),
                  );
                },
                isSelected: (v) => v == expense.voucherId,
              );
        return [
          SizedBox(
            width: phone ? 108 : (compact ? 76 : 86),
            child: InlineField(
              value: formatCents(expense.amountCents),
              money: true,
              readOnly: readOnly,
              textAlign: phone ? TextAlign.start : TextAlign.center,
              padding: phone ? phoneDetailPadding : InlineField.defaultPadding,
              onCommit: (t) =>
                  save(expense.copyWith(amountCents: parseCents(t))),
            ),
          ),
          // No celular o vale fica na segunda linha e pode usar o resto dela.
          Flexible(flex: 2, child: voucher),
        ];
      },
      actions: [
        GhostIconButton(
          icon: SpendleIcons.trash,
          tooltip: tr('Excluir'),
          size: compact ? 26 : 30,
          color: readOnly ? c.muted : null,
          onPressed: readOnly
              ? null
              : () async {
                  if (await confirmDelete(context, expense.name) &&
                      context.mounted) {
                    await runGuarded(
                      context,
                      () => repo.voucherExpenses.delete(expense.id),
                    );
                  }
                },
        ),
      ],
    );
  }
}

/// Frase do topo da lista: o vale renova sozinho, e de quando a quando vai o
/// mês de cada vale que não cai no dia 1.
String voucherCycleNote(List<Voucher> vouchers, YearMonth month) {
  final day = DateFormat.Md(currentIntlLocale);
  final ranges = [
    for (final v in vouchers)
      if (v.reloadDay != 1)
        tr('{0} vai de {1} a {2}', [
          v.name,
          day.format(voucherCycleStart(month, v.reloadDay)),
          day.format(voucherCycleEnd(month, v.reloadDay)),
        ]),
  ];
  return [tr('Cada vale renova sozinho todo mês.'), ...ranges].join('  ·  ');
}
