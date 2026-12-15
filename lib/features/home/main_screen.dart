import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/money.dart';
import '../../core/month_summary.dart';
import '../../core/year_month.dart';
import '../../data/models/models.dart';
import '../../state/providers.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/spendle_widgets.dart';
import '../cards/card_carousel.dart';
import '../financing/financing_screen.dart';
import '../households/households_screen.dart';
import '../insights/insights_screen.dart';
import '../receipts/receipt_import.dart';
import '../update/update_checker.dart';
import '../../ui/platform/device_kind.dart';
import '../../ui/widgets/window_header.dart';
import '../expenses/bulk_delete.dart';
import '../expenses/expense_rows.dart';
import '../expenses/expense_sheet.dart';
import '../settings/settings_menu.dart';
import '../shopping/shopping_list_screen.dart';
import '../vouchers/manage_vouchers_screen.dart';
import '../vouchers/voucher_expenses_screen.dart';
import '../tutorial/tutorial.dart';
import '../../core/i18n.dart';

/// Janela principal, no mesmo layout do protótipo:
///
/// (engrenagem) (carrinho)   < mês | ano >   (receita) (X)
/// Salário                                   Reserva Livre
/// [Despesas mensais]                     [Gastos Avulsos]
/// ┌ área cinza com as linhas ──────────────────────────┐
/// │ Fatura (•)              (+)                  Saldo │
/// └─────────────────────────────────────────────────────┘
class MainScreen extends ConsumerStatefulWidget {
  const MainScreen({super.key});

