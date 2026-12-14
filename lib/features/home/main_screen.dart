import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/money.dart';
import '../../core/month_summary.dart';
import '../../data/models/models.dart';
import '../../state/providers.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/spendle_widgets.dart';
import '../update/update_checker.dart';
import '../../ui/widgets/window_header.dart';
import '../expenses/expense_rows.dart';
import '../settings/settings_menu.dart';
import '../shopping/shopping_list_screen.dart';
import '../vouchers/manage_vouchers_screen.dart';
import '../vouchers/voucher_expenses_screen.dart';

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

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) checkForUpdate(context);
    });
  }

  void _open(Widget screen) => Navigator.of(context).push(
        PageRouteBuilder(
          pageBuilder: (_, _, _) => screen,
          transitionsBuilder: (_, anim, _, child) => FadeTransition(opacity: anim, child: child),
        ),
      );

  void _shopcartMenu() => showPillMenu(
        context,
        items: [
          ('Compras Relacionadas a Vales', null, () => _open(const VoucherExpensesScreen())),
          ('Lista de compras', null, () => _open(const ShoppingListScreen())),
          ('Gerenciar Vales', null, () => _open(const ManageVouchersScreen())),
        ],
      );

  Future<void> _extraIncome(MonthSummary s) async {
    final userId = ref.read(userIdProvider);
    final v = await showMoneyDialog(
      context,
      title: 'Receita extra de ${s.month.longLabel()}:',
      cents: s.extraIncome,
    );
    if (v == null || !mounted) return;
    final repo = ref.read(repositoryProvider);
    final id = extraIncomeId(userId, s.month);
    await runGuarded(
      context,
      () => v == 0
          ? repo.extraIncomes.delete(id)
          : repo.extraIncomes.upsert(ExtraIncome(id: id, month: s.month, amountCents: v)),
    );
  }

  Future<void> _editSalary() async {
    final s = ref.read(settingsProvider).value;
    if (s == null) return;
    final v = await showMoneyDialog(context, title: 'Salário Mensal:', cents: s.salaryCents);
    if (v != null && mounted) {
      await runGuarded(context, () => ref.read(repositoryProvider).settings.upsert(s.copyWith(salaryCents: v)));
    }
  }

  Future<void> _editReserve() async {
    final s = ref.read(settingsProvider).value;
    if (s == null) return;
    final v = await showMoneyDialog(context, title: 'Reserva Livre:', cents: s.reserveCents);
    if (v != null && mounted) {
      await runGuarded(context, () => ref.read(repositoryProvider).settings.upsert(s.copyWith(reserveCents: v)));
    }
  }

  Future<void> _add(MonthSummary s) async {
    final repo = ref.read(repositoryProvider);
    if (_tab == 0) {
      await runGuarded(
        context,
        () => repo.expenses.upsert(
          Expense(id: newId(), name: 'Despesa', amountCents: 0, startMonth: s.month),
        ),
      );
    } else {
      await runGuarded(
        context,
        () => repo.oneOffs.upsert(
          OneOffExpense(id: newId(), month: s.month, name: 'Gasto avulso', amountCents: 0),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final summary = ref.watch(monthSummaryProvider);
    final settings = ref.watch(settingsProvider).value;
    final readOnly = ref.watch(isReadOnlyMonthProvider);
    final c = SpendleColors.of(context);

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SpendleFrame(
        child: AsyncBody(
          value: summary,
          builder: (s) => Padding(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
            child: Column(
              children: [
                WindowHeader(
                  leading: [
                    CircleIconButton(
                      icon: SpendleIcons.gear,
                      tooltip: 'Configurações',
                      onPressed: () => showSettingsMenu(context, ref),
                    ),
                    CircleIconButton(
                      icon: SpendleIcons.shopcart,
                      tooltip: 'Compras e vales',
                      onPressed: _shopcartMenu,
                    ),
                  ],
                  trailing: [
                    CircleIconButton(
                      icon: SpendleIcons.addMoney,
                      tooltip: 'Receita extra do mês',
                      onPressed: () => _extraIncome(s),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Tooltip(
                          message: s.extraIncome > 0
                              ? 'Salário ${formatCents(settings?.salaryCents ?? 0)} + extra ${formatCents(s.extraIncome)}'
                              : 'Editar salário',
                          child: Labeled(
                            label: 'Salário',
                            child: ValuePill(
                              cents: (settings?.salaryCents ?? 0) + s.extraIncome,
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
                          label: 'Reserva Livre',
                          child: ValuePill(
                            cents: s.reserveRemaining,
                            primary: false,
                            width: 136,
                            trailing: Tooltip(
                              message: 'Editar reserva',
                              child: Material(
                                color: c.window,
                                shape: const CircleBorder(),
                                child: InkWell(
                                  customBorder: const CircleBorder(),
                                  onTap: _editReserve,
                                  child: SizedBox(
                                    width: 26,
                                    height: 26,
                                    child: Center(
                                      child: SpendleIcon(SpendleIcons.pencil, color: c.icons2, size: 14),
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
                ),
                const SizedBox(height: 24),
                PillTabs(
                  labels: const ['Despesas mensais', 'Gastos Avulsos'],
                  index: _tab,
                  onChanged: (i) => setState(() => _tab = i),
                ),
                const SizedBox(height: 24),
                Expanded(
                  child: SquareArea(
                    empty: _tab == 0 ? 'Nenhuma despesa neste mês' : 'Nenhum gasto avulso neste mês',
                    rows: _tab == 0
                        ? [
                            for (final e in s.expenses)
                              ExpenseRow(key: ValueKey(e.id), expense: e, month: s.month),
                          ]
                        : [
                            for (final o in s.oneOffs) OneOffRow(key: ValueKey(o.id), item: o),
                          ],
                    footer: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: Labeled(
                            label: 'Fatura',
                            child: ValuePill(
                              cents: s.billTotal,
                              dotColor: statusColor(s.status),
                              width: 150,
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: CircleIconButton(
                            icon: SpendleIcons.plus,
                            size: 32,
                            tooltip: _tab == 0 ? 'Adicionar despesa' : 'Adicionar gasto avulso',
                            onPressed: readOnly ? null : () => _add(s),
                          ),
                        ),
                        Expanded(
                          child: Labeled(
                            label: 'Saldo',
                            child: ValuePill(cents: s.balance, width: 150, accent: true),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
