/// Modelos de dados do Spendle.
///
/// Cada classe corresponde a uma tabela do Supabase (ver
/// `supabase/migrations`). As colunas usam snake_case; `user_id` é
/// preenchido pelo próprio banco (`default auth.uid()`), por isso não aparece
/// aqui.
library;

import '../../core/billing.dart';
import '../../core/financing.dart';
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
    this.grossSalaryCents,
    this.reserveCents = 0,
    this.closingDay = 1,
    this.themeName = 'musgo_lima',
  });

  factory UserSettings.fromMap(Map<String, dynamic> map) => UserSettings(
    id: map['user_id'] as String,
    salaryCents: _int(map['salary_cents']),
    grossSalaryCents: map['gross_salary_cents'] == null
        ? null
        : _int(map['gross_salary_cents']),
    reserveCents: _int(map['reserve_cents']),
    closingDay: _int(map['closing_day'], 1),
    themeName: (map['theme'] as String?) ?? 'musgo_lima',
  );

  /// Para as configurações o id é o próprio `user_id`.
  @override
  final String id;

  /// Salário líquido de um mês normal (o que cai na conta).
  final int salaryCents;

  /// Salário bruto (antes de INSS e IR), para as férias e o 13º. Nulo quando
  /// o servidor ainda não tem a coluna (migração 0026): aí o app não manda
  /// o campo, para não recusarem o salário líquido junto.
  final int? grossSalaryCents;

  /// Reserva para lazer / gastos avulsos.
  final int reserveCents;

  /// Dia de fechamento da fatura (1–31). Antes era fixo em 21 no código.
  final int closingDay;
  final String themeName;

  UserSettings copyWith({
    int? salaryCents,
    int? grossSalaryCents,
    int? reserveCents,
    int? closingDay,
    String? themeName,
  }) => UserSettings(
    id: id,
    salaryCents: salaryCents ?? this.salaryCents,
    grossSalaryCents: grossSalaryCents ?? this.grossSalaryCents,
    reserveCents: reserveCents ?? this.reserveCents,
    closingDay: closingDay ?? this.closingDay,
    themeName: themeName ?? this.themeName,
  );

  @override
  Map<String, dynamic> toMap() => {
    'user_id': id,
    'salary_cents': salaryCents,
    if (grossSalaryCents != null) 'gross_salary_cents': grossSalaryCents,
    'reserve_cents': reserveCents,
    'closing_day': closingDay,
    'theme': themeName,
  };
}

/// Reserva de emergência: a meta de quanto a pessoa quer ter guardado para
/// imprevistos (migração 0018). Uma linha por pessoa; o id é o próprio
/// `user_id`, como em [UserSettings]. Quanto já tem é a soma dos
/// [EmergencyMove].
class EmergencyFund implements Entity {
  const EmergencyFund({required this.id, this.targetCents = 0});

  factory EmergencyFund.fromMap(Map<String, dynamic> map) => EmergencyFund(
    id: map['user_id'] as String,
    targetCents: _int(map['target_cents']),
  );

  @override
  final String id;

  /// Quanto a pessoa quer ter guardado (zero = ainda não definiu).
  final int targetCents;

  EmergencyFund copyWith({int? targetCents}) =>
      EmergencyFund(id: id, targetCents: targetCents ?? this.targetCents);

  @override
  Map<String, dynamic> toMap() => {'user_id': id, 'target_cents': targetCents};
}

/// O nome que a pessoa escolheu para si em Ajustes (migração 0022). Uma
/// linha por conta, que só ela lê. O app copia o nome para as casas e metas
/// dela, que é onde os outros o veem.
class Profile implements Entity {
  const Profile({required this.id, this.displayName = ''});

  factory Profile.fromMap(Map<String, dynamic> map) => Profile(
    id: map['user_id'] as String,
    displayName: (map['display_name'] as String?) ?? '',
  );

  /// O id da conta.
  @override
  final String id;
  final String displayName;

  @override
  Map<String, dynamic> toMap() => {'user_id': id, 'display_name': displayName};
}

/// Um apelido que a pessoa deu a outra ("meu amor"), no lugar do nome que
/// aparece nas casas e metas. Só quem deu o apelido vê (migração 0022).
class ContactNickname implements Entity {
  const ContactNickname({
    required this.id,
    required this.contactId,
    required this.nickname,
  });

  factory ContactNickname.fromMap(Map<String, dynamic> map) => ContactNickname(
    id: map['id'] as String,
    contactId: map['contact_id'] as String,
    nickname: (map['nickname'] as String?) ?? '',
  );

  @override
  final String id;

  /// A conta da pessoa que recebeu o apelido.
  final String contactId;
  final String nickname;

  ContactNickname copyWith({String? nickname}) => ContactNickname(
    id: id,
    contactId: contactId,
    nickname: nickname ?? this.nickname,
  );

  @override
  Map<String, dynamic> toMap() => {
    'id': id,
    'contact_id': contactId,
    'nickname': nickname,
  };
}

/// Um valor posto na reserva de emergência (positivo) ou tirado dela
/// (negativo) num mês (migração 0018). O que entra sai do Saldo daquele mês;
/// o que sai volta para ele.
class EmergencyMove implements Entity {
  const EmergencyMove({
    required this.id,
    required this.month,
    required this.amountCents,
  });

  factory EmergencyMove.fromMap(Map<String, dynamic> map) => EmergencyMove(
    id: map['id'] as String,
    month: YearMonth.parse(map['month'] as String),
    amountCents: _int(map['amount_cents']),
  );

  @override
  final String id;
  final YearMonth month;

  /// Positivo: guardou. Negativo: usou.
  final int amountCents;

