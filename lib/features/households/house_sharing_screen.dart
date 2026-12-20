import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/i18n.dart';
import '../../core/money.dart';
import '../../core/year_month.dart';
import '../../data/models/models.dart';
import '../../data/repositories/household_actions.dart';
import '../../data/repositories/household_sharing.dart';
import '../../state/providers.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/secondary_screen.dart';
import '../../ui/widgets/spendle_widgets.dart';

/// "Compartilhar com a casa": cada pessoa escolhe o que leva para a casa (os vales
/// que usam juntos, a lista do mercado, as contas do carro) e o resto
/// continua só dela. Quem mora com a mãe divide o vale e o mercado sem que
/// ela veja os gastos pessoais.
///
/// Cada tipo (vales, listas, contas, avulsos) tem uma chave que leva ou traz
/// de uma vez tudo o que é seu daquele tipo. Os itens ficam numa lista
/// recolhida dentro dele, para ligar ou desligar um específico. Só quem
/// lançou o item muda a chave (o banco confere). O que os outros
/// compartilharam aparece ligado e travado, com o nome de quem é.
class HouseSharingScreen extends ConsumerWidget {
  const HouseSharingScreen({super.key, required this.householdId});

  final String householdId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(spendleDataProvider);
    final month = ref.watch(selectedMonthProvider);
    final markets = ref.watch(marketsProvider).value ?? const <Market>[];
    final items = ref.watch(shoppingItemsProvider).value ?? const [];
    return SecondaryScreen(
      title: tr('Compartilhar com a casa'),
      body: AsyncBody(
        value: data,
        builder: (d) {
          final house = d.households
              .where((h) => h.id == householdId)
              .firstOrNull;
          if (house == null) {
            return Center(child: Text(tr('Você não está mais nessa casa.')));
          }
          return _SharingList(
            house: house,
            data: d,
            month: month,
            markets: markets,
            itemCount: (marketId) =>
                items.where((i) => i.marketId == marketId).length,
          );
        },
      ),
    );
  }
}

/// Um item da lista: pessoal (dá para levar) ou já na casa.
class _Entry {
  const _Entry({
    required this.kind,
    required this.id,
    required this.name,
    required this.details,
    required this.shared,
    required this.mine,
  });

  final SharedKind kind;
  final String id;
  final String name;
  final String details;

  /// Está na casa.
  final bool shared;

  /// Quem usa o app lançou (só essa pessoa muda a chave).
  final bool mine;
}

class _SharingList extends ConsumerStatefulWidget {
  const _SharingList({
    required this.house,
    required this.data,
    required this.month,
    required this.markets,
    required this.itemCount,
  });

  final Household house;
  final SpendleData data;
  final YearMonth month;
  final List<Market> markets;
  final int Function(String marketId) itemCount;

  @override
  ConsumerState<_SharingList> createState() => _SharingListState();
}

class _SharingListState extends ConsumerState<_SharingList> {
  /// Tipos com a lista de itens aberta. Começam todos recolhidos.
  final _open = <SharedKind>{};

  /// Enquanto move vários itens de uma vez, trava as chaves.
  bool _busy = false;

  Household get house => widget.house;
  SpendleData get data => widget.data;
  YearMonth get month => widget.month;

  bool _isMine(String? author) => author == null || author == data.userId;

  String _who(String? author) =>
      data.memberName(house.id, author) ?? tr('outra pessoa');

