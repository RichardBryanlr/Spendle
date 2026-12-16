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

/// "O que a casa vê": cada pessoa escolhe o que leva para a casa (os vales
/// que usam juntos, a lista do mercado, as contas do carro) e o resto
/// continua só dela. Quem mora com a mãe divide o vale e o mercado sem que
/// ela veja os gastos pessoais.
///
/// Ligar a chave leva o item para a casa; desligar traz de volta. Só quem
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
      title: tr('O que a casa vê'),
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

class _SharingList extends ConsumerWidget {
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
  Widget build(BuildContext context, WidgetRef ref) {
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
      rows: markets,
      id: (m) => m.id,
      name: (m) => m.name,
      house: (m) => m.householdId,
      author: (m) => m.createdBy,
      include: (m) => m.companyId == null,
      details: (m) => switch (itemCount(m.id)) {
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

    final small = TextStyle(color: c.muted, fontSize: 12, height: 1.4);

    Widget section(String title, List<_Entry> list, String empty) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 14),
        FieldLabel(title),
        if (list.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 0, 6, 4),
            child: Text(empty, style: small),
          ),
        for (final e in list)
          Padding(
            key: ValueKey('share-${e.id}'),
            padding: const EdgeInsets.only(bottom: 8),
            child: _ShareRow(
              title: e.name,
              hint: e.details,
              value: e.shared,
              onChanged: e.mine ? (on) => _toggle(context, ref, e, on) : null,
            ),
          ),
      ],
    );

    return ListView(
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        Text(
          tr(
            'Quem está em "{0}" vê só o que estiver ligado aqui. O resto continua só seu: gastos pessoais, cartões, salário, receitas, reserva, metas e empresas.',
            [house.name],
          ),
          textAlign: TextAlign.center,
          style: TextStyle(color: c.text, fontSize: 13, height: 1.45),
        ),
        section(
          tr('Vales'),
          vouchers,
          tr('Nenhum vale. Os vales que você criar aparecem aqui.'),
        ),
        section(
          tr('Listas de compras'),
          lists,
          tr('Nenhuma lista. Crie um mercado na lista de compras.'),
        ),
        section(
          tr('Contas do mês'),
          bills,
          tr('Nenhuma conta rolando neste mês.'),
        ),
        section(
          tr('Gastos avulsos de {0}', [month.longLabel()]),
          oneOffs,
          tr('Nenhum gasto avulso neste mês.'),
        ),
        const SizedBox(height: 6),
        Text(
          tr(
            'Contas e avulsos ligados entram na divisão da casa e saem do seu total pessoal: você paga só a sua parte. Para o carro, ligue as contas dele (seguro, IPVA, combustível).',
          ),
          textAlign: TextAlign.center,
          style: small,
        ),
        const SizedBox(height: 4),
        Text(
          tr('Só quem lançou um item consegue tirar da casa.'),
          textAlign: TextAlign.center,
          style: small,
        ),
      ],
    );
  }

  Future<void> _toggle(
    BuildContext context,
    WidgetRef ref,
    _Entry e,
    bool on,
  ) async {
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
      _refresh(ref, e.kind);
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

  /// A função do banco muda várias linhas de uma vez: busca de novo as
  /// tabelas que ela tocou.
  void _refresh(WidgetRef ref, SharedKind kind) {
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
    }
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