  @override
  ConsumerState<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends ConsumerState<MainScreen> {
  int _tab = 0;

  /// Para a lista deslizar para o lado certo ao trocar de mês ou de aba.
  YearMonth? _shownMonth;
  int _shownTab = 0;
  bool _shownSelecting = false;
  int _direction = 0;

  /// Entrar ou sair do modo de exclusão não desliza para o lado: a lista
  /// troca no lugar (direção 0), e as bolinhas de marcar entram uma a uma.
  int _directionFor(YearMonth month, bool selecting) {
    final prev = _shownMonth;
    if (selecting != _shownSelecting) {
      _direction = 0;
      _shownSelecting = selecting;
    } else if (prev != null && prev != month) {
      _direction = month.isAfter(prev) ? 1 : -1;
    } else if (_shownTab != _tab) {
      _direction = _tab > _shownTab ? 1 : -1;
    }
    _shownMonth = month;
    _shownTab = _tab;
    return _direction;
  }

  /// Ids marcados para excluir; null = fora do modo de seleção.
  Set<String>? _selected;

  void _toggle(String id) => setState(() {
    final sel = _selected!;
    sel.contains(id) ? sel.remove(id) : sel.add(id);
  });

  /// Celular: segurar uma linha entra no modo de seleção já com ela marcada.
  /// No computador continua o botão de lixeira do rodapé.
  VoidCallback? _selectOnLongPress(String id, bool readOnly) =>
      !isMobileDevice || readOnly
      ? null
      : () => setState(() => _selected = {id});

  Future<void> _deleteSelected(MonthSummary s) async {
    final ids = _selected ?? const <String>{};
    final expenses = s.expenses.where((e) => ids.contains(e.id)).toList();
    final oneOffs = s.oneOffs.where((o) => ids.contains(o.id)).toList();
    final count = _tab == 0 ? expenses.length : oneOffs.length;
    if (count == 0) return;
    final noun = _tab == 0
        ? (count == 1 ? tr('despesa') : tr('despesas'))
        : (count == 1 ? tr('gasto avulso') : tr('gastos avulsos'));
    if (!await confirmBulkDelete(context, count, noun) || !mounted) return;
    final repo = ref.read(repositoryProvider);
    await runGuarded(context, () async {
      if (_tab == 0) {
        for (final e in expenses) {
          await removeExpenseFromMonth(ref, e, s.month);
        }
      } else {
        for (final o in oneOffs) {
          await repo.oneOffs.delete(o.id);
        }
      }
    });
    if (mounted) setState(() => _selected = null);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      UpdateController.instance.start();
      showWelcomeIfNeeded(context);
    });
  }

  void _open(Widget screen) => pushScreen(context, screen);

  void _shopcartMenu() => showPillMenu(
    context,
    items: [
      (
        tr('Compras Relacionadas a Vales'),
        null,
        () => _open(const VoucherExpensesScreen()),
      ),
      (tr('Lista de compras'), null, () => _open(const ShoppingListScreen())),
      (tr('Gerenciar Vales'), null, () => _open(const ManageVouchersScreen())),
    ],
  );

  Future<void> _extraIncome(MonthSummary s) async {
    final userId = ref.read(userIdProvider);
    final v = await showMoneyDialog(
      context,
      title: tr('Receita extra de {0}:', [s.month.longLabel()]),
      cents: s.extraIncome,
    );
    if (v == null || !mounted) return;
    final repo = ref.read(repositoryProvider);
    final company = ref.read(activeCompanyProvider)?.id;
    final id = extraIncomeId(userId, s.month, companyId: company);
    await runGuarded(
      context,
      () => v == 0
          ? repo.extraIncomes.delete(id)
          : repo.extraIncomes.upsert(
              ExtraIncome(
                id: id,
                month: s.month,
                amountCents: v,
                companyId: company,
              ),
            ),
    );
  }

  Future<void> _editSalary() async {
    final company = ref.read(activeCompanyProvider);
    if (company != null) {
      final v = await showMoneyDialog(
        context,
        title: tr('Receita mensal da empresa:'),
        cents: company.revenueCents,
      );
      if (v != null && mounted) {
        await runGuarded(
          context,
          () => ref
              .read(repositoryProvider)
              .companies
              .upsert(company.copyWith(revenueCents: v)),
        );
      }
      return;
    }
    final s = ref.read(settingsProvider).value;
    if (s == null) return;
    final v = await showMoneyDialog(
      context,
      title: tr('Salário Mensal:'),
      cents: s.salaryCents,
    );
    if (v != null && mounted) {
      await runGuarded(
        context,
        () => ref
            .read(repositoryProvider)
            .settings
            .upsert(s.copyWith(salaryCents: v)),
      );
    }
  }

  Future<void> _editReserve() async {
    final company = ref.read(activeCompanyProvider);
    if (company != null) {
      final v = await showMoneyDialog(
        context,
        title: tr('Reserva Livre da empresa:'),
        cents: company.reserveCents,
      );
      if (v != null && mounted) {
        await runGuarded(
          context,
          () => ref
              .read(repositoryProvider)
              .companies
              .upsert(company.copyWith(reserveCents: v)),
        );
      }
      return;
    }
    final s = ref.read(settingsProvider).value;
    if (s == null) return;
    final v = await showMoneyDialog(
      context,
      title: tr('Reserva Livre:'),
      cents: s.reserveCents,
    );
    if (v != null && mounted) {
      await runGuarded(
        context,
        () => ref
            .read(repositoryProvider)
            .settings
            .upsert(s.copyWith(reserveCents: v)),
      );
    }
  }

  Future<void> _add(MonthSummary s) async {
    // No celular o + abre um painel para preencher a despesa, em vez de
    // criar uma linha "Despesa R$ 0,00" para editar depois.
    if (isMobileApp(context)) {
      return showNewExpenseSheet(
        context,
        ref,
        month: s.month,
        oneOff: _tab != 0,
      );
    }
    final repo = ref.read(repositoryProvider);
    final house = ref.read(activeHouseholdProvider);
    final company = house == null ? ref.read(activeCompanyProvider) : null;
    final card = house == null ? ref.read(selectedCardProvider) : null;
    if (_tab == 0) {
      await runGuarded(
        context,
        () => repo.expenses.upsert(
          Expense(
            id: newId(),
            name: tr('Despesa'),
            amountCents: 0,
            startMonth: s.month,
            cardId: card,
            householdId: house?.id,
            companyId: company?.id,
          ),
        ),
      );
    } else {
      await runGuarded(
        context,
        () => repo.oneOffs.upsert(
          OneOffExpense(
            id: newId(),
            month: s.month,
            name: tr('Gasto avulso'),
            amountCents: 0,
            cardId: card,
            householdId: house?.id,
            companyId: company?.id,
          ),
        ),
      );
    }
  }

  Future<void> _editMyIncome(Household house) async {
    final data = ref.read(spendleDataProvider).value;
    final me = data
        ?.membersOf(house.id)
        .where((m) => m.userId == data.userId)
        .firstOrNull;
    if (me == null) return;
    final v = await showMoneyDialog(
      context,
      title: tr('Sua renda para a divisão:'),
      cents: me.incomeCents,
    );
    if (v != null && mounted) {
      await runGuarded(
        context,
        () => ref
            .read(repositoryProvider)
            .members
            .upsert(me.copyWith(incomeCents: v)),
      );
    }
  }

  // No celular, o botão Voltar sai do modo de seleção antes de sair do app.
  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _selected == null,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) setState(() => _selected = null);
    },
    child: _screen(context),
  );

  Widget _screen(BuildContext context) {
    final visible = ref.watch(visibleSummaryProvider);
    final overall = ref.watch(spaceSummaryProvider).value;
    final data = ref.watch(spendleDataProvider).value;
    final settings = data?.settings;
    final house = ref.watch(activeHouseholdProvider);
    final company = house == null ? ref.watch(activeCompanyProvider) : null;
    final readOnly = ref.watch(isReadOnlyMonthProvider);
    final c = SpendleColors.of(context);
    final compact = MediaQuery.sizeOf(context).height < 700;
    final gap = compact ? 10.0 : 14.0;
    // Teclado aberto: esconde o topo para a lista continuar visível.
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    final mobile = isMobileApp(context);

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SpendleFrame(
        child: AsyncBody(
          value: visible,
          builder: (s) {
            final split = house == null || data == null
                ? null
                : data.splitOf(house, s.month);
            final myShare = split?.shareOf(data!.userId) ?? 0;
            // Arrastar para os lados troca o mês (o carrossel de cartões
            // continua com o próprio arrasto).
            return MonthSwipe(
              child: Padding(
                padding: EdgeInsets.all(isPhoneLayout(context) ? 16 : 24),
                child: Column(
                  children: [
                    WindowHeader(
                      // No celular, configurações, compras e vales ficam na
                      // barra de baixo.
                      leading: [
                        if (!mobile) ...[
                          CircleIconButton(
                            icon: SpendleIcons.gear,
                            tooltip: tr('Configurações'),
                            onPressed: () => showSettingsMenu(context, ref),
                          ),
                          CircleIconButton(
                            icon: SpendleIcons.shopcart,
                            tooltip: tr('Compras e vales'),
                            onPressed: _shopcartMenu,
                          ),
                        ],
                      ],
                      trailing: [
                        if (house == null)
                          CircleIconButton(
                            icon: SpendleIcons.addMoney,
                            tooltip: tr('Receita extra do mês'),
                            onPressed: () => _extraIncome(s),
                          )
                        else
                          CircleIconButton(
                            icon: SpendleIcons.house,
                            tooltip: tr('Gerenciar casa'),
                            onPressed: () => _open(const HouseholdsScreen()),
                          ),
                      ],
                    ),
                    if (!keyboard) ...[
                      if ((data?.households.isNotEmpty ?? false) ||
                          (data?.companies.isNotEmpty ?? false)) ...[
                        SizedBox(height: gap),
                        const SpaceSwitcher(),
                      ],
                      SizedBox(height: gap),
                      if (house == null)
                        _personalTop(s, settings, c, company)
                      else
                        _houseTop(house, s, myShare),
                      SizedBox(height: gap),
                      if (house == null) ...[
                        // Uma chave por espaço: ao trocar de empresa o
                        // carrossel volta para "Todos".
                        CardCarousel(
                          key: ValueKey('cartoes-${company?.id}'),
                          height: compact ? 100 : 112,
                        ),
                        // As dicas olham só as finanças pessoais.
                        if (company == null) ...[
                          SizedBox(height: gap - 4),
                          InsightStrip(
                            onTap: () => _open(const InsightsScreen()),
                          ),
                          SizedBox(height: gap),
                        ] else
                          SizedBox(height: gap),
                      ],
                      PillTabs(
                        labels: [
                          house != null
                              ? tr('Despesas da casa')
                              : company != null
                              ? tr('Despesas da empresa')
                              : tr('Despesas mensais'),
                          tr('Gastos Avulsos'),
                        ],
                        index: _tab,
                        onChanged: (i) => setState(() {
                          _tab = i;
                          _selected = null;
                        }),
                      ),
                      SizedBox(height: gap),
                    ],
                    Expanded(
                      key: const ValueKey('lista'),
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: SquareArea(
                              switchKey: (s.month, _tab, _selected != null),
                              direction: _directionFor(
                                s.month,
                                _selected != null,
                              ),
                              empty: _tab == 0
                                  ? tr('Nenhuma despesa neste mês')
                                  : tr('Nenhum gasto avulso neste mês'),
                              emptyArt: _tab == 0
                                  ? SpendleArt.emptyExpenses
                                  : SpendleArt.emptyOneOffs,
                              emptyHint: _tab == 0
                                  ? tr(
                                      'Contas que se repetem, como aluguel, luz e internet. Toque no + para adicionar.',
                                    )
                                  : tr(
                                      'Compras de uma vez só, como um lanche ou um presente. Toque no + ou leia uma nota fiscal.',
                                    ),
                              rows: _selected != null
                                  ? [
                                      if (_tab == 0)
                                        for (final (i, e) in s.expenses.indexed)
                                          SelectableRow(
                                            key: ValueKey('sel-${e.id}'),
                                            index: i,
                                            name: e.name,
                                            amountCents: e.amountCents,
                                            selected: _selected!.contains(e.id),
                                            onToggle: () => _toggle(e.id),
                                          )
                                      else
                                        for (final (i, o) in s.oneOffs.indexed)
                                          SelectableRow(
                                            key: ValueKey('sel-${o.id}'),
                                            index: i,
                                            name: o.name,
                                            amountCents: o.amountCents,
                                            selected: _selected!.contains(o.id),
                                            onToggle: () => _toggle(o.id),
                                          ),
                                    ]
                                  : _tab == 0
                                  ? [
                                      for (final e in s.expenses)
                                        LongPressToSelect(
                                          key: ValueKey(e.id),
                                          onLongPress: _selectOnLongPress(
                                            e.id,
                                            readOnly,
                                          ),
                                          child: ExpenseRow(
                                            expense: e,
                                            month: s.month,
                                          ),
                                        ),
                                      for (final f in s.financings)
                                        FinancingRow(
                                          key: ValueKey(
                                            'fin-${f.financing.id}',
                                          ),
                                          installment: f,
                                          month: s.month,
                                          onOpen: () =>
                                              _open(const FinancingScreen()),
                                        ),
                                    ]
                                  : [
                                      for (final o in s.oneOffs)
                                        LongPressToSelect(
                                          key: ValueKey(o.id),
                                          onLongPress: _selectOnLongPress(
                                            o.id,
                                            readOnly,
                                          ),
                                          child: OneOffRow(item: o),
                                        ),
                                    ],
                              footer: SwapIn(
                                swapKey: _selected != null,
                                child: _selected != null
                                    ? Builder(
                                        builder: (_) {
                                          final ids = _tab == 0
                                              ? s.expenses
                                                    .map((e) => e.id)
                                                    .toSet()
                                              : s.oneOffs
                                                    .map((o) => o.id)
                                                    .toSet();
                                          final sel = _selected!.intersection(
                                            ids,
                                          );
                                          final all =
                                              ids.isNotEmpty &&
                                              sel.length == ids.length;
                                          return BulkDeleteBar(
                                            count: sel.length,
                                            allSelected: all,
                                            onCancel: () => setState(
                                              () => _selected = null,
                                            ),
                                            onToggleAll: () => setState(
                                              () => _selected = all
                                                  ? {}
                                                  : {...ids},
                                            ),
                                            onDelete: () => _deleteSelected(s),
                                          );
                                        },
                                      )
                                    : Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.end,
                                        children: [
                                          Expanded(
                                            child: Labeled(
                                              label: house == null
                                                  ? tr('Fatura')
                                                  : tr('Total da casa'),
                                              child: ValuePill(
                                                cents: s.billTotal,
                                                dotColor: house == null
                                                    ? statusColor(
                                                        overall?.status ??
                                                            s.status,
                                                      )
                                                    : null,
                                                width: 150,
                                              ),
                                            ),
                                          ),
                                          Padding(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 6,
                                            ),
                                            child: Row(
                                              children: [
                                                CircleIconButton(
                                                  icon: SpendleIcons.plus,
                                                  size: 32,
                                                  tooltip: _tab == 0
                                                      ? tr('Adicionar despesa')
                                                      : tr(
                                                          'Adicionar gasto avulso',
                                                        ),
                                                  onPressed: readOnly
                                                      ? null
                                                      : () => _add(s),
                                                ),
                                                // A câmera da nota fiscal só no
                                                // celular; a lixeira de excluir várias
                                                // só no computador (no celular é
                                                // segurar a linha).
                                                if (isMobileDevice) ...[
                                                  const SizedBox(width: 6),
                                                  CircleIconButton(
                                                    icon: SpendleIcons.receipt,
                                                    size: 32,
                                                    iconSize: 15,
                                                    tooltip: tr(
                                                      'Ler nota fiscal (QR Code)',
                                                    ),
                                                    onPressed: () =>
                                                        importReceipt(
                                                          context,
                                                          ref,
                                                        ),
                                                  ),
                                                ] else ...[
                                                  const SizedBox(width: 6),
                                                  CircleIconButton(
                                                    icon: SpendleIcons.trash,
                                                    size: 32,
                                                    iconSize: 15,
                                                    tooltip: tr(
                                                      'Excluir várias',
                                                    ),
                                                    onPressed:
                                                        readOnly ||
                                                            (_tab == 0
                                                                ? s
                                                                      .expenses
                                                                      .isEmpty
                                                                : s
                                                                      .oneOffs
                                                                      .isEmpty)
                                                        ? null
                                                        : () => setState(
                                                            () =>
                                                                _selected = {},
                                                          ),
                                                  ),
                                                ],
                                              ],
                                            ),
                                          ),
                                          Expanded(
                                            child: Labeled(
                                              label: house == null
                                                  ? tr('Saldo')
                                                  : (split?.leisurePerPersonCents !=
                                                            null
                                                        ? tr('Lazer p/ cada')
                                                        : tr('Sobra')),
                                              child: Tooltip(
                                                message:
                                                    house == null &&
                                                        (overall?.householdShare ??
                                                                0) >
                                                            0
                                                    ? tr(
                                                        'Já descontada sua parte nas casas: {0}',
                                                        [
                                                          formatCents(
                                                            overall!
                                                                .householdShare,
                                                          ),
                                                        ],
                                                      )
                                                    : '',
                                                child: ValuePill(
                                                  cents: house == null
                                                      ? (overall?.balance ??
                                                            s.balance)
                                                      : (split?.leisurePerPersonCents ??
                                                            s.balance),
                                                  width: 150,
                                                  accent: true,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                              ),
                            ),
                          ),
                          // Dicas da tela inicial, uma de cada vez, por cima
                          // da lista (no celular não sobra altura para elas
                          // ocuparem uma linha só delas).
                          Positioned(
                            left: 8,
                            right: 8,
                            top: 8,
                            child: TipBubble(
                              padding: EdgeInsets.zero,
                              tips: [
                                SpendleTip.expenses,
                                SpendleTip.monthSwipe,
                                if (isMobileDevice) SpendleTip.longPress,
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  /// Topo do pessoal (Salário e Reserva Livre) ou de uma empresa (Receita e
  /// Reserva Livre da empresa).
  Widget _personalTop(
    MonthSummary s,
    UserSettings? settings,
    SpendleColors c,
    Company? company,
  ) => Row(
    children: [
      Expanded(
        child: Align(
          alignment: Alignment.centerLeft,
          child: Tooltip(
            message: company != null
                ? (s.extraIncome > 0
                      ? tr('Receita {0} + extra {1}', [
                          formatCents(company.revenueCents),
                          formatCents(s.extraIncome),
                        ])
                      : tr('Editar receita'))
                : s.extraIncome > 0
                ? tr('Salário {0} + extra {1}', [
                    formatCents(settings?.salaryCents ?? 0),
                    formatCents(s.extraIncome),
                  ])
                : tr('Editar salário'),
            child: Labeled(
              label: company != null ? tr('Receita') : tr('Salário'),
              child: ValuePill(
                cents:
                    (company?.revenueCents ?? settings?.salaryCents ?? 0) +
                    s.extraIncome,
                onTap: _editSalary,
              ),
            ),
          ),
        ),
      ),
      Expanded(
        child: Align(
          alignment: Alignment.centerRight,
          child: Labeled(
            label: tr('Reserva Livre'),
            child: ValuePill(
              cents:
                  ref.watch(spaceSummaryProvider).value?.reserveRemaining ??
                  s.reserveRemaining,
              primary: false,
              width: 136,
              trailing: Tooltip(
                message: tr('Editar reserva'),
                child: Material(
                  color: c.window,
                  shape: const CircleBorder(),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: _editReserve,
                    child: SizedBox.square(
                      // No celular a pílula é mais alta e o lápis também.
                      dimension: pillHeight(context) - 6,
                      child: Center(
                        child: SpendleIcon(
                          SpendleIcons.pencil,
                          color: c.icons2,
                          size: 14,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ],
  );

  Widget _houseTop(Household house, MonthSummary s, int myShare) => Row(
    children: [
      Expanded(
        child: Align(
          alignment: Alignment.centerLeft,
          child: Tooltip(
            message: tr('Toque para informar sua renda'),
            child: Labeled(
              label: tr('Renda da casa'),
              child: ValuePill(
                cents: s.income,
                onTap: () => _editMyIncome(house),
              ),
            ),
          ),
        ),
      ),
      Expanded(
        child: Align(
          alignment: Alignment.centerRight,
          child: Tooltip(
            message: tr(house.splitMode.label),
            child: Labeled(
              label: tr('Sua parte'),
              child: ValuePill(cents: myShare, primary: false, width: 136),
            ),
          ),
        ),
      ),
    ],
  );
}

/// "Pessoal | Loja | Apê": troca entre as finanças pessoais, as empresas e
/// as casas.
class SpaceSwitcher extends ConsumerWidget {
  const SpaceSwitcher({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = SpendleColors.of(context);
    final phone = isPhoneLayout(context);
    final data = ref.watch(spendleDataProvider).value;
    final active =
        ref.watch(activeHouseholdProvider)?.id ??
        ref.watch(activeCompanyProvider)?.id;
    final companies = data?.companies ?? const <Company>[];
    final houses = data == null
        ? const <Household>[]
        : data.households
              .where(
                (h) => data.membersOf(h.id).any((m) => m.userId == data.userId),
              )
              .toList();
    Widget chip(String label, String? id, {SpendleIcons? icon}) {
      final selected = active == id;
      return Padding(
        padding: const EdgeInsets.only(right: 8),
        child: Material(
          color: selected ? c.mainButtons : c.window.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(phone ? 19 : 15),
          child: InkWell(
            borderRadius: BorderRadius.circular(phone ? 19 : 15),
            onTap: () {
              ref.read(selectedSpaceProvider.notifier).select(id);
              ref.read(selectedCardProvider.notifier).select(null);
            },
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: phone ? 14 : 12,
                vertical: phone ? 10 : 6,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[
                    SpendleIcon(
                      icon,
                      color: selected ? c.icons1 : c.text,
                      size: 13,
                    ),
                    const SizedBox(width: 5),
                  ],
                  Text(
                    tr(label),
                    style: TextStyle(
                      color: selected ? c.icons1 : c.text,
                      fontSize: 13,
                      fontWeight: selected ? FontWeight.bold : FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return SizedBox(
      height: phone ? 38 : 30,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          chip(tr('Pessoal'), null),
          for (final co in companies)
            chip(co.name, co.id, icon: SpendleIcons.briefcase),
          for (final h in houses) chip(h.name, h.id, icon: SpendleIcons.house),
        ],
      ),
    );
  }
}