  /// Linhas de um tipo: o que é pessoal de quem usa o app e o que já está
  /// nesta casa (de qualquer pessoa).
  List<_Entry> _entries<T>({
    required SharedKind kind,
    required Iterable<T> rows,
    required String Function(T) id,
    required String Function(T) name,
    required String? Function(T) house,
    required String? Function(T) author,
    required String Function(T) details,
    bool Function(T)? include,
  }) {
    final list = <_Entry>[
      for (final r in rows)
        if ((include?.call(r) ?? true) &&
            (house(r) == this.house.id ||
                (house(r) == null && _isMine(author(r)))))
          _Entry(
            kind: kind,
            id: id(r),
            name: name(r).trim().isEmpty ? tr('Sem nome') : name(r).trim(),
            details: [
              details(r),
              if (!_isMine(author(r))) tr('de {0}', [_who(author(r))]),
            ].where((s) => s.isNotEmpty).join(' · '),
            shared: house(r) == this.house.id,
            mine: _isMine(author(r)),
          ),
    ];
    // Na casa primeiro; depois por nome.
    list.sort(
      (a, b) => a.shared != b.shared
          ? (a.shared ? -1 : 1)
          : a.name.toLowerCase().compareTo(b.name.toLowerCase()),
    );
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final vouchers = _entries<Voucher>(
      kind: SharedKind.voucher,
      rows: data.vouchers,
      id: (v) => v.id,
      name: (v) => v.name,
      house: (v) => v.householdId,
      author: (v) => v.createdBy,
      details: (v) => tr('{0} por mês', [formatCents(v.amountCents)]),
    );
    final lists = _entries<Market>(
      kind: SharedKind.market,
      rows: widget.markets,
      id: (m) => m.id,
      name: (m) => m.name,
      house: (m) => m.householdId,
      author: (m) => m.createdBy,
      include: (m) => m.companyId == null,
      details: (m) => switch (widget.itemCount(m.id)) {
        0 => tr('Lista vazia'),
        1 => tr('1 item'),
        final n => tr('{0} itens', [n]),
      },
    );
    final bills = _entries<Expense>(
      kind: SharedKind.expense,
      rows: data.expenses,
      id: (e) => e.id,
      name: (e) => e.name,
      house: (e) => e.householdId,
      author: (e) => e.createdBy,
      include: (e) =>
          e.companyId == null && householdExpenseStillRunning(e, month),
      details: (e) => e.lastMonth == null
          ? tr('{0} por mês', [formatCents(e.amountCents)])
          : tr('{0} por mês, até {1}', [
              formatCents(e.amountCents),
              e.lastMonth!.longLabel(),
            ]),
    );
    final oneOffs = _entries<OneOffExpense>(
      kind: SharedKind.oneOff,
      rows: data.oneOffs,
      id: (o) => o.id,
      name: (o) => o.name,
      house: (o) => o.householdId,
      author: (o) => o.createdBy,
      include: (o) => o.companyId == null && o.month == month,
      details: (o) => formatCents(o.amountCents),
    );
    final financings = _entries<Financing>(
      kind: SharedKind.financing,
      rows: data.financings,
      id: (f) => f.id,
      name: (f) => f.name,
      house: (f) => f.householdId,
      author: (f) => f.createdBy,
      include: (f) => f.plan.balanceAfter(month) > 0,
      details: (f) => switch (f.plan.rowFor(month)) {
        final row? => tr('parcela {0}/{1}: {2}', [
          row.number,
          f.plan.installmentCount,
          formatCents(row.paymentCents),
        ]),
        null => tr('Saldo devedor {0}', [
          formatCents(f.plan.balanceAfter(month)),
        ]),
      },
    );

    final small = TextStyle(color: c.muted, fontSize: 12, height: 1.4);

    Widget section(
      SharedKind kind,
      String title,
      List<_Entry> list,
      String empty,
    ) {
      final mine = list.where((e) => e.mine).toList();
      final onCount = list.where((e) => e.shared).length;
      final allOn = mine.isNotEmpty && mine.every((e) => e.shared);
      final open = _open.contains(kind);
      final summary = list.isEmpty
          ? empty
          : onCount == 0
          ? tr('Nada na casa')
          : onCount == list.length
          ? tr('Tudo na casa')
          : tr('{0} de {1} na casa', [onCount, list.length]);
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _CategoryRow(
              key: ValueKey('share-cat-${kind.wire}'),
              title: title,
              hint: summary,
              value: allOn,
              open: open,
              onOpen: list.isEmpty
                  ? null
                  : () => setState(
                      () => open ? _open.remove(kind) : _open.add(kind),
                    ),
              onChanged: mine.isEmpty || _busy
                  ? null
                  : (on) => _toggleAll(context, kind, title, mine, on),
            ),
            if (open)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 0, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final e in list)
                      Padding(
                        key: ValueKey('share-${e.id}'),
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _ShareRow(
                          title: e.name,
                          hint: e.details,
                          value: e.shared,
                          onChanged: e.mine && !_busy
                              ? (on) => _toggle(context, e, on)
                              : null,
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        Text(
          tr(
            'Escolha o que você divide com "{0}". O que ficar desligado continua só seu, assim como gastos pessoais, cartões, salário, receitas, reserva, metas e empresas.',
            [house.name],
          ),
          textAlign: TextAlign.center,
          style: TextStyle(color: c.text, fontSize: 13, height: 1.45),
        ),
        section(
          SharedKind.voucher,
          tr('Vales'),
          vouchers,
          tr('Nenhum vale. Os vales que você criar aparecem aqui.'),
        ),
        section(
          SharedKind.market,
          tr('Listas de compras'),
          lists,
          tr('Nenhuma lista. Crie um mercado na lista de compras.'),
        ),
        section(
          SharedKind.expense,
          tr('Contas do mês'),
          bills,
          tr('Nenhuma conta rolando neste mês.'),
        ),
        section(
          SharedKind.oneOff,
          tr('Gastos avulsos de {0}', [month.longLabel()]),
          oneOffs,
          tr('Nenhum gasto avulso neste mês.'),
        ),
        section(
          SharedKind.financing,
          tr('Financiamentos'),
          financings,
          tr('Nenhum financiamento rolando.'),
        ),
        const SizedBox(height: 6),
        Text(
          house.splitMode == SplitMode.none
              ? tr(
                  'Contas, avulsos e financiamentos ligados aparecem para a casa. Como a casa está sem divisão, cada um continua pagando as contas que lançou. Para o carro, ligue as contas dele (seguro, IPVA, combustível).',
                )
              : tr(
                  'Contas, avulsos e financiamentos ligados entram na divisão da casa e saem do seu total pessoal: você paga só a sua parte. Para o carro, ligue as contas dele (seguro, IPVA, combustível).',
                ),
          textAlign: TextAlign.center,
          style: small,
        ),
        const SizedBox(height: 4),
        Text(
          tr(
            'Toque num tipo para ver os itens e escolher um por um. Só quem lançou um item consegue tirar da casa.',
          ),
          textAlign: TextAlign.center,
          style: small,
        ),
      ],
    );
  }