  @override
  Map<String, dynamic> toMap() => {
    'id': id,
    'month': month.toKey(),
    'amount_cents': amountCents,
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
    this.cardId,
    this.householdId,
    this.companyId,
    this.createdBy,
    this.totalCents,
  });

  factory Expense.fromMap(Map<String, dynamic> map) => Expense(
    id: map['id'] as String,
    name: (map['name'] as String?) ?? '',
    amountCents: _int(map['amount_cents']),
    startMonth: YearMonth.parse(map['start_month'] as String),
    endMonth: map['end_month'] == null
        ? null
        : YearMonth.parse(map['end_month'] as String),
    installments: map['installments'] == null
        ? null
        : _int(map['installments']),
    purchaseDate: _parseDate(map['purchase_date']),
    paidMonths: {
      for (final m in (map['paid_months'] as List?) ?? const []) m as String,
    },
    cardId: map['card_id'] as String?,
    householdId: map['household_id'] as String?,
    companyId: map['company_id'] as String?,
    createdBy: map['user_id'] as String?,
    totalCents: map['total_cents'] == null ? null : _int(map['total_cents']),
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

  /// Cartão em que a despesa cai (null = cartão padrão / sem cartão).
  final String? cardId;

  /// Casa compartilhada dona da despesa (null = despesa pessoal).
  final String? householdId;

  /// Empresa dona do registro (null = pessoal ou casa).
  final String? companyId;

  /// Quem lançou (preenchido pelo banco; não é gravado pelo app).
  final String? createdBy;

  /// Total da dívida, quando a parcelada foi lançada pelo total. As
  /// parcelas são [amountCents] e a última fica com os centavos que sobram,
  /// para a soma bater com o total.
  final int? totalCents;

  /// Valor que entra na fatura de [month]: [amountCents], ou o resto do
  /// total na última parcela.
  int amountIn(YearMonth month) {
    final total = totalCents;
    if (total == null || !isInstallment || month != lastMonth) {
      return amountCents;
    }
    return total - amountCents * (installments! - 1);
  }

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
    String? cardId,
    bool clearCard = false,
    int? totalCents,
    bool clearTotal = false,
  }) => Expense(
    id: id,
    name: name ?? this.name,
    amountCents: amountCents ?? this.amountCents,
    startMonth: startMonth ?? this.startMonth,
    endMonth: clearEndMonth ? null : (endMonth ?? this.endMonth),
    installments: clearInstallments
        ? null
        : (installments ?? this.installments),
    purchaseDate: clearPurchaseDate
        ? null
        : (purchaseDate ?? this.purchaseDate),
    paidMonths: paidMonths ?? this.paidMonths,
    cardId: clearCard ? null : (cardId ?? this.cardId),
    householdId: householdId,
    companyId: companyId,
    createdBy: createdBy,
    // Mudar a parcela ou o número de parcelas sem dar um total novo desfaz
    // o total: ele não bateria mais.
    totalCents: clearTotal
        ? null
        : totalCents ??
              ((amountCents != null && amountCents != this.amountCents) ||
                      (installments != null &&
                          installments != this.installments) ||
                      clearInstallments
                  ? null
                  : this.totalCents),
  );

  Expense togglePaid(YearMonth month) {
    final key = month.toKey();
    final next = {...paidMonths};
    next.contains(key) ? next.remove(key) : next.add(key);
    return copyWith(paidMonths: next);
  }

  /// Marca ([paid] true) ou desmarca a despesa como paga em [month], sem
  /// mexer nos outros meses.
  Expense setPaidIn(YearMonth month, bool paid) {
    if (isPaidIn(month) == paid) return this;
    final key = month.toKey();
    final next = {...paidMonths};
    paid ? next.add(key) : next.remove(key);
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
    'card_id': cardId,
    'household_id': householdId,
    if (companyId != null) 'company_id': companyId,
    if (totalCents != null) 'total_cents': totalCents,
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
    this.cardId,
    this.householdId,
    this.companyId,
    this.createdBy,
    this.spentOn,
  });

  factory OneOffExpense.fromMap(Map<String, dynamic> map) => OneOffExpense(
    id: map['id'] as String,
    month: YearMonth.parse(map['month'] as String),
    name: (map['name'] as String?) ?? '',
    amountCents: _int(map['amount_cents']),
    paid: (map['paid'] as bool?) ?? false,
    cardId: map['card_id'] as String?,
    householdId: map['household_id'] as String?,
    companyId: map['company_id'] as String?,
    createdBy: map['user_id'] as String?,
    spentOn: _parseDate(map['spent_on']),
  );

  @override
  final String id;
  final YearMonth month;
  final String name;
  final int amountCents;
  final bool paid;

  /// Dia em que foi lançado (migração 0010; o banco preenche sozinho). Null
  /// nos gastos antigos ou sem a migração.
  final DateTime? spentOn;
  final String? cardId;
  final String? householdId;

  /// Empresa dona do registro (null = pessoal ou casa).
  final String? companyId;
  final String? createdBy;

  OneOffExpense copyWith({
    String? name,
    int? amountCents,
    bool? paid,
    String? cardId,
    bool clearCard = false,
  }) => OneOffExpense(
    id: id,
    month: month,
    name: name ?? this.name,
    amountCents: amountCents ?? this.amountCents,
    paid: paid ?? this.paid,
    cardId: clearCard ? null : (cardId ?? this.cardId),
    householdId: householdId,
    companyId: companyId,
    createdBy: createdBy,
    spentOn: spentOn,
  );

  @override
  Map<String, dynamic> toMap() => {
    'id': id,
    'month': month.toKey(),
    // Só manda o dia que veio do banco: sem a migração 0010 a coluna não
    // existe, e o gasto novo ganha o dia pelo valor padrão dela.
    if (spentOn != null) 'spent_on': _formatDate(spentOn),
    'name': name,
    'amount_cents': amountCents,
    'paid': paid,
    'card_id': cardId,
    'household_id': householdId,
    if (companyId != null) 'company_id': companyId,
  };
}

/// Vale (alimentação, refeição, combustível...). Antigo "Gerenciar Vales".
class Voucher implements Entity {
  const Voucher({
    required this.id,
    required this.name,
    required this.amountCents,
    this.position = 0,
    this.householdId,
    this.reloadDay = 1,
    this.hasReloadDayColumn = false,
    this.paidMonths = const {},
    this.hasPaidMonthsColumn = false,
    this.overflowPayer = const {},
    this.hasOverflowPayerColumn = false,
    this.uses = const [],
    this.hasUsesColumn = false,
    this.color,
    this.accentColor,
    this.hasColorColumn = false,
    this.createdBy,
  });

  factory Voucher.fromMap(Map<String, dynamic> map) => Voucher(
    id: map['id'] as String,
    name: (map['name'] as String?) ?? '',
    amountCents: _int(map['amount_cents']),
    position: _int(map['position']),
    householdId: map['household_id'] as String?,
    reloadDay: _int(map['reload_day'], 1).clamp(1, 31),
    hasReloadDayColumn: map.containsKey('reload_day'),
    paidMonths: {
      for (final m in (map['paid_months'] as List?) ?? const []) m as String,
    },
    hasPaidMonthsColumn: map.containsKey('paid_months'),
    overflowPayer: {
      for (final e in ((map['overflow_payer'] as Map?) ?? const {}).entries)
        if (e.value is String) e.key as String: e.value as String,
    },
    hasOverflowPayerColumn: map.containsKey('overflow_payer'),
    uses: [
      for (final u in (map['uses'] as List?) ?? const [])
        if ((u as String).trim().isNotEmpty) u.trim(),
    ],
    hasUsesColumn: map.containsKey('uses'),
    color: _voucherHex(map['color']),
    accentColor: _voucherHex(map['accent_color']),
    hasColorColumn: map.containsKey('color'),
    createdBy: map['user_id'] as String?,
  );

  static int? _voucherHex(Object? hex) {
    final v = int.tryParse(
      ((hex as String?) ?? '').replaceAll('#', ''),
      radix: 16,
    );
    return v == null ? null : 0xFF000000 | v;
  }

