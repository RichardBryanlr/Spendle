import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../tutorial/tutorial.dart';
import '../../core/financing.dart';
import '../../core/money.dart';
import '../../core/year_month.dart';
import '../../data/models/models.dart';
import '../../state/providers.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/form_help.dart';
import '../../ui/widgets/secondary_screen.dart';
import '../../ui/widgets/spendle_widgets.dart';
import '../../core/i18n.dart';

/// "Financiamentos": apartamento, carro... Mostra, para o mês escolhido, a
/// parcela, o saldo devedor, quanto falta e os juros economizados com as
/// amortizações.
class FinancingScreen extends ConsumerWidget {
  const FinancingScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = SpendleColors.of(context);
    final month = ref.watch(selectedMonthProvider);
    final list = ref.watch(financingsProvider);
    final unavailable = ref.watch(financingsUnavailableProvider);

    return SecondaryScreen(
      title: tr('Financiamentos'),
      body: WithTip(
        tip: SpendleTip.financing,
        child: AsyncBody(
          value: list,
          builder: (items) => SquareArea(
            empty: unavailable
                ? tr('Financiamentos ainda não ativados')
                : tr('Nenhum financiamento'),
            emptyArt: SpendleArt.emptyFinancing,
            emptyHint: unavailable
                ? tr(
                    'Aplique a migração 0005_financiamentos.sql no Supabase para usar esta tela.',
                  )
                : tr(
                    'Use o + para cadastrar um apartamento, carro ou outro bem financiado e acompanhar as parcelas.',
                  ),
            rows: [
              for (final f in items)
                FinancingCard(key: ValueKey(f.id), financing: f, month: month),
            ],
            footer: Row(
              children: [
                Expanded(
                  child: Labeled(
                    label: tr('Parcelas deste mês'),
                    child: ValuePill(
                      cents: items.fold<int>(
                        0,
                        (s, f) => s + (f.plan.rowFor(month)?.paymentCents ?? 0),
                      ),
                      width: 150,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: CircleIconButton(
                    icon: SpendleIcons.plus,
                    size: 32,
                    tooltip: tr('Novo financiamento'),
                    // Sem a tabela no servidor não dá para salvar: avisa em
                    // vez de abrir o formulário e falhar no fim.
                    onPressed: unavailable
                        ? () => ScaffoldMessenger.maybeOf(context)
                              ?.showSnackBar(
                                SnackBar(
                                  content: Text(
                                    tr(
                                      'Os financiamentos ainda não foram ativados no servidor do Spendle.',
                                    ),
                                  ),
                                ),
                              )
                        : () => editFinancing(context, ref, month: month),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      trailing: [
        if (unavailable)
          Tooltip(
            message: tr('Aplique a migração 0005 no Supabase'),
            child: Icon(Icons.info_outline, color: c.text, size: 20),
          ),
      ],
    );
  }
}

/// Cartão de um financiamento na lista.
class FinancingCard extends ConsumerWidget {
  const FinancingCard({
    super.key,
    required this.financing,
    required this.month,
  });

  final Financing financing;
  final YearMonth month;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = SpendleColors.of(context);
    final f = financing;
    final plan = f.plan;
    final row = plan.rowFor(month);
    final saved = f.interestSaved;
    final repo = ref.read(repositoryProvider);
    final last = plan.lastMonth;
    // Financiamento que outra pessoa pôs na casa: dá para ver, mas só quem
    // lançou muda (o banco confere, migração 0031).
    final me = ref.watch(userIdProvider);
    final mine = f.createdBy == null || f.createdBy == me;
    final data = ref.watch(spendleDataProvider).value;
    final house = f.householdId == null
        ? null
        : data?.houseBadge(f.householdId!, f.createdBy) ?? tr('Casa');

    Future<void> save(Financing x) =>
        runGuarded(context, () => repo.financings.upsert(x));

    final String status;
    if (row != null) {
      status = tr('Parcela {0}/{1}', [row.number, plan.installmentCount]);
    } else if (month.isBefore(f.firstMonth)) {
      status = tr('Começa em {0}', [f.firstMonth.longLabel()]);
    } else {
      status = tr('Quitado');
    }

    TextStyle muted([double size = 13]) =>
        TextStyle(color: c.text.withValues(alpha: 0.7), fontSize: size);

    Widget fact(String label, String value) => Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        children: [
          Text(tr(label), style: muted()),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: TextStyle(
                color: c.text,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: c.window.withValues(
          alpha: c.brightness == Brightness.dark ? 0.45 : 0.6,
        ),
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          f.name.isEmpty ? tr('Financiamento') : f.name,
                          style: TextStyle(
                            color: c.text,
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          '${f.system == AmortizationSystem.sac ? 'SAC' : 'Price'}'
                          ' · ${formatPercent(f.ratePercent)} ${f.ratePeriod.label}'
                          ' · $status',
                          style: muted(12),
                        ),
                        if (house != null)
                          Text(
                            mine
                                ? house
                                : tr('{0} · só quem lançou muda', [house]),
                            style: muted(12),
                          ),
                      ],
                    ),
                  ),
                  if (row != null)
                    RoundCheck(
                      value: f.isPaidIn(month),
                      tooltip: tr('Parcela paga'),
                      onChanged: mine ? (_) => save(f.togglePaid(month)) : null,
                    ),
                  if (mine)
                    GhostIconButton(
                      icon: SpendleIcons.gear,
                      tooltip: tr('Editar financiamento'),
                      onPressed: () =>
                          editFinancing(context, ref, month: month, current: f),
                    ),
                  if (mine)
                    GhostIconButton(
                      icon: SpendleIcons.trash,
                      tooltip: tr('Excluir'),
                      onPressed: () async {
                        if (await confirmDelete(context, f.name) &&
                            context.mounted) {
                          await runGuarded(
                            context,
                            () => repo.financings.delete(f.id),
                          );
                        }
                      },
                    ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 6),
                    if (row != null)
                      fact(
                        tr('Parcela deste mês'),
                        formatCents(row.paymentCents),
                      ),
                    fact(
                      tr('Saldo devedor'),
                      formatCents(plan.balanceAfter(month)),
                    ),
                    if (last != null && plan.remainingAfter(month) > 0)
                      fact(
                        tr('Faltam'),
                        tr('{0} parcelas, até {1}', [
                          plan.remainingAfter(month),
                          last.shortLabel().replaceAll(' | ', ' '),
                        ]),
                      ),
                    if (saved > 0)
                      fact(tr('Juros economizados'), formatCents(saved)),
                    for (final (i, e) in f.extraPayments.indexed)
                      _ExtraLine(
                        extra: e,
                        onRemove: () async {
                          if (await confirmDelete(
                                context,
                                tr('amortização de {0}', [
                                  formatCents(e.amountCents),
                                ]),
                              ) &&
                              context.mounted) {
                            await save(f.removeExtraAt(i));
                          }
                        },
                      ),
                    const SizedBox(height: 10),
                    if (mine && plan.balanceAfter(month) > 0)
                      PillButton(
                        label: tr('Amortizar'),
                        onPressed: () async {
                          final updated = await showAmortizeDialog(
                            context,
                            financing: f,
                            month: row == null && month.isBefore(f.firstMonth)
                                ? f.firstMonth
                                : month,
                          );
                          if (updated != null) await save(updated);
                        },
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ExtraLine extends StatelessWidget {
  const _ExtraLine({required this.extra, required this.onRemove});

  final ExtraPayment extra;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return Row(
      children: [
        Expanded(
          child: Text(
            tr('Amortização em {0}: {1} ({2})', [
              extra.month.shortLabel().replaceAll(' | ', ' '),
              formatCents(extra.amountCents),
              extra.mode == ExtraPaymentMode.term ? tr('prazo') : tr('parcela'),
            ]),
            style: TextStyle(
              color: c.text.withValues(alpha: 0.7),
              fontSize: 12,
            ),
          ),
        ),
        GhostIconButton(
          icon: SpendleIcons.x,
          tooltip: tr('Remover amortização'),
          size: 26,
          onPressed: onRemove,
        ),
      ],
    );
  }
}

/// "9,5%" ou "0,79%" (sem zeros sobrando).
String formatPercent(double value) {
  var s = value.toStringAsFixed(4);
  s = s.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  return '${s.replaceAll('.', ',')}%';
}

double? _parsePercent(String text) {
  final t = text.trim().replaceAll('%', '').replaceAll(',', '.');
  if (t.isEmpty) return 0;
  final v = double.tryParse(t);
  return v == null || v < 0 || v > 100 ? null : v;
}

/// "03/2027" para um mês.
String formatMonthField(YearMonth m) =>
    '${m.month.toString().padLeft(2, '0')}/${m.year}';

YearMonth? parseMonthField(String text) {
  final match = RegExp(r'^(\d{1,2})/(\d{4})$').firstMatch(text.trim());
  if (match == null) return null;
  final month = int.parse(match.group(1)!);
  final year = int.parse(match.group(2)!);
  if (month < 1 || month > 12 || year < 1900 || year > 2200) return null;
  return YearMonth(year, month);
}

/// Formata mm/aaaa enquanto digita.
class MonthInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    var digits = newValue.text.replaceAll(RegExp(r'\D'), '');
    if (digits.length > 6) digits = digits.substring(0, 6);
    final text = digits.length > 2
        ? '${digits.substring(0, 2)}/${digits.substring(2)}'
        : digits;
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}

/// Cria ou edita um financiamento e salva.
Future<void> editFinancing(
  BuildContext context,
  WidgetRef ref, {
  required YearMonth month,
  Financing? current,
  String name = '',
}) async {
  final result = await showSpendleDialog<Financing>(
    context,
    width: 460,
    builder: (_) => _FinancingForm(current: current, month: month, name: name),
  );
  if (result == null || !context.mounted) return;
  await runGuarded(
    context,
    () => ref.read(repositoryProvider).financings.upsert(result),
  );
}

class _FinancingForm extends StatefulWidget {
  const _FinancingForm({
    required this.current,
    required this.month,
    this.name = '',
  });

  final Financing? current;
  final YearMonth month;

  /// Nome já digitado em outro lugar (o painel de despesa nova).
  final String name;

  @override
  State<_FinancingForm> createState() => _FinancingFormState();
}

class _FinancingFormState extends State<_FinancingForm> {
  late final Financing? _f = widget.current;
  late final _name = TextEditingController(text: _f?.name ?? widget.name);
  late final _value = TextEditingController(
    text: formatCents(_f?.principalCents ?? 0),
  );
  late final _rate = TextEditingController(
    text: _f == null ? '' : formatPercent(_f!.ratePercent).replaceAll('%', ''),
  );
  late final _term = TextEditingController(
    text: _f == null ? '' : '${_f!.termMonths}',
  );
  late final _first = TextEditingController(
    text: formatMonthField(_f?.firstMonth ?? widget.month),
  );
  late RatePeriod _period = _f?.ratePeriod ?? RatePeriod.year;
  late AmortizationSystem _system = _f?.system ?? AmortizationSystem.price;

  int get _principal => parseCents(_value.text);
  double? get _ratePct => _parsePercent(_rate.text);
  int? get _months {
    final n = int.tryParse(_term.text.trim());
    return n == null || n < 1 || n > 600 ? null : n;
  }

  YearMonth? get _firstMonth => parseMonthField(_first.text);

  bool get _valid =>
      _principal > 0 &&
      _ratePct != null &&
      _months != null &&
      _firstMonth != null;

  Financing? _build() {
    if (!_valid) return null;
    final base =
        _f ??
        Financing(
          id: newId(),
          name: '',
          principalCents: 0,
          ratePercent: 0,
          firstMonth: _firstMonth!,
          termMonths: 1,
        );
    return base.copyWith(
      name: _name.text.trim().isEmpty ? tr('Financiamento') : _name.text.trim(),
      principalCents: _principal,
      ratePercent: _ratePct,
      ratePeriod: _period,
      system: _system,
      termMonths: _months,
      firstMonth: _firstMonth,
    );
  }

  String _info() {
    if (_principal <= 0) return tr('Informe o valor financiado');
    if (_ratePct == null) return tr('Informe a taxa de juros (ex.: 9,5)');
    if (_months == null) return tr('Informe o prazo em meses (1 a 600)');
    if (_firstMonth == null) return tr('Informe o mês da 1ª parcela (mm/aaaa)');
    final plan = _build()!.plan;
    if (plan.rows.isEmpty) return '';
    final first = plan.rows.first.paymentCents;
    final last = plan.rows.last;
    final parcela = _system == AmortizationSystem.price
        ? tr('1ª parcela: {0}', [formatCents(first)])
        : tr('1ª parcela: {0}, caindo até {1}', [
            formatCents(first),
            formatCents(last.paymentCents),
          ]);
    return tr('{0}\nÚltima: {1}\nJuros no total{2}: {3}', [
      parcela,
      last.month.longLabel(),
      _f?.extraPayments.isNotEmpty ?? false ? tr(' (com as amortizações)') : '',
      formatCents(plan.totalInterestCents),
    ]);
  }

  @override
  void dispose() {
    for (final c in [_name, _value, _rate, _term, _first]) {
      c.dispose();
    }
    super.dispose();
  }

  void _ok() {
    final f = _build();
    if (f == null) {
      setState(() {});
      return;
    }
    Navigator.of(context).pop(f);
  }

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    void changed(String _) => setState(() {});
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DialogLabel(
          widget.current == null
              ? tr('Novo financiamento')
              : tr('Editar financiamento'),
        ),
        const SizedBox(height: 8),
        DialogLabel(tr('Nome (ex.: Apartamento, Carro):'), size: 14),
        PillTextField(
          controller: _name,
          autofocus: widget.current == null,
          hint: tr('Apartamento'),
          onChanged: changed,
        ),
        const SizedBox(height: 14),
        InfoLabel(
          tr('Valor financiado (sem a entrada):'),
          info: tr(
            'Quanto o banco emprestou: o preço do bem menos a entrada que você deu. Aparece no contrato como "valor financiado".',
          ),
        ),
        PillTextField(
          controller: _value,
          error: _principal <= 0,
          keyboardType: TextInputType.number,
          inputFormatters: [MoneyInputFormatter()],
          onChanged: changed,
        ),
        const SizedBox(height: 14),
        InfoLabel(
          tr('Taxa de juros (%):'),
          info: tr(
            'Está no contrato ou no app do banco, como "taxa de juros" (ex.: 9,5% ao ano ou 0,79% ao mês). Escolha ao lado se ela é ao ano ou ao mês.',
          ),
        ),
        Row(
          children: [
            Expanded(
              child: PillTextField(
                controller: _rate,
                hint: '9,5',
                error: _ratePct == null,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9,.]')),
                ],
                onChanged: changed,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: PillDropdown<RatePeriod>(
                label: _period.label,
                items: [for (final p in RatePeriod.values) (p, p.label)],
                onSelected: (p) => setState(() => _period = p),
                isSelected: (p) => p == _period,
                height: 40,
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  InfoLabel(
                    tr('Prazo (meses):'),
                    info: tr(
                      'Quantas parcelas no total. Por exemplo, 30 anos são 360 meses.',
                    ),
                  ),
                  PillTextField(
                    controller: _term,
                    hint: '360',
                    error: _months == null,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    onChanged: changed,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  InfoLabel(
                    tr('1ª parcela:'),
                    info: tr('O mês em que vence a primeira parcela.'),
                  ),
                  PillTextField(
                    controller: _first,
                    hint: 'mm/aaaa',
                    error: _firstMonth == null,
                    keyboardType: TextInputType.number,
                    inputFormatters: [MonthInputFormatter()],
                    onChanged: changed,
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        MoreOptions(
          initiallyOpen: _f?.system == AmortizationSystem.sac,
          children: [
            InfoLabel(
              tr('Tipo de parcela:'),
              info: tr(
                'Se todas as parcelas têm o mesmo valor, é Price (comum em carros). Se a parcela começa maior e cai um pouco todo mês, é SAC (comum em imóveis). Está no contrato como "sistema de amortização". Na dúvida, deixe parcela fixa.',
              ),
            ),
            PillDropdown<AmortizationSystem>(
              label: _system.label,
              items: [for (final s in AmortizationSystem.values) (s, s.label)],
              onSelected: (s) => setState(() => _system = s),
              isSelected: (s) => s == _system,
              height: 40,
            ),
          ],
        ),
        const SizedBox(height: 14),
        Text(
          _info(),
          textAlign: TextAlign.center,
          style: TextStyle(
            color: _valid ? c.text : SpendleColors.danger,
            fontSize: 13,
            height: 1.5,
          ),
        ),
        DialogActions(onOk: _ok, okEnabled: _valid),
      ],
    );
  }
}

/// Diálogo "Amortizar": valor, mês e se reduz o prazo ou a parcela, com a
/// prévia do efeito. Devolve o financiamento com a amortização incluída.
Future<Financing?> showAmortizeDialog(
  BuildContext context, {
  required Financing financing,
  required YearMonth month,
}) {
  return showSpendleDialog<Financing>(
    context,
    width: 440,
    builder: (_) => _AmortizeForm(financing: financing, month: month),
  );
}

class _AmortizeForm extends StatefulWidget {
  const _AmortizeForm({required this.financing, required this.month});

  final Financing financing;
  final YearMonth month;

  @override
  State<_AmortizeForm> createState() => _AmortizeFormState();
}

class _AmortizeFormState extends State<_AmortizeForm> {
  final _value = TextEditingController(text: formatCents(0));
  late final _when = TextEditingController(
    text: formatMonthField(widget.month),
  );
  ExtraPaymentMode _mode = ExtraPaymentMode.term;

  Financing get _f => widget.financing;
  int get _cents => parseCents(_value.text);
  YearMonth? get _monthValue {
    final m = parseMonthField(_when.text);
    final last = _f.plan.lastMonth;
    if (m == null || last == null) return null;
    if (m.isBefore(_f.firstMonth) || m.isAfter(last)) return null;
    return m;
  }

  bool get _valid => _cents > 0 && _monthValue != null;

  Financing? get _result => _valid
      ? _f.addExtra(
          ExtraPayment(month: _monthValue!, amountCents: _cents, mode: _mode),
        )
      : null;

  String _info() {
    if (_cents <= 0) return tr('Informe o valor da amortização');
    if (_monthValue == null) {
      return tr('Informe um mês entre {0} e {1}', [
        formatMonthField(_f.firstMonth),
        formatMonthField(_f.plan.lastMonth ?? _f.firstMonth),
      ]);
    }
    final before = _f.plan;
    final after = _result!.plan;
    final savedNow = before.totalInterestCents - after.totalInterestCents;
    final m = _monthValue!;
    final next = after.rowFor(m.next);
    final lines = <String>[
      tr('Saldo devedor depois: {0}', [formatCents(after.balanceAfter(m))]),
      if (next == null)
        tr('O financiamento fica quitado')
      else if (_mode == ExtraPaymentMode.term)
        tr('Termina em {0} ({1} parcelas a menos)', [
          after.lastMonth!.longLabel(),
          before.installmentCount - after.installmentCount,
        ])
      else
        tr('Próxima parcela: {0} (era {1})', [
          formatCents(next.paymentCents),
          formatCents(before.rowFor(m.next)?.paymentCents ?? 0),
        ]),
      tr('Juros economizados: {0}', [formatCents(savedNow)]),
    ];
    return lines.join('\n');
  }

  @override
  void dispose() {
    _value.dispose();
    _when.dispose();
    super.dispose();
  }

  void _ok() {
    final r = _result;
    if (r == null) {
      setState(() {});
      return;
    }
    Navigator.of(context).pop(r);
  }

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    void changed(String _) => setState(() {});
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DialogLabel(tr('Amortizar {0}', [_f.name])),
        const SizedBox(height: 8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              flex: 3,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DialogLabel(tr('Valor:'), size: 14),
                  PillTextField(
                    controller: _value,
                    autofocus: true,
                    error: _cents <= 0,
                    keyboardType: TextInputType.number,
                    inputFormatters: [MoneyInputFormatter()],
                    onChanged: changed,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DialogLabel(tr('Mês:'), size: 14),
                  PillTextField(
                    controller: _when,
                    hint: 'mm/aaaa',
                    error: _monthValue == null,
                    keyboardType: TextInputType.number,
                    inputFormatters: [MonthInputFormatter()],
                    onChanged: changed,
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        DialogLabel(tr('O que reduzir:'), size: 14),
        Row(
          children: [
            for (final (i, m) in ExtraPaymentMode.values.indexed) ...[
              if (i > 0) const SizedBox(width: 10),
              Expanded(
                child: PillButton(
                  label: m == ExtraPaymentMode.term
                      ? tr('O prazo')
                      : tr('A parcela'),
                  primary: _mode == m,
                  onPressed: () => setState(() => _mode = m),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 14),
        Text(
          _info(),
          textAlign: TextAlign.center,
          style: TextStyle(
            color: _valid ? c.text : SpendleColors.danger,
            fontSize: 13,
            height: 1.5,
          ),
        ),
        DialogActions(onOk: _ok, okEnabled: _valid, okLabel: tr('Amortizar')),
      ],
    );
  }
}
