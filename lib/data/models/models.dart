/// Modelos de dados do Spendle.
///
/// Cada classe corresponde a uma tabela do Supabase (ver
/// `supabase/migrations`). As colunas usam snake_case; `user_id` é
/// preenchido pelo próprio banco (`default auth.uid()`), por isso não aparece
/// aqui.
library;

import '../../core/billing.dart';
import '../../core/year_month.dart';

/// Contrato comum a tudo que é salvo numa tabela.
abstract class Entity {
  String get id;
  Map<String, dynamic> toMap();
}

DateTime? _parseDate(dynamic value) =>
    value == null || value == '' ? null : DateTime.parse(value as String);

String? _formatDate(DateTime? date) => date == null
    ? null
    : '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

int _int(dynamic value, [int fallback = 0]) =>
    value == null ? fallback : (value as num).toInt();

/// Configurações do usuário (antigo `static/config.json`).
class UserSettings implements Entity {
  const UserSettings({
    required this.id,
    this.salaryCents = 0,
    this.reserveCents = 0,
    this.closingDay = 1,
    this.themeName = 'musgo_lima',
  });

  factory UserSettings.fromMap(Map<String, dynamic> map) => UserSettings(
        id: map['user_id'] as String,
        salaryCents: _int(map['salary_cents']),
        reserveCents: _int(map['reserve_cents']),
        closingDay: _int(map['closing_day'], 1),
        themeName: (map['theme'] as String?) ?? 'musgo_lima',
      );

  /// Para as configurações o id é o próprio `user_id`.
  @override
  final String id;
  final int salaryCents;

  /// Reserva para lazer / gastos avulsos.
  final int reserveCents;

  /// Dia de fechamento da fatura (1–31). Antes era fixo em 21 no código.
  final int closingDay;
  final String themeName;

  UserSettings copyWith({
    int? salaryCents,
    int? reserveCents,
    int? closingDay,
    String? themeName,
  }) =>
      UserSettings(
        id: id,
        salaryCents: salaryCents ?? this.salaryCents,
        reserveCents: reserveCents ?? this.reserveCents,
        closingDay: closingDay ?? this.closingDay,
        themeName: themeName ?? this.themeName,
      );

  @override
  Map<String, dynamic> toMap() => {
        'user_id': id,
        'salary_cents': salaryCents,
        'reserve_cents': reserveCents,
        'closing_day': closingDay,
        'theme': themeName,
      };
}

/// Despesa mensal da fatura (antigo "squarearea1").
///
/// Pode ser:
/// * **recorrente** (`installments == null`): aparece todo mês a partir de
///   [startMonth] até [endMonth] (ou para sempre);
/// * **parcelada**: aparece em [installments] faturas a partir de
///   [startMonth], que é calculado a partir da data da compra e do dia de
///   fechamento.
///
/// [amountCents] é o valor que entra na fatura **de cada mês** (para
/// parceladas, o valor da parcela).
class Expense implements Entity {
  const Expense({
    required this.id,
    required this.name,
    required this.amountCents,
    required this.startMonth,
    this.endMonth,
    this.installments,
    this.purchaseDate,
    this.paidMonths = const {},
  });

  factory Expense.fromMap(Map<String, dynamic> map) => Expense(
        id: map['id'] as String,
        name: (map['name'] as String?) ?? '',
        amountCents: _int(map['amount_cents']),
        startMonth: YearMonth.parse(map['start_month'] as String),
        endMonth: map['end_month'] == null
            ? null
            : YearMonth.parse(map['end_month'] as String),
        installments: map['installments'] == null ? null : _int(map['installments']),
        purchaseDate: _parseDate(map['purchase_date']),
        paidMonths: {
          for (final m in (map['paid_months'] as List?) ?? const []) m as String,
        },
      );

  @override
  final String id;
  final String name;
  final int amountCents;
  final YearMonth startMonth;
  final YearMonth? endMonth;
  final int? installments;
  final DateTime? purchaseDate;

  /// Meses (`YYYY-MM`) em que a despesa foi marcada como paga.
  final Set<String> paidMonths;

  bool get isInstallment => installments != null && installments! > 1;