  Future<void> _toggle(BuildContext context, _Entry e, bool on) async {
    // Vale e lista levam junto o que já foi lançado neles: avisa antes.
    if (on && e.kind == SharedKind.voucher) {
      final ok = await confirmAction(
        context,
        title: tr('Compartilhar o vale "{0}"?', [e.name]),
        details: tr(
          'Quem está em "{0}" passa a ver o vale e os gastos já lançados nele, e pode lançar gastos também. O vale continua sendo seu: só você tira da casa.',
          [house.name],
        ),
        okLabel: tr('Compartilhar'),
        danger: false,
      );
      if (!ok) return;
    } else if (on && e.kind == SharedKind.market) {
      final ok = await confirmAction(
        context,
        title: tr('Compartilhar a lista "{0}"?', [e.name]),
        details: tr(
          'Quem está em "{0}" passa a ver essa lista, com os itens de todos os meses, e pode pôr e marcar itens. Só você tira da casa.',
          [house.name],
        ),
        okLabel: tr('Compartilhar'),
        danger: false,
      );
      if (!ok) return;
    }
    if (!context.mounted) return;
    final repo = ref.read(repositoryProvider);
    final messenger = ScaffoldMessenger.maybeOf(context);
    await runGuarded(context, () async {
      await repo.sharing.move(e.kind, e.id, on ? house.id : null);
      _refresh(e.kind);
      messenger?.showSnackBar(
        SnackBar(
          content: Text(
            on
                ? tr('"{0}" agora aparece para a casa.', [e.name])
                : tr('"{0}" voltou a ser só seu.', [e.name]),
          ),
        ),
      );
    });
  }