  static String? _toHex(int? color) => color == null
      ? null
      : (color & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase();

  @override
  final String id;
  final String name;

  /// Valor mensal do vale.
  final int amountCents;
  final int position;

  /// Vale de uma casa: todos da casa veem e usam (null = vale pessoal).
  final String? householdId;

  /// Dia do mês em que o vale cai (renova). O mês do vale vai desse dia até
  /// a véspera dele no mês seguinte (ver `voucherCycleMonth`).
  final int reloadDay;

  /// O banco já tem a coluna reload_day (migração 0009).
  final bool hasReloadDayColumn;

  /// Meses ("2026-12") em que o que passou do valor do vale foi marcado
  /// como pago.
  final Set<String> paidMonths;

  /// O banco já tem a coluna paid_months dos vales (migração 0017).
  final bool hasPaidMonthsColumn;

  /// Num vale da casa: quem pagou no mercado o que passou do vale em cada mês
  /// ("2026-12" para o id da pessoa). O excedente fica só na lista dessa
  /// pessoa. Pagar no mercado não é o "Pago" do círculo: quem paga no
  /// crédito só marca Pago quando paga a fatura ([paidMonths]).
  final Map<String, String> overflowPayer;

  /// O banco já tem a coluna overflow_payer dos vales (migração 0028).
  final bool hasOverflowPayerColumn;

  /// Tipos de gasto em que o vale pode ser usado (Mercado, Gasolina...). Um
  /// vale pode servir para vários. Vazio = serve para tudo, como os vales
  /// sempre funcionaram.
  final List<String> uses;

  /// O banco já tem a coluna uses dos vales (migração 0025).
  final bool hasUsesColumn;

  /// Cor ARGB do cartão do vale (null = a cor padrão pela posição).
  final int? color;

  /// Segunda cor do cartão, numa faixa em diagonal (null = só uma cor).
  final int? accentColor;

  /// O banco já tem as colunas de cor dos vales (migração 0025).
  final bool hasColorColumn;

  /// O vale pode pagar um gasto do tipo [category].
  bool servesFor(String category) {
    if (uses.isEmpty) return true;
    final c = category.trim().toLowerCase();
    if (c.isEmpty) return true;
    return uses.any((u) => u.toLowerCase() == c);
  }

  /// Dono do vale (o banco preenche ao criar; só leitura no app). Só ele
  /// leva o vale para uma casa ou o traz de volta.
  final String? createdBy;

  /// O que passou do vale em [month] está marcado como pago.
  bool isPaidIn(YearMonth month) => paidMonths.contains(month.toKey());

  /// Quem pagou no mercado o que passou deste vale da casa em [month] (null:
  /// ainda não se sabe).
  String? payerIn(YearMonth month) => overflowPayer[month.toKey()];

  Voucher togglePaid(YearMonth month) {
    final key = month.toKey();
    final next = {...paidMonths};
    next.contains(key) ? next.remove(key) : next.add(key);
    return _with(paidMonths: next);
  }

  /// Vale da casa: diz quem pagou no mercado o que passou em [month] (null:
  /// ainda não se sabe). Trocar a pessoa tira o Pago do mês, porque ele era
  /// de quem pagava antes.
  Voucher withPayer(YearMonth month, String? userId) {
    final key = month.toKey();
    if (overflowPayer[key] == userId) return this;
    final next = {...overflowPayer};
    userId == null ? next.remove(key) : next[key] = userId;
    return _with(overflowPayer: next, paidMonths: {...paidMonths}..remove(key));
  }

  Voucher copyWith({
    String? name,
    int? amountCents,
    int? reloadDay,
    List<String>? uses,
  }) => _with(
    name: name,
    amountCents: amountCents,
    reloadDay: reloadDay,
    uses: uses,
  );

  /// Troca as cores do cartão (null na segunda = cartão de uma cor só).
  Voucher withColors(int color, int? accentColor) =>
      _with(color: color, accentColor: accentColor, setColors: true);

  Voucher _with({
    String? name,
    int? amountCents,
    int? reloadDay,
    Set<String>? paidMonths,
    Map<String, String>? overflowPayer,
    List<String>? uses,
    int? color,
    int? accentColor,
    bool setColors = false,
  }) => Voucher(
    id: id,
    name: name ?? this.name,
    amountCents: amountCents ?? this.amountCents,
    position: position,
    householdId: householdId,
    reloadDay: reloadDay ?? this.reloadDay,
    hasReloadDayColumn: hasReloadDayColumn,
    paidMonths: paidMonths ?? this.paidMonths,
    hasPaidMonthsColumn: hasPaidMonthsColumn,
    overflowPayer: overflowPayer ?? this.overflowPayer,
    hasOverflowPayerColumn: hasOverflowPayerColumn,
    uses: uses ?? this.uses,
    hasUsesColumn: hasUsesColumn,
    color: setColors ? color : this.color,
    accentColor: setColors ? accentColor : this.accentColor,
    hasColorColumn: hasColorColumn,
    createdBy: createdBy,
  );

  @override
  Map<String, dynamic> toMap() => {
    'id': id,
    'name': name,
    'amount_cents': amountCents,
    'position': position,
    // Só vai quando é de uma casa: assim os vales pessoais continuam salvando
    // mesmo antes de a migração 0009 (coluna household_id) ser aplicada.
    'household_id': ?householdId,
    // O dia só vai quando o banco já tem a coluna ou quando a pessoa escolheu
    // um dia: antes da migração 0009 os vales do dia 1 continuam salvando.
    if (hasReloadDayColumn || reloadDay != 1) 'reload_day': reloadDay,
    // Mesma ideia: antes da migração 0017 os vales continuam salvando; só a
    // marca de pago não fica.
    if (hasPaidMonthsColumn || paidMonths.isNotEmpty)
      'paid_months': paidMonths.toList()..sort(),
    // Quem pagou o excedente de um vale da casa: antes da migração 0028 o
    // vale continua salvando; só essa informação não fica.
    if (hasOverflowPayerColumn || overflowPayer.isNotEmpty)
      'overflow_payer': overflowPayer,
    // Mesma ideia: antes da migração 0025 os vales que servem para tudo
    // continuam salvando.
    if (hasUsesColumn || uses.isNotEmpty) 'uses': uses,
    // As cores também: sem a coluna, o vale salva com a cor padrão.
    if (hasColorColumn || color != null) 'color': _toHex(color),
    if (hasColorColumn || accentColor != null)
      'accent_color': _toHex(accentColor),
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
    this.householdId,
    this.userId,
  });

  factory VoucherExpense.fromMap(Map<String, dynamic> map) => VoucherExpense(
    id: map['id'] as String,
    month: YearMonth.parse(map['month'] as String),
    date: _parseDate(map['spent_on']) ?? DateTime.now(),
    category: (map['category'] as String?) ?? '',
    name: (map['name'] as String?) ?? '',
    amountCents: _int(map['amount_cents']),
    voucherId: map['voucher_id'] as String?,
    householdId: map['household_id'] as String?,
    userId: map['user_id'] as String?,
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

  /// Gasto lançado nos vales de uma casa (null = gasto pessoal).
  final String? householdId;

  /// Quem lançou o gasto (o banco preenche ao criar; só leitura no app).
  final String? userId;

  VoucherExpense copyWith({
    DateTime? date,
    String? category,
    String? name,
    int? amountCents,
    String? voucherId,
    bool clearVoucher = false,
    String? householdId,
    bool clearHousehold = false,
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
      householdId: clearHousehold ? null : (householdId ?? this.householdId),
      userId: userId,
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
    // Só vai quando é de uma casa (funciona antes da migração 0009).
    'household_id': ?householdId,
  };
}

/// Preço por quantidade do atacarejo: "a partir de 3 un, R$ 3,49 cada", ou a
/// caixa com 24 por R$ 83,76 (R$ 3,49 cada).
class PriceTier {
  const PriceTier({required this.minQuantity, required this.unitCents});

  factory PriceTier.fromMap(Map<String, dynamic> map) => PriceTier(
    minQuantity: _int(map['min'], 1),
    unitCents: _int(map['cents']),
  );

  /// Quantidade a partir da qual vale.
  final int minQuantity;

  /// Preço de cada unidade nessa faixa.
  final int unitCents;

  Map<String, dynamic> toMap() => {'min': minQuantity, 'cents': unitCents};

  @override
  bool operator ==(Object other) =>
      other is PriceTier &&
      other.minQuantity == minQuantity &&
      other.unitCents == unitCents;

  @override
  int get hashCode => Object.hash(minQuantity, unitCents);

  @override
  String toString() => 'PriceTier($minQuantity, $unitCents)';
}

/// Faixas válidas de [raw] (lista do banco), da menor quantidade para a
/// maior. Fica de fora o que não baixa o preço.
List<PriceTier> parsePriceTiers(dynamic raw) {
  if (raw is! List) return const [];
  return cleanPriceTiers([
    for (final t in raw)
      if (t is Map) PriceTier.fromMap(Map<String, dynamic>.from(t)),
  ]);
}

/// Ordena por quantidade e tira as faixas que não fazem sentido: de 1
/// unidade ou menos, sem preço, ou que não saem mais baratas que a anterior.
List<PriceTier> cleanPriceTiers(Iterable<PriceTier> tiers, {int? normalCents}) {
  final sorted =
      [
        for (final t in tiers)
          if (t.minQuantity > 1 && t.unitCents > 0) t,
      ]..sort((a, b) {
        final q = a.minQuantity.compareTo(b.minQuantity);
        return q != 0 ? q : a.unitCents.compareTo(b.unitCents);
      });
  final out = <PriceTier>[];
  var best = (normalCents != null && normalCents > 0) ? normalCents : null;
  for (final t in sorted) {
    if (out.isNotEmpty && out.last.minQuantity == t.minQuantity) continue;
    if (best != null && t.unitCents >= best) continue;
    out.add(t);
    best = t.unitCents;
  }
  return List.unmodifiable(out);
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
    this.barcode,
    this.householdId,
    this.companyId,
    this.marketId,
    this.launchedExpenseId,
    this.hasLaunchedColumn = false,
    this.boughtOn,
    this.hasBoughtOnColumn = false,
    this.inList = true,
    this.hasInListColumn = false,
    this.priceTiers = const [],
    this.hasPriceTiersColumn = false,
    this.prevPriceCents,
    this.hasPrevPriceColumn = false,
  });