  /// Último mês em que a despesa aparece (null = sem fim).
  YearMonth? get lastMonth =>
      isInstallment ? lastBill(startMonth, installments!) : endMonth;

  bool appearsIn(YearMonth month) {
    if (month.isBefore(startMonth)) return false;
    final last = lastMonth;
    return last == null || !month.isAfter(last);
  }

  /// "2/10" para parceladas, null para recorrentes.
  String? installmentLabel(YearMonth month) {
    if (!isInstallment) return null;
    final n = installmentNumber(
      firstBill: startMonth,
      totalInstallments: installments!,
      viewed: month,
    );
    return n == null ? null : '$n/$installments';
  }

  bool isPaidIn(YearMonth month) => paidMonths.contains(month.toKey());

  Expense copyWith({
    String? name,
    int? amountCents,
    YearMonth? startMonth,
    YearMonth? endMonth,
    bool clearEndMonth = false,
    int? installments,
    bool clearInstallments = false,
    DateTime? purchaseDate,
    bool clearPurchaseDate = false,
    Set<String>? paidMonths,
  }) =>
      Expense(
        id: id,
        name: name ?? this.name,
        amountCents: amountCents ?? this.amountCents,
        startMonth: startMonth ?? this.startMonth,
        endMonth: clearEndMonth ? null : (endMonth ?? this.endMonth),
        installments: clearInstallments ? null : (installments ?? this.installments),
        purchaseDate: clearPurchaseDate ? null : (purchaseDate ?? this.purchaseDate),
        paidMonths: paidMonths ?? this.paidMonths,
      );

  Expense togglePaid(YearMonth month) {
    final key = month.toKey();
    final next = {...paidMonths};
    next.contains(key) ? next.remove(key) : next.add(key);
    return copyWith(paidMonths: next);
  }

  @override
  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'amount_cents': amountCents,
        'start_month': startMonth.toKey(),
        'end_month': endMonth?.toKey(),
        'installments': installments,
        'purchase_date': _formatDate(purchaseDate),
        'paid_months': paidMonths.toList()..sort(),
      };
}

/// Gasto avulso do mês, descontado da reserva (antigo "squarearea2").
class OneOffExpense implements Entity {
  const OneOffExpense({
    required this.id,
    required this.month,
    required this.name,
    required this.amountCents,
    this.paid = false,
  });

  factory OneOffExpense.fromMap(Map<String, dynamic> map) => OneOffExpense(
        id: map['id'] as String,
        month: YearMonth.parse(map['month'] as String),
        name: (map['name'] as String?) ?? '',
        amountCents: _int(map['amount_cents']),
        paid: (map['paid'] as bool?) ?? false,
      );

  @override
  final String id;
  final YearMonth month;
  final String name;
  final int amountCents;
  final bool paid;

  OneOffExpense copyWith({String? name, int? amountCents, bool? paid}) => OneOffExpense(
        id: id,
        month: month,
        name: name ?? this.name,
        amountCents: amountCents ?? this.amountCents,
        paid: paid ?? this.paid,
      );

  @override
  Map<String, dynamic> toMap() => {
        'id': id,
        'month': month.toKey(),
        'name': name,
        'amount_cents': amountCents,
        'paid': paid,
      };
}

/// Vale (alimentação, refeição, combustível...). Antigo "Gerenciar Vales".
class Voucher implements Entity {
  const Voucher({
    required this.id,
    required this.name,
    required this.amountCents,
    this.position = 0,
  });

  factory Voucher.fromMap(Map<String, dynamic> map) => Voucher(
        id: map['id'] as String,
        name: (map['name'] as String?) ?? '',
        amountCents: _int(map['amount_cents']),
        position: _int(map['position']),
      );

  @override
  final String id;
  final String name;

  /// Valor mensal do vale.
  final int amountCents;
  final int position;

  Voucher copyWith({String? name, int? amountCents}) => Voucher(
        id: id,
        name: name ?? this.name,
        amountCents: amountCents ?? this.amountCents,
        position: position,
      );

  @override
  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'amount_cents': amountCents,
        'position': position,
      };
}

