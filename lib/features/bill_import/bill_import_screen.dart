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
import '../notifications/purchase_parser.dart' show matchCardId;
import '../tutorial/tutorial.dart';
import 'bill_import.dart';
import 'bill_parser.dart';
import 'shared_file.dart';

/// Importar a fatura que o banco exporta (CSV, OFX, Excel ou PDF).
///
/// O arquivo chega pelo botão "Escolher arquivo" ou pelo "Compartilhar" do
/// app do banco (Android). A tela mostra cada compra da fatura, já marcada
/// como avulso ou como a parcela X de Y, e o usuário escolhe o cartão, a
/// fatura e o que entra. O que parece já estar no Spendle (lançado à mão ou
/// pelas notificações) vem desmarcado. Pagamentos e estornos ficam de fora.
class BillImportScreen extends ConsumerStatefulWidget {
  const BillImportScreen({super.key, this.file, this.pick = pickBillFile});

  /// Arquivo que já chegou (pelo "Compartilhar").
  final PickedFile? file;

  /// Seletor de arquivos (trocado nos testes).
  final Future<PickedFile?> Function() pick;

  @override
  ConsumerState<BillImportScreen> createState() => _BillImportScreenState();
}

class _BillImportScreenState extends ConsumerState<BillImportScreen> {
  PickedFile? _file;
  BillFile? _bill;
  String? _error;

  String? _cardId;
  YearMonth? _month;
  bool _monthChosen = false;
  List<ImportItem> _items = [];