  factory ShoppingItem.fromMap(Map<String, dynamic> map) => ShoppingItem(
    id: map['id'] as String,
    month: YearMonth.parse(map['month'] as String),
    name: (map['name'] as String?) ?? '',
    priceCents: _int(map['price_cents']),
    quantity: _int(map['quantity'], 1),
    checked: (map['checked'] as bool?) ?? false,
    barcode: map['barcode'] as String?,
    householdId: map['household_id'] as String?,
    companyId: map['company_id'] as String?,
    marketId: map['market_id'] as String?,
    launchedExpenseId: map['launched_expense_id'] as String?,
    hasLaunchedColumn: map.containsKey('launched_expense_id'),
    boughtOn: _parseDate(map['bought_on']),
    hasBoughtOnColumn: map.containsKey('bought_on'),
    inList: (map['in_list'] as bool?) ?? true,
    hasInListColumn: map.containsKey('in_list'),
    priceTiers: parsePriceTiers(map['price_tiers']),
    hasPriceTiersColumn: map.containsKey('price_tiers'),
    prevPriceCents: map['prev_price_cents'] == null
        ? null
        : _int(map['prev_price_cents']),
    hasPrevPriceColumn: map.containsKey('prev_price_cents'),
  );

  @override
  final String id;
  final YearMonth month;
  final String name;

  /// Preço unitário.
  final int priceCents;
  final int quantity;
  final bool checked;

  /// Código de barras, quando o item foi lido pela câmera.
  final String? barcode;

  /// Lista compartilhada de uma casa (null = lista pessoal).
  final String? householdId;

  /// Empresa dona do registro (null = pessoal ou casa).
  final String? companyId;

  /// Mercado da lista ([Market]). null = item de antes dos mercados; ele
  /// aparece no primeiro mercado do espaço.
  final String? marketId;

  /// Gasto em que este item já foi lançado (no vale, pela lista, ou pela
  /// nota fiscal). null = ainda não virou gasto. O banco limpa quando o
  /// gasto é apagado (migração 0030).
  final String? launchedExpenseId;

  /// O banco já tem a coluna launched_expense_id (migração 0030).
  final bool hasLaunchedColumn;

  /// Dia em que o item foi pego (check ou nota fiscal). null = sem check,
  /// ou de antes da migração 0032. A previsão usa para achar o dia da
  /// semana e a parte do mês mais baratos.
  final DateTime? boughtOn;

  /// O banco já tem a coluna bought_on (migração 0032).
  final bool hasBoughtOnColumn;

  /// Está na lista da vez. false = já foi pago num "Paguei" e ficou só no
  /// histórico (ver shopping_history.dart). Coluna da migração 0033.
  final bool inList;

  /// O banco já tem a coluna in_list (migração 0033).
  final bool hasInListColumn;

  /// Preços por quantidade (atacarejo), da menor quantidade para a maior.
  /// [priceCents] continua sendo o preço normal, de uma unidade. Coluna da
  /// migração 0034.
  final List<PriceTier> priceTiers;

  /// O banco já tem a coluna price_tiers (migração 0034).
  final bool hasPriceTiersColumn;

  /// Preço que este item tinha antes do atual, no mesmo mercado (a etiqueta
  /// lida de novo troca o preço da linha). Coluna da migração 0035.
  final int? prevPriceCents;

  /// O banco já tem a coluna prev_price_cents (migração 0035).
  final bool hasPrevPriceColumn;

  /// Já virou gasto: não entra de novo no "Lançar no vale".
  bool get launched => launchedExpenseId != null;

  /// Preço de cada unidade levando [quantity]: o da maior faixa alcançada,
  /// quando sai mais barato que o normal.
  int unitCentsFor(int quantity) {
    var best = priceCents;
    for (final t in priceTiers) {
      if (quantity >= t.minQuantity && (best <= 0 || t.unitCents < best)) {
        best = t.unitCents;
      }
    }
    return best;
  }

  /// Preço de cada unidade com a quantidade da lista.
  int get unitCents => unitCentsFor(quantity);

  /// A quantidade da lista já pegou um preço por quantidade.
  bool get tierApplied => unitCents != priceCents;

  /// A próxima faixa que baixaria o preço, ou null.
  PriceTier? get nextTier {
    final now = unitCents;
    for (final t in priceTiers) {
      if (t.minQuantity > quantity && (now <= 0 || t.unitCents < now)) {
        return t;
      }
    }
    return null;
  }

  int get totalCents => unitCents * quantity;

  ShoppingItem copyWith({
    String? name,
    int? priceCents,
    int? quantity,
    bool? checked,
    String? marketId,
    String? launchedExpenseId,
    DateTime? boughtOn,
    bool clearBoughtOn = false,
    bool? inList,
    // Troca o código de barras (outro tamanho do produto); null apaga.
    bool replaceBarcode = false,
    String? newBarcode,
    List<PriceTier>? priceTiers,
    // O preço que sai era só a sugestão (de outro mercado, talvez): não
    // vira o preço anterior.
    bool clearPrevPrice = false,
  }) => ShoppingItem(
    id: id,
    month: month,
    name: name ?? this.name,
    priceCents: priceCents ?? this.priceCents,
    quantity: quantity ?? this.quantity,
    checked: checked ?? this.checked,
    barcode: replaceBarcode ? newBarcode : barcode,
    householdId: householdId,
    companyId: companyId,
    marketId: marketId ?? this.marketId,
    launchedExpenseId: launchedExpenseId ?? this.launchedExpenseId,
    hasLaunchedColumn: hasLaunchedColumn,
    boughtOn: clearBoughtOn ? null : (boughtOn ?? this.boughtOn),
    hasBoughtOnColumn: hasBoughtOnColumn,
    inList: inList ?? this.inList,
    hasInListColumn: hasInListColumn,
    priceTiers: priceTiers ?? this.priceTiers,
    hasPriceTiersColumn: hasPriceTiersColumn,
    // Preço novo: o de antes fica guardado para a comparação no mesmo
    // mercado. Outro tamanho do produto (código trocado) começa do zero.
    prevPriceCents: replaceBarcode || clearPrevPrice
        ? null
        : (priceCents != null &&
                  priceCents != this.priceCents &&
                  this.priceCents > 0
              ? this.priceCents
              : prevPriceCents),
    hasPrevPriceColumn: hasPrevPriceColumn,
  );

  @override
  Map<String, dynamic> toMap() => {
    'id': id,
    'month': month.toKey(),
    'name': name,
    'price_cents': priceCents,
    'quantity': quantity,
    'checked': checked,
    'barcode': barcode,
    'household_id': householdId,
    if (companyId != null) 'company_id': companyId,
    // Só vai quando há mercado: assim a lista continua salvando mesmo antes
    // de a migração 0007 (coluna market_id) ser aplicada no banco.
    'market_id': ?marketId,
    // Mesma ideia: antes da migração 0030 a lista continua salvando; só a
    // marca de "já lançado" não fica.
    if (hasLaunchedColumn || launchedExpenseId != null)
      'launched_expense_id': launchedExpenseId,
    // Só vai quando o banco já tem a coluna (migração 0032).
    if (hasBoughtOnColumn) 'bought_on': _formatDate(boughtOn),
    // Idem para a 0033: sem a coluna, a lista continua salvando.
    if (hasInListColumn || !inList) 'in_list': inList,
    // 0034: sem a coluna, o repositório grava sem ela (coluna opcional).
    if (hasPriceTiersColumn || priceTiers.isNotEmpty)
      'price_tiers': [for (final t in priceTiers) t.toMap()],
    // 0035: idem.
    if (hasPrevPriceColumn || prevPriceCents != null)
      'prev_price_cents': prevPriceCents,
  };
}

/// Mercado da lista de compras. Cada mercado tem a sua lista em cada mês,
/// com itens, preços e quantidades próprios.
class Market implements Entity {
  const Market({
    required this.id,
    required this.name,
    this.position = 0,
    this.householdId,
    this.companyId,
    this.createdBy,
    this.color,
    this.accentColor,
  });