/// Gasto relacionado a vales, agrupado por tipo (antigo "squarearea3",
/// `typed_expenses`).
class VoucherExpense implements Entity {
  const VoucherExpense({
    required this.id,
    required this.month,
    required this.date,
    required this.category,
    required this.name,
    required this.amountCents,
    this.voucherId,
  });

  factory VoucherExpense.fromMap(Map<String, dynamic> map) => VoucherExpense(
        id: map['id'] as String,
        month: YearMonth.parse(map['month'] as String),
        date: _parseDate(map['spent_on']) ?? DateTime.now(),
        category: (map['category'] as String?) ?? '',
        name: (map['name'] as String?) ?? '',
        amountCents: _int(map['amount_cents']),
        voucherId: map['voucher_id'] as String?,
      );

  @override
  final String id;
  final YearMonth month;
  final DateTime date;

  /// Tipo do gasto (Mercado, Gasolina, Médico...).
  final String category;
  final String name;
  final int amountCents;

  /// Vale usado para pagar (null = "Sem vale").
  final String? voucherId;

  VoucherExpense copyWith({
    DateTime? date,
    String? category,
    String? name,
    int? amountCents,
    String? voucherId,
    bool clearVoucher = false,
  }) {
    final newDate = date ?? this.date;
    return VoucherExpense(
      id: id,
      month: YearMonth.fromDate(newDate),
      date: newDate,
      category: category ?? this.category,
      name: name ?? this.name,
      amountCents: amountCents ?? this.amountCents,
      voucherId: clearVoucher ? null : (voucherId ?? this.voucherId),
    );
  }

  @override
  Map<String, dynamic> toMap() => {
        'id': id,
        'month': month.toKey(),
        'spent_on': _formatDate(date),
        'category': category,
        'name': name,
        'amount_cents': amountCents,
        'voucher_id': voucherId,
      };
}

/// Item da lista de compras do mês (antigo "squarearea4").
class ShoppingItem implements Entity {
  const ShoppingItem({
    required this.id,
    required this.month,
    required this.name,
    this.priceCents = 0,
    this.quantity = 1,
    this.checked = false,
  });

  factory ShoppingItem.fromMap(Map<String, dynamic> map) => ShoppingItem(
        id: map['id'] as String,
        month: YearMonth.parse(map['month'] as String),
        name: (map['name'] as String?) ?? '',
        priceCents: _int(map['price_cents']),
        quantity: _int(map['quantity'], 1),
        checked: (map['checked'] as bool?) ?? false,
      );

  @override
  final String id;
  final YearMonth month;
  final String name;

  /// Preço unitário.
  final int priceCents;
  final int quantity;
  final bool checked;

  int get totalCents => priceCents * quantity;

  ShoppingItem copyWith({String? name, int? priceCents, int? quantity, bool? checked}) =>
      ShoppingItem(
        id: id,
        month: month,
        name: name ?? this.name,
        priceCents: priceCents ?? this.priceCents,
        quantity: quantity ?? this.quantity,
        checked: checked ?? this.checked,
      );

  @override
  Map<String, dynamic> toMap() => {
        'id': id,
        'month': month.toKey(),
        'name': name,
        'price_cents': priceCents,
        'quantity': quantity,
        'checked': checked,
      };
}

/// Dinheiro extra do mês (botão "adicionar receita" do protótipo).
///
/// Um valor por mês. O id é derivado do usuário + mês (ver
/// `extraIncomeId`), assim dois aparelhos editando o mesmo mês atualizam a
/// mesma linha em vez de criar duplicatas.
class ExtraIncome implements Entity {
  const ExtraIncome({required this.id, required this.month, required this.amountCents});

  factory ExtraIncome.fromMap(Map<String, dynamic> map) => ExtraIncome(
        id: map['id'] as String,
        month: YearMonth.parse(map['month'] as String),
        amountCents: _int(map['amount_cents']),
      );

  @override
  final String id;
  final YearMonth month;
  final int amountCents;

  @override
  Map<String, dynamic> toMap() => {
        'id': id,
        'month': month.toKey(),
        'amount_cents': amountCents,
      };
}