  /// Mudanças feitas à mão, por linha, que valem mesmo trocando o cartão ou
  /// a fatura (o que fica marcado é recalculado).
  final _edits = <BillLine, ImportItem>{};
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    if (widget.file != null) _open(widget.file!);
  }

  SpendleData? get _data => ref.read(spendleDataProvider).value;

  SpendleCard? get _card =>
      _data?.cards.where((c) => c.id == _cardId).firstOrNull;

  int get _closingDay =>
      _data?.closingDayFor(_cardId, companyId: _card?.companyId) ?? 1;

  Future<void> _choose() async {
    PickedFile? file;
    try {
      file = await widget.pick();
    } catch (_) {
      file = null;
    }
    if (file != null && mounted) _open(file);
  }

  void _open(PickedFile file) {
    setState(() {
      _file = file;
      _bill = null;
      _error = null;
      _edits.clear();
      _monthChosen = false;
    });
    if (file.tooBig || file.bytes.length > maxBillFileBytes) {
      setState(() => _error = tr('O arquivo é grande demais para uma fatura.'));
      return;
    }
    try {
      final bill = parseBillFile(file.bytes, fileName: file.name);
      final cards = _data?.cards ?? const <SpendleCard>[];
      _cardId =
          (bill.bank == null
              ? null
              : matchCardId(
                  bank: bill.bank!,
                  cards: [for (final c in cards) (c.id, c.name)],
                )) ??
          (cards.length == 1 ? cards.first.id : null);
      setState(() => _bill = bill);
      _rebuild();
    } on BillParseException catch (e) {
      setState(() => _error = tr(e.message));
    } catch (_) {
      setState(
        () => _error = tr('Não deu para ler este arquivo como uma fatura.'),
      );
    }
  }

  /// Refaz a lista para o cartão e a fatura escolhidos.
  void _rebuild() {
    final bill = _bill;
    final data = _data;
    if (bill == null) return;
    if (!_monthChosen) {
      _month =
          guessBillMonth(
            bill.lines,
            _closingDay,
            closingDate: bill.closingDate,
            dueDate: bill.dueDate,
          ) ??
          YearMonth.now();
    }
    final company = _card?.companyId;
    final fresh = buildImportItems(
      lines: bill.lines,
      billMonth: _month!,
      cardId: _cardId,
      expenses: data?.expensesOf(companyId: company) ?? const [],
      oneOffs: data?.oneOffsOf(companyId: company) ?? const [],
      newId: newId,
    );
    setState(() {
      _items = [
        for (final item in fresh)
          if (_edits[item.line] case final edit?)
            item.copyWith(
              name: edit.name,
              kind: edit.kind,
              installment: edit.installment,
              installments: edit.installments,
            )
          else
            item,
      ];
    });
  }

  void _update(ImportItem item, ImportItem Function(ImportItem) f) {
    final changed = f(item);
    _edits[item.line] = changed;
    setState(() {
      _items = [for (final i in _items) i.id == item.id ? changed : i];
    });
  }

  void _toggle(ImportItem item) => setState(() {
    _items = [
      for (final i in _items)
        i.id == item.id ? i.copyWith(selected: !i.selected) : i,
    ];
  });

  void _toggleAll() {
    final all = _items.every((i) => i.selected);
    setState(() {
      _items = [for (final i in _items) i.copyWith(selected: !all)];
    });
  }

  Future<void> _pickCard() async {
    final cards = _data?.cards ?? const <SpendleCard>[];
    final company = {
      for (final c in _data?.companies ?? const <Company>[]) c.id: c.name,
    };
    await showPillMenu(
      context,
      items: [
        for (final card in cards)
          (
            card.companyId == null
                ? card.name
                : '${card.name} · ${company[card.companyId] ?? ''}',
            SpendleIcons.card,
            () {
              _cardId = card.id;
              _rebuild();
            },
          ),
        (
          tr('Sem cartão'),
          null,
          () {
            _cardId = null;
            _rebuild();
          },
        ),
      ],
    );
  }

  void _moveMonth(int delta) {
    _month = _month!.addMonths(delta);
    _monthChosen = true;
    _rebuild();
  }

  Future<void> _openItem(ImportItem item) async {
    await showPillMenu(
      context,
      items: [
        (
          tr('Gasto avulso'),
          SpendleIcons.addMoney,
          () => _update(item, (i) => i.copyWith(kind: ImportKind.oneOff)),
        ),
        (tr('Parcelado'), SpendleIcons.card, () => _askInstallment(item)),
        (tr('Renomear'), SpendleIcons.pencil, () => _rename(item)),
      ],
    );
  }

  Future<void> _askInstallment(ImportItem item) async {
    final result = await showSpendleDialog<(int, int)>(
      context,
      builder: (_) => _InstallmentDialog(
        installment: item.installment ?? 1,
        installments: item.installments ?? 2,
        cents: item.cents,
      ),
    );
    if (result == null || !mounted) return;
    _update(
      item,
      (i) => i.copyWith(
        kind: ImportKind.installments,
        installment: result.$1,
        installments: result.$2,
      ),
    );
  }

  Future<void> _rename(ImportItem item) async {
    final name = await showTextDialog(
      context,
      title: tr('Nome da compra:'),
      initial: item.name,
    );
    if (name == null || name.trim().isEmpty || !mounted) return;
    _update(item, (i) => i.copyWith(name: name.trim()));
  }

  Future<void> _addAll() async {
    final chosen = _items.where((i) => i.selected).toList();
    if (chosen.isEmpty || _saving) return;
    final repo = ref.read(repositoryProvider);
    final company = _card?.companyId;
    var count = 0;
    setState(() => _saving = true);
    await runGuarded(context, () async {
      for (final item in chosen) {
        final record = recordForItem(
          item,
          id: newId(),
          billMonth: _month!,
          cardId: _cardId,
          companyId: company,
        );
        if (record is Expense) {
          await repo.expenses.upsert(record);
        } else {
          await repo.oneOffs.upsert(record as OneOffExpense);
        }
        count++;
      }
    });
    if (!mounted) return;
    setState(() => _saving = false);
    if (count == 0) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    Navigator.of(context).maybePop();
    messenger?.showSnackBar(
      SnackBar(
        content: Text(
          count == 1
              ? tr('1 compra da fatura entrou no Spendle.')
              : tr('{0} compras da fatura entraram no Spendle.', [count]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Os cartões e lançamentos podem chegar depois de a tela abrir.
    ref.listen(spendleDataProvider, (prev, next) {
      if (prev?.value == null && next.value != null && _file != null) {
        _open(_file!);
      }
    });
    final bill = _bill;
    return SecondaryScreen(
      title: tr('Importar fatura'),
      center: const SizedBox.shrink(),
      body: bill == null
          ? WithTip(tip: SpendleTip.billImport, child: _empty(context))
          : _review(context, bill),
    );
  }

  Widget _empty(BuildContext context) {
    final c = SpendleColors.of(context);
    final android = ref.watch(sharedFileBridgeProvider).supported;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: EmptyState(
            art: SpendleArt.receipt,
            title: _error ?? tr('Traga a fatura do banco'),
            hint: _error != null
                ? tr(
                    'Use o arquivo que o banco gera da fatura: CSV, OFX, Excel ou PDF.',
                  )
                : android
                ? tr(
                    'No app do banco, abra a fatura e compartilhe em CSV, OFX, Excel ou PDF. Mande para o Spendle ou salve e escolha o arquivo aqui.',
                  )
                : tr(
                    'Baixe a fatura em CSV, OFX, Excel ou PDF no app ou no site do banco e escolha o arquivo aqui.',
                  ),
          ),
        ),
        if (_error != null && _file != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              _file!.name,
              textAlign: TextAlign.center,
              style: TextStyle(color: c.muted, fontSize: 12),
            ),
          ),
        PillButton(
          label: tr('Escolher arquivo'),
          icon: SpendleIcons.receipt,
          bold: true,
          onPressed: _choose,
        ),
      ],
    );
  }

  Widget _review(BuildContext context, BillFile bill) {
    final c = SpendleColors.of(context);
    final chosen = _items.where((i) => i.selected).toList();
    final chosenCents = chosen.fold<int>(0, (s, i) => s + i.cents);
    final totalCents = _items.fold<int>(0, (s, i) => s + i.cents);
    final dupes = _items.where((i) => i.isDuplicate).length;
    final card = _card;
    final cards = _data?.cards ?? const <SpendleCard>[];
    final source = [
      ?bill.bank,
      switch (bill.format) {
        BillFormat.csv => 'CSV',
        BillFormat.ofx => 'OFX',
        BillFormat.xlsx => 'Excel',
        BillFormat.pdf => 'PDF',
      },
      ?_file?.name,
    ].join(' · ');

    Widget header(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(6, 10, 6, 6),
      child: Text(
        t,
        style: TextStyle(
          color: c.text,
          fontWeight: FontWeight.w700,
          fontSize: 13,
        ),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                source,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: c.muted, fontSize: 12),
              ),
            ),
            TextButton(
              onPressed: _choose,
              child: Text(
                tr('Trocar arquivo'),
                style: TextStyle(color: c.text, fontSize: 12),
              ),
            ),
          ],
        ),
        if (cards.isNotEmpty) ...[
          PillDropdownButton(
            label: card == null
                ? tr('Escolha o cartão desta fatura')
                : tr('Cartão: {0}', [card.name]),
            attention: card == null,
            onTap: _pickCard,
          ),
          const SizedBox(height: 8),
        ],
        _MonthRow(
          month: _month!,
          onPrevious: () => _moveMonth(-1),
          onNext: () => _moveMonth(1),
        ),
        const SizedBox(height: 4),
        Text(
          tr('{0} compras no arquivo, {1}', [
            _items.length,
            formatCents(totalCents),
          ]),
          textAlign: TextAlign.center,
          style: TextStyle(color: c.text, fontSize: 12),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.only(bottom: 12),
            children: [
              Row(
                children: [
                  Expanded(
                    child: header(
                      dupes == 0
                          ? tr('Compras da fatura')
                          : dupes == 1
                          ? tr(
                              'Compras da fatura (1 parece já estar no Spendle)',
                            )
                          : tr(
                              'Compras da fatura ({0} parecem já estar no Spendle)',
                              [dupes],
                            ),
                    ),
                  ),
                  TextButton(
                    onPressed: _toggleAll,
                    child: Text(
                      _items.every((i) => i.selected)
                          ? tr('Desmarcar todas')
                          : tr('Marcar todas'),
                      style: TextStyle(color: c.text, fontSize: 12),
                    ),
                  ),
                ],
              ),
              for (final item in _items)
                _ImportRow(
                  key: ValueKey(item.id),
                  item: item,
                  month: _month!,
                  onTap: () => _toggle(item),
                  onKind: () => _openItem(item),
                ),
              if (bill.credits.isNotEmpty) ...[
                header(tr('Ficam de fora (pagamentos e créditos)')),
                for (final l in bill.credits) _CreditRow(line: l),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),
        PillButton(
          label: chosen.isEmpty
              ? tr('Marque o que vai entrar')
              : chosen.length == 1
              ? tr('Adicionar 1 compra ({0})', [formatCents(chosenCents)])
              : tr('Adicionar {0} compras ({1})', [
                  chosen.length,
                  formatCents(chosenCents),
                ]),
          icon: SpendleIcons.plus,
          bold: true,
          onPressed: chosen.isEmpty || _saving ? null : _addAll,
        ),
      ],
    );
  }
}