  factory Market.fromMap(Map<String, dynamic> map) => Market(
    id: map['id'] as String,
    name: (map['name'] as String?) ?? '',
    position: _int(map['position']),
    householdId: map['household_id'] as String?,
    companyId: map['company_id'] as String?,
    createdBy: map['user_id'] as String?,
    color: _hexColor(map['color']),
    accentColor: _hexColor(map['accent_color']),
  );

  /// Cor guardada como texto hexadecimal ('1F4FA8'), ou null.
  static int? _hexColor(Object? hex) {
    if (hex is! String) return null;
    final v = int.tryParse(hex.replaceAll('#', ''), radix: 16);
    return v == null ? null : 0xFF000000 | (v & 0xFFFFFF);
  }

  static String _hex(int color) =>
      (color & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase();

  @override
  final String id;
  final String name;

  /// Ordem dos mercados na barra (menor primeiro).
  final int position;

  /// Mercado de uma casa (null = mercado pessoal ou de empresa).
  final String? householdId;

  /// Mercado de uma empresa (null = mercado pessoal ou de casa).
  final String? companyId;

  /// Quem criou o mercado (o banco preenche; só leitura no app). Só essa
  /// pessoa leva a lista para uma casa ou a traz de volta.
  final String? createdBy;

  /// Cor principal e cor de destaque (ARGB) escolhidas para o mercado. Null
  /// = usa a combinação pronta (ver `marketColorsOf`). Vêm da migração 0027.
  final int? color;
  final int? accentColor;

  Market copyWith({
    String? name,
    int? position,
    int? color,
    int? accentColor,
  }) => Market(
    id: id,
    name: name ?? this.name,
    position: position ?? this.position,
    householdId: householdId,
    companyId: companyId,
    createdBy: createdBy,
    color: color ?? this.color,
    accentColor: accentColor ?? this.accentColor,
  );

  @override
  Map<String, dynamic> toMap() => {
    'id': id,
    'name': name,
    'position': position,
    'household_id': householdId,
    // Só vai quando existe, para funcionar também em banco sem empresas.
    'company_id': ?companyId,
    // Só vão quando escolhidas; num banco sem a migração 0027 o mercado
    // salva sem as cores.
    if (color != null) 'color': _hex(color!),
    if (accentColor != null) 'accent_color': _hex(accentColor!),
  };
}

/// Dinheiro extra que entrou num mês (botão "Receita extra" da tela inicial).
///
/// Cada receita é uma linha: um presente de 200 da mãe e, dias depois, 50 de
/// um amigo ficam separados, com o nome de cada uma, e o mês soma todas.
/// Antes era um valor só por mês, com o id derivado do usuário + mês (ver
/// `extraIncomeId`); essa linha antiga continua valendo como a primeira
/// receita do mês. O nome e a data vêm da migração 0020: num banco sem ela o
/// app grava sem nome.
class ExtraIncome implements Entity {
  const ExtraIncome({
    required this.id,
    required this.month,
    required this.amountCents,
    this.name = '',
    this.companyId,
    this.createdAt,
  });

  factory ExtraIncome.fromMap(Map<String, dynamic> map) => ExtraIncome(
    id: map['id'] as String,
    month: YearMonth.parse(map['month'] as String),
    amountCents: _int(map['amount_cents']),
    name: (map['name'] as String?) ?? '',
    companyId: map['company_id'] as String?,
    createdAt: DateTime.tryParse((map['created_at'] as String?) ?? ''),
  );

  @override
  final String id;
  final YearMonth month;
  final int amountCents;

  /// De onde veio ("Presente da mãe"); vazio nas receitas antigas.
  final String name;

  /// Empresa dona do registro (null = pessoal ou casa).
  final String? companyId;

  /// Quando foi lançada (o banco preenche), para manter a ordem da lista.
  final DateTime? createdAt;

  ExtraIncome copyWith({int? amountCents, String? name}) => ExtraIncome(
    id: id,
    month: month,
    amountCents: amountCents ?? this.amountCents,
    name: name ?? this.name,
    companyId: companyId,
    createdAt: createdAt,
  );

  @override
  Map<String, dynamic> toMap() => {
    'id': id,
    'month': month.toKey(),
    'amount_cents': amountCents,
    // Só vai quando tem, para gravar também em banco sem a migração 0020.
    if (name.isNotEmpty) 'name': name,
    if (companyId != null) 'company_id': companyId,
  };
}

/// Cartão de crédito. Só apelido, cor e fechamento: nenhum dado sensível.
class SpendleCard implements Entity {
  const SpendleCard({
    required this.id,
    required this.name,
    this.color = 0xFF4A6B32,
    this.closingDay = 1,
    this.position = 0,
    this.companyId,
  });

  factory SpendleCard.fromMap(Map<String, dynamic> map) => SpendleCard(
    id: map['id'] as String,
    name: (map['name'] as String?) ?? '',
    color: _parseHex(map['color'] as String?),
    closingDay: _int(map['closing_day'], 1),
    position: _int(map['position']),
    companyId: map['company_id'] as String?,
  );

  static int _parseHex(String? hex) {
    final v = int.tryParse((hex ?? '').replaceAll('#', ''), radix: 16);
    return v == null ? 0xFF4A6B32 : 0xFF000000 | v;
  }

  @override
  final String id;
  final String name;

  /// Cor ARGB do cartão desenhado.
  final int color;
  final int closingDay;
  final int position;

  /// Empresa dona do registro (null = pessoal ou casa).
  final String? companyId;

  SpendleCard copyWith({
    String? name,
    int? color,
    int? closingDay,
    int? position,
  }) => SpendleCard(
    id: id,
    name: name ?? this.name,
    color: color ?? this.color,
    closingDay: closingDay ?? this.closingDay,
    position: position ?? this.position,
    companyId: companyId,
  );

  @override
  Map<String, dynamic> toMap() => {
    'id': id,
    'name': name,
    'color': (color & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase(),
    'closing_day': closingDay,
    'position': position,
    if (companyId != null) 'company_id': companyId,
  };
}

/// Empresa que o usuário tem ou administra. Cada uma tem as próprias
/// despesas, gastos avulsos, cartões, receitas e lista de compras, separados
/// das finanças pessoais (registros com `company_id` vazio).
class Company implements Entity {
  const Company({
    required this.id,
    required this.name,
    this.revenueCents = 0,
    this.reserveCents = 0,
    this.closingDay = 1,
    this.position = 0,
  });

  factory Company.fromMap(Map<String, dynamic> map) => Company(
    id: map['id'] as String,
    name: (map['name'] as String?) ?? '',
    revenueCents: _int(map['revenue_cents']),
    reserveCents: _int(map['reserve_cents']),
    closingDay: _int(map['closing_day'], 1),
    position: _int(map['position']),
  );

  @override
  final String id;
  final String name;

  /// Receita que a empresa espera todo mês (faz o papel do salário).
  final int revenueCents;

  /// Reserva para gastos avulsos da empresa.
  final int reserveCents;

  /// Dia de fechamento usado nas despesas sem cartão.
  final int closingDay;
  final int position;

  /// As contas da empresa usam as mesmas regras das pessoais, com a receita
  /// no lugar do salário.
  UserSettings asSettings() => UserSettings(
    id: id,
    salaryCents: revenueCents,
    reserveCents: reserveCents,
    closingDay: closingDay,
  );

  Company copyWith({
    String? name,
    int? revenueCents,
    int? reserveCents,
    int? closingDay,
    int? position,
  }) => Company(
    id: id,
    name: name ?? this.name,
    revenueCents: revenueCents ?? this.revenueCents,
    reserveCents: reserveCents ?? this.reserveCents,
    closingDay: closingDay ?? this.closingDay,
    position: position ?? this.position,
  );

  @override
  Map<String, dynamic> toMap() => {
    'id': id,
    'name': name,
    'revenue_cents': revenueCents,
    'reserve_cents': reserveCents,
    'closing_day': closingDay,
    'position': position,
  };
}

/// Uma pessoa que recebe um vale da empresa, e quanto recebe por mês.
class VoucherRecipient {
  const VoucherRecipient({
    required this.id,
    required this.name,
    this.amountCents = 0,
  });

