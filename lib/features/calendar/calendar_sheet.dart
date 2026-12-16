/// Calendário do topo da tela inicial: tocar no mês abre, e dá para escolher
/// o ano, o mês e o dia para ver o que foi gasto naquela data.
///
/// Entram os gastos que têm dia: gastos avulsos (o dia em que foram lançados,
/// migração 0010), gastos com vale e compras parceladas (dia da compra).
/// Despesas mensais não têm dia e ficam de fora.
library;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/i18n.dart';
import '../../core/money.dart';
import '../../core/year_month.dart';
import '../../data/models/models.dart';
import '../../state/providers.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/secondary_screen.dart';
import '../../ui/widgets/spendle_widgets.dart';

/// De onde veio um gasto do calendário.
enum CalendarKind { oneOff, voucher, purchase }

/// Um gasto com dia, como aparece no calendário.
class CalendarEntry {
  const CalendarEntry({
    required this.date,
    required this.name,
    required this.amountCents,
    required this.kind,
    this.installments,
  });

  final DateTime date;
  final String name;
  final int amountCents;
  final CalendarKind kind;

  /// Compras parceladas: em quantas vezes (o valor é o total da compra).
  final int? installments;
}

/// Gastos com dia em [month], no espaço aberto (pessoal, empresa ou casa),
/// do mais antigo para o mais novo. Os gastos com vale são só do pessoal.
List<CalendarEntry> calendarEntries({
  required YearMonth month,
  required List<OneOffExpense> oneOffs,
  required List<VoucherExpense> voucherExpenses,
  required List<Expense> expenses,
  String? householdId,
  String? companyId,
}) {
  bool inMonth(DateTime d) => d.year == month.year && d.month == month.month;
  bool inSpace(String? house, String? company) => householdId != null
      ? house == householdId
      : house == null && company == companyId;
  final list = <CalendarEntry>[
    for (final o in oneOffs)
      if (o.spentOn != null &&
          inMonth(o.spentOn!) &&
          inSpace(o.householdId, o.companyId))
        CalendarEntry(
          date: o.spentOn!,
          name: o.name,
          amountCents: o.amountCents,
          kind: CalendarKind.oneOff,
        ),
    if (householdId == null && companyId == null)
      for (final v in voucherExpenses)
        if (inMonth(v.date))
          CalendarEntry(
            date: v.date,
            name: v.name,
            amountCents: v.amountCents,
            kind: CalendarKind.voucher,
          ),
    for (final e in expenses)
      if (e.purchaseDate != null &&
          inMonth(e.purchaseDate!) &&
          inSpace(e.householdId, e.companyId))
        CalendarEntry(
          date: e.purchaseDate!,
          name: e.name,
          amountCents: e.amountCents * (e.installments ?? 1),
          kind: CalendarKind.purchase,
          installments: e.installments,
        ),
  ];
  list.sort((a, b) => a.date.compareTo(b.date));
  return list;
}

/// Abre o calendário. "Ver este mês" leva a tela inicial para o mês escolhido.
Future<void> showSpendleCalendar(BuildContext context, WidgetRef ref) async {
  final month = await showSpendleDialog<YearMonth>(
    context,
    width: 420,
    builder: (_) => CalendarSheet(initial: ref.read(selectedMonthProvider)),
  );
  if (month != null) ref.read(selectedMonthProvider.notifier).goTo(month);
}

class CalendarSheet extends ConsumerStatefulWidget {
  const CalendarSheet({super.key, required this.initial, this.today});

  final YearMonth initial;

  /// Para testes e prévias; padrão: hoje.
  final DateTime? today;

  @override
  ConsumerState<CalendarSheet> createState() => _CalendarSheetState();
}

class _CalendarSheetState extends ConsumerState<CalendarSheet> {
  late YearMonth _month = widget.initial;

  /// Dia escolhido no mês aberto (null = o mês inteiro).
  int? _day;
  int _direction = 0;