/// Pílula que abre a escolha do cartão.
class PillDropdownButton extends StatelessWidget {
  const PillDropdownButton({
    super.key,
    required this.label,
    required this.onTap,
    this.attention = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool attention;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final fg = attention ? Colors.black : c.onField;
    return Material(
      color: attention ? SpendleColors.warning : c.fieldFill,
      shape: StadiumBorder(
        side: BorderSide(
          color: attention ? SpendleColors.warning : c.fieldBorder,
          width: 1.2,
        ),
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: isPhoneLayout(context) ? phoneTapTarget : 38,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                SpendleIcon(SpendleIcons.card, color: fg, size: 16),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: fg,
                      fontWeight: FontWeight.w600,
                      fontSize: 13.5,
                    ),
                  ),
                ),
                SpendleIcon(SpendleIcons.downArrow, color: fg, size: 12),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MonthRow extends StatelessWidget {
  const _MonthRow({
    required this.month,
    required this.onPrevious,
    required this.onNext,
  });

  final YearMonth month;
  final VoidCallback onPrevious;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        CircleIconButton(
          icon: SpendleIcons.leftArrow,
          tooltip: tr('Fatura anterior'),
          onPressed: onPrevious,
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            tr('Fatura de {0}', [month.longLabel()]),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: c.text,
              fontWeight: FontWeight.w700,
              fontSize: 14,
            ),
          ),
        ),
        const SizedBox(width: 8),
        CircleIconButton(
          icon: SpendleIcons.rightArrow,
          tooltip: tr('Próxima fatura'),
          onPressed: onNext,
        ),
      ],
    );
  }
}