  factory VoucherRecipient.fromMap(Map<String, dynamic> map) =>
      VoucherRecipient(
        id: (map['id'] as String?) ?? '',
        name: (map['name'] as String?) ?? '',
        amountCents: _int(map['amount_cents']),
      );

  final String id;
  final String name;
  final int amountCents;

  VoucherRecipient copyWith({String? name, int? amountCents}) =>
      VoucherRecipient(
        id: id,
        name: name ?? this.name,
        amountCents: amountCents ?? this.amountCents,
      );

  Map<String, dynamic> toMap() => {
    'id': id,
    'name': name,
    'amount_cents': amountCents,
  };
}

/// Vale que uma empresa paga para as pessoas (vale-refeição,
/// vale-transporte...). A empresa não recebe vales: ela carrega o vale de
/// cada pessoa todo mês. Os vales ficam na aba Vales da empresa, fora das
/// despesas (migração 0024).
class CompanyVoucher implements Entity {
  const CompanyVoucher({
    required this.id,
    required this.companyId,
    required this.name,
    this.payDay = 1,
    this.recipients = const [],
    this.paidMonths = const {},
    this.position = 0,
  });

  factory CompanyVoucher.fromMap(Map<String, dynamic> map) => CompanyVoucher(
    id: map['id'] as String,
    companyId: map['company_id'] as String,
    name: (map['name'] as String?) ?? '',
    payDay: _int(map['pay_day'], 1).clamp(1, 31),
    recipients: [
      for (final r in (map['recipients'] as List?) ?? const [])
        if (r is Map) VoucherRecipient.fromMap(Map<String, dynamic>.from(r)),
    ],
    paidMonths: {
      for (final m in (map['paid_months'] as List?) ?? const []) m as String,
    },
    position: _int(map['position']),
  );

  @override
  final String id;

  /// Empresa que paga o vale.
  final String companyId;
  final String name;

  /// Dia do mês em que a empresa carrega o vale.
  final int payDay;

  /// Quem recebe e quanto, na ordem da lista.
  final List<VoucherRecipient> recipients;

  /// Meses ("2026-12") em que a empresa já carregou o vale.
  final Set<String> paidMonths;
  final int position;

  /// Quanto a empresa paga deste vale por mês, somando todo mundo.
  int get totalCents => recipients.fold<int>(0, (s, r) => s + r.amountCents);

  bool isPaidIn(YearMonth month) => paidMonths.contains(month.toKey());

  CompanyVoucher togglePaid(YearMonth month) {
    final key = month.toKey();
    final next = {...paidMonths};
    next.contains(key) ? next.remove(key) : next.add(key);
    return copyWith(paidMonths: next);
  }

  CompanyVoucher copyWith({
    String? name,
    int? payDay,
    List<VoucherRecipient>? recipients,
    Set<String>? paidMonths,
  }) => CompanyVoucher(
    id: id,
    companyId: companyId,
    name: name ?? this.name,
    payDay: payDay ?? this.payDay,
    recipients: recipients ?? this.recipients,
    paidMonths: paidMonths ?? this.paidMonths,
    position: position,
  );

  @override
  Map<String, dynamic> toMap() => {
    'id': id,
    'company_id': companyId,
    'name': name,
    'pay_day': payDay,
    'recipients': [for (final r in recipients) r.toMap()],
    'paid_months': paidMonths.toList()..sort(),
    'position': position,
  };
}

/// Como uma casa divide as despesas.
enum SplitMode {
  /// Sem divisão: cada um paga as contas que lançou na casa. Serve para quem
  /// mora junto mas não divide igual (um paga o aluguel, o outro o mercado).
  none('none', 'Sem divisão'),

  /// Partes iguais.
  equal('equal', 'Partes iguais'),

  /// Proporcional à renda: quem ganha mais paga mais.
  proportional('proportional', 'Proporcional à renda'),

  /// Junta a renda, paga a casa e divide a sobra igualmente para o lazer.
  pooled('pooled', 'Renda junta, sobra dividida');

  const SplitMode(this.key, this.label);
  final String key;
  final String label;

  /// Os modos que pedem a renda de cada um.
  bool get usesIncome => this == proportional || this == pooled;

  static SplitMode parse(String? key) =>
      values.firstWhere((m) => m.key == key, orElse: () => SplitMode.equal);
}

/// Casa compartilhada (casal, amigos que moram juntos...).
class Household implements Entity {
  const Household({
    required this.id,
    required this.name,
    required this.inviteCode,
    this.splitMode = SplitMode.equal,
    this.createdBy,
  });

  factory Household.fromMap(Map<String, dynamic> map) => Household(
    id: map['id'] as String,
    name: (map['name'] as String?) ?? 'Casa',
    inviteCode: (map['invite_code'] as String?) ?? '',
    splitMode: SplitMode.parse(map['split_mode'] as String?),
    createdBy: map['created_by'] as String?,
  );

  @override
  final String id;
  final String name;
  final String inviteCode;
  final SplitMode splitMode;
  final String? createdBy;

  Household copyWith({String? name, SplitMode? splitMode}) => Household(
    id: id,
    name: name ?? this.name,
    inviteCode: inviteCode,
    splitMode: splitMode ?? this.splitMode,
    createdBy: createdBy,
  );

  @override
  Map<String, dynamic> toMap() => {
    'id': id,
    'name': name,
    'invite_code': inviteCode,
    'split_mode': splitMode.key,
    if (createdBy != null) 'created_by': createdBy,
  };
}

/// Pessoa dentro de uma casa.
class HouseholdMember implements Entity {
  const HouseholdMember({
    required this.id,
    required this.householdId,
    required this.userId,
    this.displayName = '',
    this.incomeCents = 0,
  });

  factory HouseholdMember.fromMap(Map<String, dynamic> map) => HouseholdMember(
    id: map['id'] as String,
    householdId: map['household_id'] as String,
    userId: map['user_id'] as String,
    displayName: (map['display_name'] as String?) ?? '',
    incomeCents: _int(map['income_cents']),
  );

  @override
  final String id;
  final String householdId;
  final String userId;
  final String displayName;

  /// Renda informada para a divisão.
  final int incomeCents;

  HouseholdMember copyWith({String? displayName, int? incomeCents}) =>
      HouseholdMember(
        id: id,
        householdId: householdId,
        userId: userId,
        displayName: displayName ?? this.displayName,
        incomeCents: incomeCents ?? this.incomeCents,
      );

  @override
  Map<String, dynamic> toMap() => {
    'id': id,
    'household_id': householdId,
    'user_id': userId,
    'display_name': displayName,
    'income_cents': incomeCents,
  };
}

/// Produto já comprado: guarda o último preço pago (e o anterior) para
/// preencher a lista de compras e mostrar o que subiu.
class Product implements Entity {
  const Product({
    required this.id,
    required this.name,
    this.barcode,
    this.lastPriceCents = 0,
    this.prevPriceCents,
    this.lastBoughtOn,
  });

  factory Product.fromMap(Map<String, dynamic> map) => Product(
    id: map['id'] as String,
    name: (map['name'] as String?) ?? '',
    barcode: map['barcode'] as String?,
    lastPriceCents: _int(map['last_price_cents']),
    prevPriceCents: map['prev_price_cents'] == null
        ? null
        : _int(map['prev_price_cents']),
    lastBoughtOn: _parseDate(map['last_bought_on']),
  );

  @override
  final String id;
  final String name;
  final String? barcode;
  final int lastPriceCents;
  final int? prevPriceCents;
  final DateTime? lastBoughtOn;

  /// Variação em relação ao preço anterior (positivo = subiu).
  int get priceChangeCents => prevPriceCents == null || prevPriceCents == 0
      ? 0
      : lastPriceCents - prevPriceCents!;

  /// Registra um novo preço pago. Preço igual não mexe no histórico.
  Product withNewPrice(int cents, {DateTime? on, String? name}) {
    if (cents <= 0) return this;
    final changed = cents != lastPriceCents;
    return Product(
      id: id,
      name: name ?? this.name,
      barcode: barcode,
      lastPriceCents: cents,
      prevPriceCents: changed && lastPriceCents > 0
          ? lastPriceCents
          : prevPriceCents,
      lastBoughtOn: on ?? DateTime.now(),
    );
  }

