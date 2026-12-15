import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/benefit_payments.dart';
import '../../core/i18n.dart';
import '../../core/labor_benefits.dart';
import '../../core/money.dart';
import '../../core/year_month.dart';
import '../../data/models/models.dart';
import '../../state/providers.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/secondary_screen.dart';
import '../../ui/widgets/spendle_widgets.dart';

/// "Férias e 13º": a pessoa lança as férias e o 13º que vai receber e vê o
/// líquido estimado (com INSS e IR do ano) e em que mês cada valor cai. Os
/// valores entram na renda do mês, junto do salário.
class BenefitsScreen extends ConsumerWidget {
  const BenefitsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = SpendleColors.of(context);
    final month = ref.watch(selectedMonthProvider);
    final list = ref.watch(salaryBenefitsProvider);
    final unavailable = ref.watch(salaryBenefitsUnavailableProvider);

    return SecondaryScreen(
      title: tr('Férias e 13º'),
      body: AsyncBody(
        value: list,
        builder: (items) {
          final sorted = [...items]..sort(_byDate);
          final payments = benefitPayments(items);
          return SquareArea(
            empty: unavailable
                ? tr('Férias e 13º ainda não ativados')
                : tr('Nenhuma férias ou 13º'),
            emptyArt: SpendleArt.welcome,
            emptyHint: unavailable
                ? tr(
                    'Aplique a migração 0011_ferias_13.sql no Supabase para usar esta tela.',
                  )
                : tr(
                    'Use o + para lançar suas férias ou seu 13º. O Spendle calcula o líquido e soma na renda do mês em que o dinheiro cai.',
                  ),
            rows: [
              for (final b in sorted)
                BenefitCard(key: ValueKey(b.id), benefit: b, all: items),
            ],
            footer: Row(
              children: [
                Expanded(
                  child: Labeled(
                    label: tr('Cai em {0}', [month.longLabel()]),
                    child: ValuePill(
                      cents: benefitIncomeIn(payments, month),
                      width: 150,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: CircleIconButton(
                    icon: SpendleIcons.plus,
                    size: 32,
                    tooltip: tr('Lançar férias ou 13º'),
                    onPressed: unavailable
                        ? () => ScaffoldMessenger.maybeOf(context)
                              ?.showSnackBar(
                                SnackBar(
                                  content: Text(
                                    tr(
                                      'Férias e 13º ainda não foram ativados no servidor do Spendle.',
                                    ),
                                  ),
                                ),
                              )
                        : () => showPillMenu(
                            context,
                            items: [
                              (
                                tr('Férias'),
                                null,
                                () => editBenefit(
                                  context,
                                  ref,
                                  kind: SalaryBenefitKind.vacation,
                                  month: month,
                                  all: items,
                                ),
                              ),
                              (
                                tr('13º salário'),
                                null,
                                () => editBenefit(
                                  context,
                                  ref,
                                  kind: SalaryBenefitKind.thirteenth,
                                  month: month,
                                  all: items,
                                ),
                              ),
                            ],
                          ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
      trailing: [
        if (unavailable)
          Tooltip(
            message: tr('Aplique a migração 0011 no Supabase'),
            child: Icon(Icons.info_outline, color: c.text, size: 20),
          ),
      ],
    );
  }

  static int _byDate(SalaryBenefit a, SalaryBenefit b) =>
      _sortDate(a).compareTo(_sortDate(b));

  static DateTime _sortDate(SalaryBenefit b) => b.isVacation
      ? (b.startDate ?? DateTime(2100))
      : DateTime(b.year ?? 2100, 11, 30);
}

/// Cartão de férias ou de 13º na lista, com a conta aberta.
class BenefitCard extends ConsumerWidget {
  const BenefitCard({super.key, required this.benefit, required this.all});

  final SalaryBenefit benefit;

  /// Todos os registros: o 13º precisa saber se o adiantamento veio com as
  /// férias.
  final List<SalaryBenefit> all;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = SpendleColors.of(context);
    final b = benefit;
    final repo = ref.read(repositoryProvider);

    TextStyle muted([double size = 13]) =>
        TextStyle(color: c.text.withValues(alpha: 0.7), fontSize: size);

    Widget fact(
      String label,
      int cents, {
      bool minus = false,
      bool bold = false,
    }) => Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: bold
                  ? TextStyle(
                      color: c.text,
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                    )
                  : muted(),
            ),
          ),
          const SizedBox(width: 12),
          Text(
            '${minus && cents > 0 ? '- ' : ''}${formatCents(cents)}',
            textAlign: TextAlign.right,
            style: TextStyle(
              color: c.text,
              fontSize: bold ? 16 : 14,
              fontWeight: bold ? FontWeight.bold : FontWeight.w600,
            ),
          ),
        ],
      ),
    );

    final String title;
    final String subtitle;
    final List<Widget> facts;
    String? note;
    if (b.isVacation) {
      final v = vacationCalcOf(b);
      final start = b.startDate;
      title = start == null
          ? tr('Férias')
          : tr('Férias de {0}', [formatBrDate(start)]);
      subtitle = [
        tr('{0} dias de descanso', [b.days]),
        if (b.soldDays > 0) tr('{0} vendidos', [b.soldDays]),
        if (v != null) tr('cai em {0}', [formatBrDate(v.paymentDate)]),
      ].join(' · ');
      facts = v == null
          ? const []
          : [
              fact(tr('Férias ({0} dias)', [b.days]), v.vacationCents),
              fact(tr('1/3 das férias'), v.thirdCents),
              if (v.soldCents > 0)
                fact(
                  tr('Abono ({0} dias vendidos) + 1/3', [b.soldDays]),
                  v.soldCents + v.soldThirdCents,
                ),
              if (v.advance13thCents > 0)
                fact(tr('Adiantamento do 13º'), v.advance13thCents),
              fact(tr('INSS'), v.inssCents, minus: true),
              fact(tr('Imposto de Renda'), v.irrfCents, minus: true),
              fact(tr('Líquido'), v.netCents, bold: true),
            ];
      note = v == null
          ? tr(
              'Os dias de férias são pagos antes, então o salário que cobre esses dias vem menor.',
            )
          : tr(
              'Esses dias já vêm nas férias, então o salário vem menor em {0}.',
              [
                [
                  for (final MapEntry(key: m, value: d)
                      in v.daysByMonth.entries)
                    tr('{0} ({1} dias)', [m.longLabel(), d]),
                ].join(tr(' e ')),
              ],
            );
      if (v != null && !v.tables.isExactFor(v.year)) {
        note =
            '$note ${tr('Conta feita com as tabelas de {0}.', [v.tables.year])}';
      }
    } else {
      final t = thirteenthCalcOf(b, all);
      title = tr('13º salário de {0}', [b.year ?? '']);
      subtitle = tr('{0}/12 avos', [b.months]);
      facts = t == null
          ? const []
          : [
              fact(tr('13º bruto'), t.grossCents),
              fact(
                t.firstWithVacation
                    ? tr('1ª parcela (veio com as férias)')
                    : tr('1ª parcela em {0}', [t.firstMonth.longLabel()]),
                t.firstCents,
              ),
              fact(tr('INSS'), t.inssCents, minus: true),
              fact(tr('Imposto de Renda'), t.irrfCents, minus: true),
              fact(
                tr('2ª parcela em {0}', [t.secondMonth.longLabel()]),
                t.secondCents,
              ),
              fact(tr('Líquido'), t.netCents, bold: true),
            ];
      if (t != null && !t.tables.isExactFor(t.year)) {
        note = tr('Conta feita com as tabelas de {0}.', [t.tables.year]);
      }
    }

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
                          title,
                          style: TextStyle(
                            color: c.text,
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(subtitle, style: muted(12)),
                      ],
                    ),
                  ),
                  GhostIconButton(
                    icon: SpendleIcons.pencil,
                    tooltip: tr('Editar'),
                    onPressed: () => editBenefit(
                      context,
                      ref,
                      kind: b.kind,
                      month: ref.read(selectedMonthProvider),
                      all: all,
                      current: b,
                    ),
                  ),
                  GhostIconButton(
                    icon: SpendleIcons.trash,
                    tooltip: tr('Excluir'),
                    onPressed: () async {
                      if (await confirmDelete(context, title) &&
                          context.mounted) {
                        await runGuarded(
                          context,
                          () => repo.salaryBenefits.delete(b.id),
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
                    ...facts,
                    if (note != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(note, style: muted(12)),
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

/// Abre o formulário de férias ou 13º e salva o resultado.
Future<void> editBenefit(
  BuildContext context,
  WidgetRef ref, {
  required SalaryBenefitKind kind,
  required YearMonth month,
  required List<SalaryBenefit> all,
  SalaryBenefit? current,
}) async {
  final result = await showSpendleDialog<SalaryBenefit>(
    context,
    width: 460,
    builder: (_) =>
        BenefitForm(kind: kind, month: month, all: all, current: current),
  );
  if (result == null || !context.mounted) return;
  await runGuarded(
    context,
    () => ref.read(repositoryProvider).salaryBenefits.upsert(result),
  );
}

/// Formulário de férias ou 13º, com o líquido calculado enquanto digita.
class BenefitForm extends StatefulWidget {
  const BenefitForm({
    super.key,
    required this.kind,
    required this.month,
    required this.all,
    this.current,
  });

  final SalaryBenefitKind kind;
  final YearMonth month;
  final List<SalaryBenefit> all;
  final SalaryBenefit? current;

  @override
  State<BenefitForm> createState() => _BenefitFormState();
}

class _BenefitFormState extends State<BenefitForm> {
  late final SalaryBenefit? _b = widget.current;

  /// Sem registro, repete o salário e os dependentes do último lançado.
  late final SalaryBenefit? _last = widget.all.isEmpty ? null : widget.all.last;

  bool get _vacation => widget.kind == SalaryBenefitKind.vacation;

  late final _salary = TextEditingController(
    text: formatCents(_b?.monthlyCents ?? _last?.monthlyCents ?? 0),
  );
  late final _variable = TextEditingController(
    text: formatCents(_b?.variableAvgCents ?? _last?.variableAvgCents ?? 0),
  );
  late final _dependents = TextEditingController(
    text: '${_b?.dependents ?? _last?.dependents ?? 0}',
  );
  late final _start = TextEditingController(
    text: _b?.startDate == null ? '' : formatBrDate(_b!.startDate!),
  );
  late final _days = TextEditingController(text: '${_b?.days ?? 30}');
  late final _sold = TextEditingController(text: '${_b?.soldDays ?? 0}');
  late bool _advance = _b?.advance13th ?? false;
  late final _year = TextEditingController(
    text: '${_b?.year ?? widget.month.year}',
  );
  late final _admission = TextEditingController(
    text: (_b?.admissionDate ?? _lastAdmission) == null
        ? ''
        : formatBrDate((_b?.admissionDate ?? _lastAdmission)!),
  );
  late final _months = TextEditingController(text: '${_b?.months ?? 12}');
  late final _first = TextEditingController(
    text: _b?.firstInstallmentCents == null
        ? ''
        : formatCents(_b!.firstInstallmentCents!),
  );

  DateTime? get _lastAdmission =>
      widget.all.map((b) => b.admissionDate).whereType<DateTime>().lastOrNull;

  int get _salaryCents => parseCents(_salary.text);
  int get _variableCents => parseCents(_variable.text);
  int? _intIn(TextEditingController c, int min, int max) {
    final n = int.tryParse(c.text.trim());
    return n == null || n < min || n > max ? null : n;
  }

  int? get _deps => _intIn(_dependents, 0, 20);
  DateTime? get _startDate => parseBrDate(_start.text);
  int? get _restDays => _intIn(_days, 1, 30);
  int? get _soldDays {
    final n = _intIn(_sold, 0, 10);
    final d = _restDays;
    if (n == null || d == null || n + d > 30) return null;
    return n;
  }

  int? get _yearValue => _intIn(_year, 2000, 2100);
  DateTime? get _admissionDate =>
      _admission.text.trim().isEmpty ? null : parseBrDate(_admission.text);
  bool get _admissionOk =>
      _admission.text.trim().isEmpty || _admissionDate != null;
  int? get _monthsValue => _intIn(_months, 1, 12);

  /// 1ª parcela recebida; vazio ou zero = o app calcula.
  int? get _firstCents {
    final v = _first.text.trim().isEmpty ? 0 : parseCents(_first.text);
    return v > 0 ? v : null;
  }

  bool get _valid {
    if (_salaryCents <= 0 || _deps == null) return false;
    if (_vacation) {
      return _startDate != null && _restDays != null && _soldDays != null;
    }
    return _yearValue != null && _monthsValue != null && _admissionOk;
  }

  SalaryBenefit? _build() {
    if (!_valid) return null;
    final base = _b ?? SalaryBenefit(id: newId(), kind: widget.kind);
    return SalaryBenefit(
      id: base.id,
      kind: widget.kind,
      monthlyCents: _salaryCents,
      variableAvgCents: _variableCents,
      dependents: _deps!,
      startDate: _vacation ? _startDate : null,
      days: _vacation ? _restDays! : 30,
      soldDays: _vacation ? _soldDays! : 0,
      advance13th: _vacation && _advance,
      year: _vacation ? null : _yearValue,
      months: _vacation ? 12 : _monthsValue!,
      admissionDate: _vacation ? null : _admissionDate,
      firstInstallmentCents: _vacation ? null : _firstCents,
    );
  }

  /// Ao digitar a admissão, sugere os meses do 13º daquele ano.
  void _admissionChanged(String _) {
    final adm = _admissionDate;
    final year = _yearValue;
    if (adm != null && year != null) {
      _months.text = '${monthsFor13th(adm, year).clamp(1, 12)}';
    }
    setState(() {});
  }

  String _info() {
    if (_salaryCents <= 0) return tr('Informe o salário bruto');
    if (_deps == null) return tr('Dependentes: de 0 a 20');
    if (_vacation) {
      if (_startDate == null) {
        return tr('Informe o início das férias (dd/mm/aaaa)');
      }
      if (_restDays == null) return tr('Dias de descanso: de 1 a 30');
      if (_soldDays == null) {
        return tr('Dias vendidos: até 10, e descanso + vendidos até 30');
      }
      final v = vacationCalcOf(_build()!)!;
      return tr('Cai em {0}: {1} líquido\nINSS {2} · IR {3}', [
        formatBrDate(v.paymentDate),
        formatCents(v.netCents),
        formatCents(v.inssCents),
        formatCents(v.irrfCents),
      ]);
    }
    if (_yearValue == null) return tr('Informe o ano');
    if (!_admissionOk) return tr('Data de admissão inválida (dd/mm/aaaa)');
    if (_monthsValue == null) return tr('Meses trabalhados: de 1 a 12');
    final b = _build()!;
    final others = widget.all.where((x) => x.id != b.id).toList();
    final t = thirteenthCalcOf(b, [...others, b])!;
    return tr('1ª parcela: {0} em {1}\n2ª parcela: {2} em {3}', [
      formatCents(t.firstCents),
      t.firstMonth.longLabel(),
      formatCents(t.secondCents),
      t.secondMonth.longLabel(),
    ]);
  }

  @override
  void dispose() {
    for (final c in [
      _salary,
      _variable,
      _dependents,
      _start,
      _days,
      _sold,
      _year,
      _admission,
      _months,
      _first,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  void _ok() {
    final b = _build();
    if (b == null) {
      setState(() {});
      return;
    }
    Navigator.of(context).pop(b);
  }

  Widget _numberField(
    String label,
    TextEditingController controller, {
    required bool error,
    String? hint,
    List<TextInputFormatter>? formatters,
    ValueChanged<String>? onChanged,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      DialogLabel(label, size: 14),
      PillTextField(
        controller: controller,
        hint: hint,
        error: error,
        keyboardType: TextInputType.number,
        inputFormatters: formatters ?? [FilteringTextInputFormatter.digitsOnly],
        onChanged: onChanged ?? (_) => setState(() {}),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    void changed(String _) => setState(() {});
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DialogLabel(
          _vacation
              ? (widget.current == null
                    ? tr('Lançar férias')
                    : tr('Editar férias'))
              : (widget.current == null
                    ? tr('Lançar 13º salário')
                    : tr('Editar 13º salário')),
        ),
        const SizedBox(height: 8),
        DialogLabel(tr('Salário bruto (antes dos descontos):'), size: 14),
        PillTextField(
          controller: _salary,
          error: _salaryCents <= 0,
          keyboardType: TextInputType.number,
          inputFormatters: [MoneyInputFormatter()],
          onChanged: changed,
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DialogLabel(tr('Média de extras:'), size: 14),
                  PillTextField(
                    controller: _variable,
                    keyboardType: TextInputType.number,
                    inputFormatters: [MoneyInputFormatter()],
                    onChanged: changed,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _numberField(
                tr('Dependentes no IR:'),
                _dependents,
                error: _deps == null,
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (_vacation) ...[
          _numberField(
            tr('Início das férias:'),
            _start,
            error: _startDate == null,
            hint: 'dd/mm/aaaa',
            formatters: [DateInputFormatter()],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _numberField(
                  tr('Dias de descanso:'),
                  _days,
                  error: _restDays == null,
                  hint: '30',
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _numberField(
                  tr('Dias vendidos:'),
                  _sold,
                  error: _soldDays == null,
                  hint: '0',
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              RoundCheck(
                value: _advance,
                onChanged: (v) => setState(() => _advance = v),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  tr('Receber o adiantamento do 13º junto'),
                  style: TextStyle(color: c.text, fontSize: 14),
                ),
              ),
            ],
          ),
        ] else ...[
          Row(
            children: [
              Expanded(
                child: _numberField(
                  tr('Ano:'),
                  _year,
                  error: _yearValue == null,
                  hint: '${widget.month.year}',
                  onChanged: _admissionChanged,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _numberField(
                  tr('Meses no ano:'),
                  _months,
                  error: _monthsValue == null,
                  hint: '12',
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _numberField(
            tr('Admissão (opcional):'),
            _admission,
            error: !_admissionOk,
            hint: 'dd/mm/aaaa',
            formatters: [DateInputFormatter()],
            onChanged: _admissionChanged,
          ),
          const SizedBox(height: 14),
          DialogLabel(tr('1ª parcela recebida (opcional):'), size: 14),
          PillTextField(
            controller: _first,
            hint: tr('o app calcula'),
            keyboardType: TextInputType.number,
            inputFormatters: [MoneyInputFormatter()],
            onChanged: changed,
          ),
        ],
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
        Text(
          tr('Estimativa com as tabelas de INSS e IR do ano.'),
          textAlign: TextAlign.center,
          style: TextStyle(color: c.text.withValues(alpha: 0.6), fontSize: 12),
        ),
        DialogActions(onOk: _ok, okEnabled: _valid),
      ],
    );
  }
}