class _ImportRow extends StatelessWidget {
  const _ImportRow({
    super.key,
    required this.item,
    required this.month,
    required this.onTap,
    required this.onKind,
  });

  final ImportItem item;
  final YearMonth month;
  final VoidCallback onTap;
  final VoidCallback onKind;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final date = DateFormat.MMMd(currentIntlLocale).format(item.line.date);
    final installments = item.kind == ImportKind.installments;
    final n = item.installments ?? 0;
    final x = item.installment ?? 1;
    final detail = installments && n > 1
        ? x == n
              ? tr('{0} · última parcela', [formatCents(item.cents)])
              : tr('{0} · faltam {1}, até {2}', [
                  formatCents(item.cents),
                  n - x,
                  DateFormat.yMMM(currentIntlLocale).format(
                    DateTime(
                      month.addMonths(n - x).year,
                      month.addMonths(n - x).month,
                    ),
                  ),
                ])
        : formatCents(item.cents);
    final muted = c.text.withValues(alpha: 0.7);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: RowCard(
        dimmed: !item.selected,
        children: [
          RoundCheck(value: item.selected, onChanged: (_) => onTap()),
          const SizedBox(width: 6),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 9),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    item.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: c.text,
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(detail, style: TextStyle(color: c.text, fontSize: 13)),
                  Text(
                    item.isDuplicate
                        ? tr('{0} · parece ser "{1}", já no Spendle', [
                            date,
                            item.duplicateOf,
                          ])
                        : date,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: item.isDuplicate ? c.text : muted,
                      fontWeight: item.isDuplicate
                          ? FontWeight.w600
                          : FontWeight.normal,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          _KindChip(
            label: installments && n > 1 ? '$x/$n' : tr('Avulso'),
            onTap: onKind,
          ),
          const SizedBox(width: 4),
        ],
      ),
    );
  }
}