  /// Chave do tipo: leva para a casa (ou traz de volta) tudo o que é seu
  /// daquele tipo. Pergunta antes, dizendo quantos itens mudam.
  Future<void> _toggleAll(
    BuildContext context,
    SharedKind kind,
    String title,
    List<_Entry> mine,
    bool on,
  ) async {
    final targets = mine.where((e) => e.shared != on).toList();
    if (targets.isEmpty) return;
    final n = targets.length;
    final ok = await confirmAction(
      context,
      title: on
          ? (n == 1
                ? tr('Levar 1 item de "{0}" para a casa?', [title])
                : tr('Levar {0} itens de "{1}" para a casa?', [n, title]))
          : (n == 1
                ? tr('Tirar 1 item de "{0}" da casa?', [title])
                : tr('Tirar {0} itens de "{1}" da casa?', [n, title])),
      details: on
          ? [
              tr('Quem está em "{0}" passa a ver: {1}.', [
                house.name,
                targets.map((e) => e.name).join(', '),
              ]),
              if (kind == SharedKind.voucher)
                tr('Os gastos já lançados nos vales vão junto.'),
              if (kind == SharedKind.market)
                tr('Os itens das listas, de todos os meses, vão junto.'),
              if ((kind == SharedKind.expense ||
                      kind == SharedKind.oneOff ||
                      kind == SharedKind.financing) &&
                  house.splitMode != SplitMode.none)
                tr('Eles entram na divisão da casa.'),
            ].join(' ')
          : tr('Voltam a ser só seus: {0}.', [
              targets.map((e) => e.name).join(', '),
            ]),
      okLabel: on ? tr('Levar para a casa') : tr('Tirar da casa'),
      danger: false,
    );
    if (!ok || !context.mounted) return;
    final repo = ref.read(repositoryProvider);
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _busy = true);
    try {
      await runGuarded(context, () async {
        for (final e in targets) {
          await repo.sharing.move(kind, e.id, on ? house.id : null);
        }
        messenger?.showSnackBar(
          SnackBar(
            content: Text(
              on
                  ? tr('{0}: agora aparece para a casa.', [title])
                  : tr('{0}: voltou a ser só seu.', [title]),
            ),
          ),
        );
      });
    } finally {
      // Mesmo se um item falhar no meio, mostra o que já mudou.
      _refresh(kind);
      if (mounted) setState(() => _busy = false);
    }
  }

  /// A função do banco muda várias linhas de uma vez: busca de novo as
  /// tabelas que ela tocou.
  void _refresh(SharedKind kind) {
    switch (kind) {
      case SharedKind.voucher:
        ref.invalidate(vouchersProvider);
        ref.invalidate(voucherExpensesProvider);
      case SharedKind.market:
        ref.invalidate(marketsProvider);
        ref.invalidate(shoppingItemsProvider);
      case SharedKind.expense:
        ref.invalidate(expensesProvider);
      case SharedKind.oneOff:
        ref.invalidate(oneOffsProvider);
      case SharedKind.financing:
        ref.invalidate(financingsProvider);
    }
  }
}

/// Cabeçalho de um tipo: o nome, quantos estão na casa, a chave que muda
/// todos de uma vez e a seta que abre a lista de itens.
class _CategoryRow extends StatelessWidget {
  const _CategoryRow({
    super.key,
    required this.title,
    required this.hint,
    required this.value,
    required this.open,
    required this.onOpen,
    required this.onChanged,
  });

  final String title;
  final String hint;
  final bool value;
  final bool open;
  final VoidCallback? onOpen;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return Material(
      color: c.fieldFill,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: c.fieldBorder, width: 1.2),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
          child: Row(
            children: [
              Icon(
                open ? Icons.expand_less : Icons.expand_more,
                color: c.onField.withValues(alpha: onOpen == null ? 0.3 : 0.8),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        color: c.onField,
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                    Text(
                      hint,
                      style: TextStyle(
                        color: c.onField.withValues(alpha: 0.8),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              Switch(
                value: value,
                onChanged: onChanged,
                activeThumbColor: c.icons1,
                activeTrackColor: c.mainButtons,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Linha com o nome, um detalhe e a chave "na casa". Sem [onChanged] (item de
/// outra pessoa) a chave fica travada.
class _ShareRow extends StatelessWidget {
  const _ShareRow({
    required this.title,
    required this.hint,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String hint;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final row = Material(
      color: c.fieldFill,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: c.fieldBorder, width: 1.2),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onChanged == null ? null : () => onChanged!(!value),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: c.onField,
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                    if (hint.isNotEmpty)
                      Text(
                        hint,
                        style: TextStyle(
                          color: c.onField.withValues(alpha: 0.8),
                          fontSize: 12,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Text(
                value ? tr('Na casa') : tr('Só meu'),
                style: TextStyle(
                  color: c.onField.withValues(alpha: value ? 1 : 0.7),
                  fontSize: 12,
                  fontWeight: value ? FontWeight.w700 : FontWeight.normal,
                ),
              ),
              Switch(
                value: value,
                onChanged: onChanged,
                activeThumbColor: c.icons1,
                activeTrackColor: c.mainButtons,
              ),
            ],
          ),
        ),
      ),
    );
    return onChanged == null ? Opacity(opacity: 0.6, child: row) : row;
  }
}