  late final DateTime _today = widget.today ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    if (_month.year == _today.year && _month.month == _today.month) {
      _day = _today.day;
    }
  }

  void _go(YearMonth m) {
    if (m == _month) return;
    HapticFeedback.selectionClick();
    setState(() {
      _direction = m.isAfter(_month) ? 1 : -1;
      _month = m;
      _day = m.year == _today.year && m.month == _today.month
          ? _today.day
          : null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final data = ref.watch(spendleDataProvider).value;
    final house = ref.watch(activeHouseholdProvider);
    final company = house == null ? ref.watch(activeCompanyProvider) : null;
    final entries = calendarEntries(
      month: _month,
      oneOffs: data?.oneOffs ?? const [],
      voucherExpenses: data?.voucherExpenses ?? const [],
      expenses: data?.expenses ?? const [],
      householdId: house?.id,
      companyId: company?.id,
    );
    final days = {for (final e in entries) e.date.day};
    final shown = _day == null
        ? entries
        : entries.where((e) => e.date.day == _day).toList();
    final locale = currentIntlLocale;
    final years = [
      for (var y = _today.year - 6; y <= _today.year + 4; y++) y,
      if (_month.year < _today.year - 6 || _month.year > _today.year + 4)
        _month.year,
    ]..sort();
    String cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
    Widget arrow(IconData icon, YearMonth to, String tip) => IconButton(
      tooltip: tr(tip),
      onPressed: () => _go(to),
      icon: Icon(icon, color: c.strong),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          tr('Calendário'),
          style: TextStyle(
            color: c.text,
            fontSize: 20,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            arrow(Icons.chevron_left_rounded, _month.previous, 'Mês anterior'),
            Expanded(
              child: PillDropdown<int>(
                key: const ValueKey('calendario-mes'),
                height: 40,
                label: cap(
                  DateFormat.MMMM(locale).format(DateTime(2000, _month.month)),
                ),
                items: [
                  for (var m = 1; m <= 12; m++)
                    (m, cap(DateFormat.MMMM(locale).format(DateTime(2000, m)))),
                ],
                isSelected: (m) => m == _month.month,
                onSelected: (m) => _go(YearMonth(_month.year, m)),
              ),
            ),
            const SizedBox(width: 8),
            PillDropdown<int>(
              key: const ValueKey('calendario-ano'),
              height: 40,
              label: '${_month.year}',
              items: [for (final y in years) (y, '$y')],
              isSelected: (y) => y == _month.year,
              onSelected: (y) => _go(YearMonth(y, _month.month)),
            ),
            arrow(Icons.chevron_right_rounded, _month.next, 'Próximo mês'),
          ],
        ),
        const SizedBox(height: 10),
        // Arrastar o calendário para os lados também troca o mês.
        GestureDetector(
          behavior: HitTestBehavior.translucent,
          onHorizontalDragEnd: (d) {
            final v = d.primaryVelocity ?? 0;
            if (v.abs() < 200) return;
            _go(v < 0 ? _month.next : _month.previous);
          },
          child: AnimatedSwitcher(
            duration: Motion.medium,
            switchInCurve: Motion.curve,
            transitionBuilder: (child, anim) {
              final incoming = child.key == ValueKey(_month);
              final dx = (incoming ? 0.25 : -0.25) * _direction;
              return ClipRect(
                child: SlideTransition(
                  position: Tween(
                    begin: Offset(dx, 0),
                    end: Offset.zero,
                  ).animate(anim),
                  child: FadeTransition(opacity: anim, child: child),
                ),
              );
            },
            child: _MonthGrid(
              key: ValueKey(_month),
              month: _month,
              today: _today,
              selected: _day,
              marked: days,
              onTap: (d) => setState(() => _day = _day == d ? null : d),
            ),
          ),
        ),
        const SizedBox(height: 12),
        _DayList(
          title: _day == null
              ? tr('Gastos com data em {0}', [
                  DateFormat.MMMM(locale).format(DateTime(2000, _month.month)),
                ])
              : cap(
                  DateFormat.MMMMEEEEd(locale)
                      .format(DateTime(_month.year, _month.month, _day!)),
                ),
          entries: shown,
        ),
        Padding(
          padding: const EdgeInsets.only(top: 16),
          child: Row(
            children: [
              Expanded(
                child: PillButton(
                  label: tr('Hoje'),
                  primary: false,
                  onPressed: () {
                    _go(YearMonth(_today.year, _today.month));
                    setState(() => _day = _today.day);
                  },
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: PillButton(
                  key: const ValueKey('calendario-ver-mes'),
                  label: tr('Ver este mês'),
                  onPressed: () => Navigator.of(context).pop(_month),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Grade de dias do mês, de domingo a sábado.
class _MonthGrid extends StatelessWidget {
  const _MonthGrid({
    super.key,
    required this.month,
    required this.today,
    required this.selected,
    required this.marked,
    required this.onTap,
  });

  final YearMonth month;
  final DateTime today;
  final int? selected;
  final Set<int> marked;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final locale = currentIntlLocale;
    final first = DateTime(month.year, month.month);
    final count = DateTime(month.year, month.month + 1, 0).day;
    final lead = first.weekday % 7; // domingo = 0
    final cells = lead + count;
    final rows = (cells / 7).ceil();
    // Iniciais dos dias da semana a partir de um domingo qualquer.
    final names = [
      for (var i = 0; i < 7; i++)
        DateFormat.E(locale).format(DateTime(2023, 1, 1 + i)),
    ];
    final weekdayStyle = TextStyle(
      color: c.text.withValues(alpha: 0.6),
      fontSize: 11,
      fontWeight: FontWeight.w600,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            for (final n in names)
              Expanded(
                child: Center(child: Text(_short(n), style: weekdayStyle)),
              ),
          ],
        ),
        const SizedBox(height: 4),
        for (var r = 0; r < rows; r++)
          Row(
            children: [
              for (var col = 0; col < 7; col++)
                Expanded(child: _cell(c, r * 7 + col - lead + 1, count)),
            ],
          ),
      ],
    );
  }

  /// "dom.", "Sun" -> "dom", "Sun".
  static String _short(String name) {
    final s = name.replaceAll('.', '');
    return s.length <= 3 ? s : s.substring(0, 3);
  }

  Widget _cell(SpendleColors c, int day, int count) {
    if (day < 1 || day > count) return const SizedBox(height: 44);
    final isSelected = day == selected;
    final isToday =
        today.year == month.year &&
        today.month == month.month &&
        today.day == day;
    final onMain = SpendleColors.readableOn(c.icons1, c.mainButtons);
    return Semantics(
      button: true,
      selected: isSelected,
      child: InkResponse(
        key: ValueKey('dia-$day'),
        onTap: () => onTap(day),
        radius: 22,
        child: SizedBox(
          height: 44,
          child: Center(
            child: AnimatedContainer(
              duration: Motion.fast,
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: isSelected ? c.mainButtons : Colors.transparent,
                shape: BoxShape.circle,
                border: isToday && !isSelected
                    ? Border.all(color: c.strong, width: 1.6)
                    : null,
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    '$day',
                    style: TextStyle(
                      color: isSelected ? onMain : c.text,
                      fontSize: 13,
                      fontWeight: isToday || isSelected
                          ? FontWeight.bold
                          : FontWeight.normal,
                    ),
                  ),
                  const SizedBox(height: 2),
                  // Pontinho nos dias que têm gasto.
                  Container(
                    width: 5,
                    height: 5,
                    decoration: BoxDecoration(
                      color: marked.contains(day)
                          ? (isSelected ? onMain : c.strong)
                          : Colors.transparent,
                      shape: BoxShape.circle,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Lista dos gastos do dia (ou do mês) escolhido, com o total.
class _DayList extends StatelessWidget {
  const _DayList({
    required this.title,
    required this.entries,
    this.fill = false,
  });

  final String title;
  final List<CalendarEntry> entries;

  /// Ocupa a altura que sobrar (painel do computador) em vez de parar em
  /// 180 pontos.
  final bool fill;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final total = entries.fold<int>(0, (s, e) => s + e.amountCents);
    String kind(CalendarEntry e) => switch (e.kind) {
      CalendarKind.oneOff => tr('Gasto avulso'),
      CalendarKind.voucher => tr('Vale'),
      CalendarKind.purchase =>
        (e.installments ?? 1) > 1
            ? tr('Compra em {0}x', ['${e.installments}'])
            : tr('Compra no cartão'),
    };
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: c.fieldFill,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: c.fieldBorder, width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: c.onField,
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                  ),
                ),
              ),
              if (entries.isNotEmpty) ...[
                const SizedBox(width: 10),
                Text(
                  formatCents(total),
                  style: TextStyle(
                    color: c.onField,
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 6),
          if (entries.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(
                tr('Nenhum gasto com data aqui.'),
                style: TextStyle(
                  color: c.onField.withValues(alpha: 0.75),
                  fontSize: 13,
                ),
              ),
            )
          else
            _fillOr(
              fill,
              ListView(
                shrinkWrap: !fill,
                padding: EdgeInsets.zero,
                children: [
                  for (final e in entries)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  e.name,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: c.onField,
                                    fontSize: 14,
                                  ),
                                ),
                                Text(
                                  kind(e),
                                  style: TextStyle(
                                    color: c.onField.withValues(alpha: 0.7),
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            formatCents(e.amountCents),
                            style: TextStyle(color: c.onField, fontSize: 14),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  static Widget _fillOr(bool fill, Widget list) => fill
      ? Expanded(child: list)
      : ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 180),
          child: list,
        );
}

/// Calendário fixo na lateral direita da tela inicial, na versão larga do
/// computador. Acompanha o mês aberto no topo: os dias com gasto ganham um
/// pontinho, e clicar num dia mostra o que foi gasto nele (clicar de novo
/// volta para o mês inteiro).
class DesktopCalendarPanel extends ConsumerStatefulWidget {
  const DesktopCalendarPanel({super.key, this.today});

  /// Para testes e prévias; padrão: hoje.
  final DateTime? today;

  @override
  ConsumerState<DesktopCalendarPanel> createState() =>
      _DesktopCalendarPanelState();
}

class _DesktopCalendarPanelState extends ConsumerState<DesktopCalendarPanel> {
  late final DateTime _today = widget.today ?? DateTime.now();

  /// Dia escolhido; null = o mês inteiro.
  int? _day;
  YearMonth? _month;

  bool _isToday(YearMonth m) =>
      m.year == _today.year && m.month == _today.month;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final month = ref.watch(selectedMonthProvider);
    if (month != _month) {
      // Mês novo no topo: no mês de hoje abre no dia de hoje.
      _month = month;
      _day = _isToday(month) ? _today.day : null;
    }
    final data = ref.watch(spendleDataProvider).value;
    final house = ref.watch(activeHouseholdProvider);
    final company = house == null ? ref.watch(activeCompanyProvider) : null;
    final entries = calendarEntries(
      month: month,
      oneOffs: data?.oneOffs ?? const [],
      voucherExpenses: data?.voucherExpenses ?? const [],
      expenses: data?.expenses ?? const [],
      householdId: house?.id,
      companyId: company?.id,
    );
    final days = {for (final e in entries) e.date.day};
    final shown = _day == null
        ? entries
        : entries.where((e) => e.date.day == _day).toList();
    final locale = currentIntlLocale;
    String cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
    final years = [
      for (var y = _today.year - 6; y <= _today.year + 4; y++) y,
      if (month.year < _today.year - 6 || month.year > _today.year + 4)
        month.year,
    ]..sort();
    void go(YearMonth m) {
      if (m == month) return;
      HapticFeedback.selectionClick();
      ref.read(selectedMonthProvider.notifier).goTo(m);
    }

    Widget arrow(IconData icon, YearMonth to, String tip) => IconButton(
      tooltip: tr(tip),
      visualDensity: VisualDensity.compact,
      onPressed: () => go(to),
      icon: Icon(icon, color: c.strong),
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 16),
      decoration: BoxDecoration(
        color: c.window.withValues(
          alpha: c.brightness == Brightness.dark ? 0.45 : 0.55,
        ),
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: c.fieldBorder, width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Troca de mês da tela inicial: as setas e o mês e o ano ficam
          // aqui, em cima do calendário, em vez de no topo da lista.
          Row(
            children: [
              arrow(Icons.chevron_left_rounded, month.previous, 'Mês anterior'),
              Expanded(
                child: PillDropdown<int>(
                  key: const ValueKey('painel-mes'),
                  height: 38,
                  label: cap(
                    DateFormat.MMMM(locale).format(DateTime(2000, month.month)),
                  ),
                  items: [
                    for (var m = 1; m <= 12; m++)
                      (
                        m,
                        cap(DateFormat.MMMM(locale).format(DateTime(2000, m))),
                      ),
                  ],
                  isSelected: (m) => m == month.month,
                  onSelected: (m) => go(YearMonth(month.year, m)),
                ),
              ),
              const SizedBox(width: 8),
              PillDropdown<int>(
                key: const ValueKey('painel-ano'),
                height: 38,
                label: '${month.year}',
                items: [for (final y in years) (y, '$y')],
                isSelected: (y) => y == month.year,
                onSelected: (y) => go(YearMonth(y, month.month)),
              ),
              arrow(Icons.chevron_right_rounded, month.next, 'Próximo mês'),
            ],
          ),
          const SizedBox(height: 12),
          _MonthGrid(
            key: ValueKey(month),
            month: month,
            today: _today,
            selected: _day,
            marked: days,
            onTap: (d) => setState(() => _day = _day == d ? null : d),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: _DayList(
              fill: true,
              title: _day == null
                  ? tr('Gastos com data em {0}', [
                      DateFormat.MMMM(locale)
                          .format(DateTime(2000, month.month)),
                    ])
                  : cap(
                      DateFormat.MMMMEEEEd(locale)
                          .format(DateTime(month.year, month.month, _day!)),
                    ),
              entries: shown,
            ),
          ),
        ],
      ),
    );
  }
}