class _CreditRow extends StatelessWidget {
  const _CreditRow({required this.line});

  final BillLine line;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final date = DateFormat.MMMd(currentIntlLocale).format(line.date);
    return RowCard(
      dimmed: true,
      children: [
        const SizedBox(width: 10),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              '${line.name} · $date',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: c.text, fontSize: 13),
            ),
          ),
        ),
        Text(
          '− ${formatCents(line.cents)}',
          style: TextStyle(color: c.text, fontSize: 13),
        ),
        const SizedBox(width: 12),
      ],
    );
  }
}

class _KindChip extends StatelessWidget {
  const _KindChip({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return Material(
      color: c.fieldFill,
      shape: StadiumBorder(side: BorderSide(color: c.fieldBorder, width: 1.2)),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: isPhoneLayout(context) ? phoneTapTarget - 8 : 30,
            minWidth: 64,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Center(
              widthFactor: 1,
              child: Text(
                label,
                style: TextStyle(
                  color: c.onField,
                  fontWeight: FontWeight.w700,
                  fontSize: 12.5,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// "Parcela [3] de [10]": qual parcela aparece nesta fatura e quantas são.
class _InstallmentDialog extends StatefulWidget {
  const _InstallmentDialog({
    required this.installment,
    required this.installments,
    required this.cents,
  });

  final int installment;
  final int installments;
  final int cents;

  @override
  State<_InstallmentDialog> createState() => _InstallmentDialogState();
}

class _InstallmentDialogState extends State<_InstallmentDialog> {
  late final _x = TextEditingController(text: '${widget.installment}');
  late final _n = TextEditingController(text: '${widget.installments}');

  int? get _xv => int.tryParse(_x.text.trim());
  int? get _nv => int.tryParse(_n.text.trim());
  bool get _valid {
    final x = _xv;
    final n = _nv;
    return x != null && n != null && n >= 2 && n <= 420 && x >= 1 && x <= n;
  }

  void _submit() {
    if (_valid) Navigator.of(context).pop((_xv!, _nv!));
  }

  @override
  void dispose() {
    _x.dispose();
    _n.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final digits = [FilteringTextInputFormatter.digitsOnly];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DialogLabel(tr('Qual parcela é esta?')),
        Row(
          children: [
            Expanded(
              child: PillTextField(
                controller: _x,
                autofocus: true,
                error: !_valid,
                keyboardType: TextInputType.number,
                inputFormatters: digits,
                onChanged: (_) => setState(() {}),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(
                tr('de'),
                style: TextStyle(color: c.text, fontSize: 15),
              ),
            ),
            Expanded(
              child: PillTextField(
                controller: _n,
                error: !_valid,
                keyboardType: TextInputType.number,
                inputFormatters: digits,
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _submit(),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          _valid
              ? tr('Cada parcela: {0}. Total: {1}.', [
                  formatCents(widget.cents),
                  formatCents(widget.cents * _nv!),
                ])
              : tr('A parcela tem que estar entre 1 e o total.'),
          textAlign: TextAlign.center,
          style: TextStyle(color: c.muted, fontSize: 12),
        ),
        DialogActions(okEnabled: _valid, onOk: _submit),
      ],
    );
  }
}