  @override
  Map<String, dynamic> toMap() => {
    'id': id,
    'name': name,
    'barcode': barcode,
    'last_price_cents': lastPriceCents,
    'prev_price_cents': prevPriceCents,
    'last_bought_on': _formatDate(lastBoughtOn),
  };
}

/// Chave normalizada de um nome de produto ("Leite  Integral 1L" →
/// "leite integral 1l"), usada para achar o mesmo produto digitado de novo.
String normalizeProductName(String name) {
  const from = 'áàâãäéèêëíìîïóòôõöúùûüçñ';
  const to = 'aaaaaeeeeiiiiooooouuuucn';
  final lower = name.toLowerCase();
  final buffer = StringBuffer();
  for (final ch in lower.split('')) {
    final i = from.indexOf(ch);
    buffer.write(i >= 0 ? to[i] : ch);
  }
  return buffer
      .toString()
      .replaceAll(RegExp(r'[^a-z0-9 ]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

/// Financiamento de valor alto (apartamento, carro...), com tabela SAC ou
/// Price e amortizações extras. A parcela de cada mês entra na fatura.
class Financing implements Entity {
  const Financing({
    required this.id,
    required this.name,
    required this.principalCents,
    required this.ratePercent,
    required this.firstMonth,
    required this.termMonths,
    this.ratePeriod = RatePeriod.year,
    this.system = AmortizationSystem.price,
    this.paidMonths = const {},
    this.extraPayments = const [],
    this.createdBy,
    this.householdId,
  });

  factory Financing.fromMap(Map<String, dynamic> map) => Financing(
    id: map['id'] as String,
    name: (map['name'] as String?) ?? '',
    principalCents: _int(map['principal_cents']),
    ratePercent: _double(map['rate_percent']),
    ratePeriod: RatePeriod.parse(map['rate_period'] as String?),
    system: AmortizationSystem.parse(map['system'] as String?),
    termMonths: _int(map['term_months'], 1),
    firstMonth: YearMonth.parse(map['first_month'] as String),
    paidMonths: {
      for (final m in (map['paid_months'] as List?) ?? const []) m as String,
    },
    extraPayments: [
      for (final e in (map['extra_payments'] as List?) ?? const [])
        ExtraPayment.fromMap(Map<String, dynamic>.from(e as Map)),
    ],
    createdBy: map['user_id'] as String?,
    householdId: map['household_id'] as String?,
  );

  static double _double(dynamic value) => switch (value) {
    null => 0,
    num n => n.toDouble(),
    String s => double.tryParse(s) ?? 0,
    _ => 0,
  };

  @override
  final String id;
  final String name;

  /// Valor financiado (sem a entrada).
  final int principalCents;

  /// Taxa de juros em %, no período [ratePeriod].
  final double ratePercent;
  final RatePeriod ratePeriod;
  final AmortizationSystem system;

  /// Prazo contratado, em meses.
  final int termMonths;

  /// Mês da primeira parcela.
  final YearMonth firstMonth;

  /// Meses (`YYYY-MM`) em que a parcela foi marcada como paga.
  final Set<String> paidMonths;

  /// Amortizações extras, em ordem de mês.
  final List<ExtraPayment> extraPayments;

  /// Quem lançou (preenchido pelo banco).
  final String? createdBy;

  /// Casa em que o financiamento aparece (migração 0031), ou null quando é
  /// só de quem lançou. Só quem lançou muda, mas todos da casa veem.
  final String? householdId;

  double get monthlyRateValue => monthlyRate(ratePercent, ratePeriod);

  /// Tabela com as amortizações extras.
  FinancingPlan get plan => FinancingPlan.build(
    principalCents: principalCents,
    monthlyRate: monthlyRateValue,
    termMonths: termMonths,
    system: system,
    firstMonth: firstMonth,
    extras: extraPayments,
  );

  /// Juros que as amortizações extras evitaram.
  int get interestSaved => interestSavedCents(
    principalCents: principalCents,
    monthlyRate: monthlyRateValue,
    termMonths: termMonths,
    system: system,
    firstMonth: firstMonth,
    extras: extraPayments,
  );

  bool isPaidIn(YearMonth month) => paidMonths.contains(month.toKey());

  Financing copyWith({
    String? name,
    int? principalCents,
    double? ratePercent,
    RatePeriod? ratePeriod,
    AmortizationSystem? system,
    int? termMonths,
    YearMonth? firstMonth,
    Set<String>? paidMonths,
    List<ExtraPayment>? extraPayments,
  }) => Financing(
    id: id,
    name: name ?? this.name,
    principalCents: principalCents ?? this.principalCents,
    ratePercent: ratePercent ?? this.ratePercent,
    ratePeriod: ratePeriod ?? this.ratePeriod,
    system: system ?? this.system,
    termMonths: termMonths ?? this.termMonths,
    firstMonth: firstMonth ?? this.firstMonth,
    paidMonths: paidMonths ?? this.paidMonths,
    extraPayments: extraPayments ?? this.extraPayments,
    createdBy: createdBy,
    householdId: householdId,
  );

  Financing togglePaid(YearMonth month) {
    final key = month.toKey();
    final next = {...paidMonths};
    next.contains(key) ? next.remove(key) : next.add(key);
    return copyWith(paidMonths: next);
  }

  Financing addExtra(ExtraPayment extra) => copyWith(
    extraPayments: [...extraPayments, extra]
      ..sort((a, b) => a.month.compareTo(b.month)),
  );

  Financing removeExtraAt(int index) =>
      copyWith(extraPayments: [...extraPayments]..removeAt(index));

  @override
  Map<String, dynamic> toMap() => {
    'id': id,
    'name': name,
    'principal_cents': principalCents,
    'rate_percent': ratePercent,
    'rate_period': ratePeriod.id,
    'system': system.id,
    'term_months': termMonths,
    'first_month': firstMonth.toKey(),
    'paid_months': paidMonths.toList()..sort(),
    'extra_payments': [for (final e in extraPayments) e.toMap()],
    // Só manda a casa quando há uma: o banco antigo (sem a 0031) não tem a
    // coluna, e o financiamento pessoal continua salvando nele.
    if (householdId != null) 'household_id': householdId,
  };
}

/// Meta de economia (apartamento, viagem, reserva...). Pode ser só de uma
/// pessoa ou de várias: quem entra com o [inviteCode] vira participante e
/// guarda junto. O progresso é a soma dos [GoalContribution].
class Goal implements Entity {
  const Goal({
    required this.id,
    required this.name,
    required this.targetCents,
    this.targetMonth,
    this.inviteCode = '',
    this.createdBy,
    this.createdAt,
  });

  factory Goal.fromMap(Map<String, dynamic> map) {
    final month = map['target_month'] as String?;
    return Goal(
      id: map['id'] as String,
      name: (map['name'] as String?) ?? '',
      targetCents: _int(map['target_cents']),
      targetMonth: month == null || month.isEmpty
          ? null
          : YearMonth.parse(month),
      inviteCode: (map['invite_code'] as String?) ?? '',
      createdBy: map['created_by'] as String?,
      createdAt: map['created_at'] == null
          ? null
          : DateTime.tryParse(map['created_at'] as String),
    );
  }

  @override
  final String id;
  final String name;

  /// Valor que se quer juntar.
  final int targetCents;

  /// Mês em que se quer chegar no valor (null = sem prazo).
  final YearMonth? targetMonth;

  /// Código para outra pessoa entrar na meta (gerado pelo servidor).
  final String inviteCode;

  /// Quem criou (só essa pessoa exclui a meta para todos).
  final String? createdBy;
  final DateTime? createdAt;

  Goal copyWith({
    String? name,
    int? targetCents,
    YearMonth? targetMonth,
    bool clearTargetMonth = false,
  }) => Goal(
    id: id,
    name: name ?? this.name,
    targetCents: targetCents ?? this.targetCents,
    targetMonth: clearTargetMonth ? null : (targetMonth ?? this.targetMonth),
    inviteCode: inviteCode,
    createdBy: createdBy,
    createdAt: createdAt,
  );

  /// Só o que os participantes podem mudar: o código e o criador ficam com o
  /// servidor.
  @override
  Map<String, dynamic> toMap() => {
    'id': id,
    'name': name,
    'target_cents': targetCents,
    'target_month': targetMonth?.toKey(),
  };
}

/// Pessoa que participa de uma meta.
class GoalMember implements Entity {
  const GoalMember({
    required this.id,
    required this.goalId,
    required this.userId,
    this.displayName = '',
  });

  factory GoalMember.fromMap(Map<String, dynamic> map) => GoalMember(
    id: map['id'] as String,
    goalId: map['goal_id'] as String,
    userId: map['user_id'] as String,
    displayName: (map['display_name'] as String?) ?? '',
  );

  @override
  final String id;
  final String goalId;
  final String userId;
  final String displayName;

  GoalMember copyWith({String? displayName}) => GoalMember(
    id: id,
    goalId: goalId,
    userId: userId,
    displayName: displayName ?? this.displayName,
  );

  @override
  Map<String, dynamic> toMap() => {
    'id': id,
    'goal_id': goalId,
    'user_id': userId,
    'display_name': displayName,
  };
}

/// Dinheiro guardado numa meta (valor positivo) ou tirado dela (negativo).
class GoalContribution implements Entity {
  const GoalContribution({
    required this.id,
    required this.goalId,
    required this.userId,
    required this.amountCents,
    required this.date,
    this.note = '',
  });

  factory GoalContribution.fromMap(Map<String, dynamic> map) =>
      GoalContribution(
        id: map['id'] as String,
        goalId: map['goal_id'] as String,
        userId: (map['user_id'] as String?) ?? '',
        amountCents: _int(map['amount_cents']),
        date: _parseDate(map['contributed_on']) ?? DateTime.now(),
        note: (map['note'] as String?) ?? '',
      );

  @override
  final String id;
  final String goalId;

  /// Quem guardou. Cada pessoa só edita e exclui os próprios.
  final String userId;
  final int amountCents;
  final DateTime date;
  final String note;

  bool get isWithdrawal => amountCents < 0;

  GoalContribution copyWith({int? amountCents, DateTime? date, String? note}) =>
      GoalContribution(
        id: id,
        goalId: goalId,
        userId: userId,
        amountCents: amountCents ?? this.amountCents,
        date: date ?? this.date,
        note: note ?? this.note,
      );

  @override
  Map<String, dynamic> toMap() => {
    'id': id,
    'goal_id': goalId,
    'user_id': userId,
    'amount_cents': amountCents,
    'contributed_on': _formatDate(date),
    'note': note,
  };
}

/// Férias ou 13º salário que o usuário espera receber (tabela da migração
/// 0011). O app guarda só o que a pessoa digita; os valores líquidos são
/// calculados em `core/labor_benefits.dart`.
enum SalaryBenefitKind {
  vacation('vacation'),
  thirteenth('thirteenth');

  const SalaryBenefitKind(this.key);
  final String key;

  static SalaryBenefitKind parse(String? v) =>
      v == thirteenth.key ? thirteenth : vacation;
}

class SalaryBenefit implements Entity {
  const SalaryBenefit({
    required this.id,
    required this.kind,
    this.monthlyCents = 0,
    this.variableAvgCents = 0,
    this.dependents = 0,
    this.startDate,
    this.days = 30,
    this.soldDays = 0,
    this.advance13th = false,
    this.year,
    this.months = 12,
    this.admissionDate,
    this.firstInstallmentCents,
    this.secondInstallmentCents,
    this.hasSecondInstallmentColumn = false,
  });

  factory SalaryBenefit.fromMap(Map<String, dynamic> map) => SalaryBenefit(
    id: map['id'] as String,
    kind: SalaryBenefitKind.parse(map['kind'] as String?),
    monthlyCents: _int(map['monthly_cents']),
    variableAvgCents: _int(map['variable_avg_cents']),
    dependents: _int(map['dependents']),
    startDate: _parseDate(map['start_date']),
    days: _int(map['days'], 30),
    soldDays: _int(map['sold_days']),
    advance13th: (map['advance_13th'] as bool?) ?? false,
    year: map['year'] == null ? null : _int(map['year']),
    months: _int(map['months'], 12),
    admissionDate: _parseDate(map['admission_date']),
    firstInstallmentCents: map['first_installment_cents'] == null
        ? null
        : _int(map['first_installment_cents']),
    secondInstallmentCents: map['second_installment_cents'] == null
        ? null
        : _int(map['second_installment_cents']),
    hasSecondInstallmentColumn: map.containsKey('second_installment_cents'),
  );

  @override
  final String id;
  final SalaryBenefitKind kind;

  /// Salário bruto mensal (antes de INSS e IR).
  final int monthlyCents;

  /// Média de horas extras, comissões e adicionais que entram na conta.
  final int variableAvgCents;

  /// Dependentes para o Imposto de Renda.
  final int dependents;

  // Férias
  final DateTime? startDate;
  final int days;

  /// Dias vendidos (abono pecuniário).
  final int soldDays;

  /// Pediu o adiantamento do 13º junto com as férias.
  final bool advance13th;

  // 13º
  final int? year;

  /// Meses que contam para o 13º (1 a 12).
  final int months;

  /// Data de admissão, usada para sugerir os meses do 13º.
  final DateTime? admissionDate;

  /// 1ª parcela do 13º que a pessoa realmente recebeu (opcional). A lei manda
  /// pagar metade do salário do mês anterior, que difere da metade do 13º
  /// quando o salário mudou no ano.
  final int? firstInstallmentCents;

  /// 2ª parcela do 13º que a pessoa realmente recebeu (opcional). A empresa
  /// pode pagar mais ou menos que a conta (médias, adicionais, arredondamento
  /// da folha); com o valor, o app usa o que caiu de verdade.
  final int? secondInstallmentCents;

  /// O banco já tem a coluna second_installment_cents (migração 0029). Sem
  /// ela, o campo só vai na gravação quando tem valor, para o resto salvar.
  final bool hasSecondInstallmentColumn;

  bool get isVacation => kind == SalaryBenefitKind.vacation;

  SalaryBenefit copyWith({
    int? monthlyCents,
    int? variableAvgCents,
    int? dependents,
    DateTime? startDate,
    int? days,
    int? soldDays,
    bool? advance13th,
    int? year,
    int? months,
    DateTime? admissionDate,
    int? firstInstallmentCents,
    int? secondInstallmentCents,
  }) => SalaryBenefit(
    id: id,
    kind: kind,
    monthlyCents: monthlyCents ?? this.monthlyCents,
    variableAvgCents: variableAvgCents ?? this.variableAvgCents,
    dependents: dependents ?? this.dependents,
    startDate: startDate ?? this.startDate,
    days: days ?? this.days,
    soldDays: soldDays ?? this.soldDays,
    advance13th: advance13th ?? this.advance13th,
    year: year ?? this.year,
    months: months ?? this.months,
    admissionDate: admissionDate ?? this.admissionDate,
    firstInstallmentCents: firstInstallmentCents ?? this.firstInstallmentCents,
    secondInstallmentCents:
        secondInstallmentCents ?? this.secondInstallmentCents,
    hasSecondInstallmentColumn: hasSecondInstallmentColumn,
  );

  @override
  Map<String, dynamic> toMap() => {
    'id': id,
    'kind': kind.key,
    'monthly_cents': monthlyCents,
    'variable_avg_cents': variableAvgCents,
    'dependents': dependents,
    'start_date': _formatDate(startDate),
    'days': days,
    'sold_days': soldDays,
    'advance_13th': advance13th,
    'year': year,
    'months': months,
    'admission_date': _formatDate(admissionDate),
    'first_installment_cents': firstInstallmentCents,
    if (hasSecondInstallmentColumn || secondInstallmentCents != null)
      'second_installment_cents': secondInstallmentCents,
  };
}
