/// Compras achadas nas notificações dos bancos.
///
/// Ao abrir o app (e ao voltar para ele), o Spendle busca as notificações
/// que o serviço do Android guardou, lê cada uma com
/// [parsePurchaseNotification] e monta uma lista de compras:
///
/// - quando a notificação diz o tipo (débito, à vista ou "em 3x"), a compra
///   já entra no Spendle sozinha (se a opção estiver ligada) e fica 30 dias
///   na lista, para dar para excluir;
/// - quando não diz (crédito sem parcelas, como no Nubank), a compra espera
///   o usuário marcar se é avulso ou parcelado.
///
/// A lista fica só neste aparelho (SharedPreferences). O texto das
/// notificações não é guardado: só o que foi lido dele (loja, valor, data,
/// banco, final do cartão).
library;

import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/billing.dart';
import '../../core/voucher_cycle.dart';
import '../../data/models/models.dart';
import '../expenses/installment_value.dart';
import '../../state/providers.dart';
import 'notification_bridge.dart';
import 'purchase_parser.dart';
import 'voucher_excess.dart';

enum DetectedStatus { pending, added }

/// Compra achada numa notificação.
class DetectedPurchase {
  const DetectedPurchase({
    required this.id,
    required this.key,
    required this.bank,
    required this.name,
    required this.totalCents,
    required this.date,
    this.kind = PurchaseKind.unknown,
    this.installments,
    this.cardId,
    this.companyId,
    this.cardEnding,
    this.debit = false,
    this.status = DetectedStatus.pending,
    this.recordId,
    this.recordIsOneOff = false,
    this.addedAt,
    this.voucherId,
  });

  factory DetectedPurchase.fromJson(Map<String, dynamic> m) => DetectedPurchase(
    id: m['id'] as String,
    key: m['key'] as String,
    bank: m['bank'] as String,
    name: m['name'] as String,
    totalCents: (m['total'] as num).toInt(),
    date: DateTime.fromMillisecondsSinceEpoch((m['date'] as num).toInt()),
    kind: PurchaseKind.values.byName((m['kind'] as String?) ?? 'unknown'),
    installments: (m['n'] as num?)?.toInt(),
    cardId: m['card'] as String?,
    companyId: m['company'] as String?,
    cardEnding: m['ending'] as String?,
    debit: (m['debit'] as bool?) ?? false,
    status: DetectedStatus.values.byName((m['status'] as String?) ?? 'pending'),
    recordId: m['record'] as String?,
    recordIsOneOff: (m['oneOff'] as bool?) ?? false,
    addedAt: m['addedAt'] == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch((m['addedAt'] as num).toInt()),
    voucherId: m['voucher'] as String?,
  );

  final String id;

  /// Identifica a mesma compra se a notificação aparecer de novo.
  final String key;
  final String bank;
  final String name;
  final int totalCents;
  final DateTime date;
  final PurchaseKind kind;
  final int? installments;
  final String? cardId;

  /// Empresa do cartão (null = pessoal).
  final String? companyId;
  final String? cardEnding;
  final bool debit;
  final DetectedStatus status;

  /// Despesa ou gasto avulso criado no Spendle, para poder excluir depois.
  final String? recordId;
  final bool recordIsOneOff;
  final DateTime? addedAt;

  /// Vale da casa cujo excedente esta compra pagou (ver voucher_excess.dart).
  /// A compra não vira gasto avulso: o excedente já está na lista.
  final String? voucherId;

  bool get isPending => status == DetectedStatus.pending;
  bool get kindKnown => kind != PurchaseKind.unknown;

  DetectedPurchase copyWith({
    String? name,
    PurchaseKind? kind,
    int? installments,
    bool clearInstallments = false,
    String? cardId,
    bool clearCard = false,
    String? companyId,
    DetectedStatus? status,
    String? recordId,
    bool clearRecord = false,
    bool? recordIsOneOff,
    DateTime? addedAt,
    String? voucherId,
    bool clearVoucher = false,
  }) => DetectedPurchase(
    id: id,
    key: key,
    bank: bank,
    name: name ?? this.name,
    totalCents: totalCents,
    date: date,
    kind: kind ?? this.kind,
    installments: clearInstallments
        ? null
        : (installments ?? this.installments),
    cardId: clearCard ? null : (cardId ?? this.cardId),
    companyId: clearCard ? null : (companyId ?? this.companyId),
    cardEnding: cardEnding,
    debit: debit,
    status: status ?? this.status,
    recordId: clearRecord ? null : (recordId ?? this.recordId),
    recordIsOneOff: recordIsOneOff ?? this.recordIsOneOff,
    addedAt: addedAt ?? this.addedAt,
    voucherId: clearVoucher ? null : (voucherId ?? this.voucherId),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'key': key,
    'bank': bank,
    'name': name,
    'total': totalCents,
    'date': date.millisecondsSinceEpoch,
    'kind': kind.name,
    'n': installments,
    'card': cardId,
    'company': companyId,
    'ending': cardEnding,
    'debit': debit,
    'status': status.name,
    'record': recordId,
    'oneOff': recordIsOneOff,
    'addedAt': addedAt?.millisecondsSinceEpoch,
    'voucher': voucherId,
  };
}

/// Chave da compra: o mesmo banco, valor, loja e minuto é a mesma compra.
String purchaseKey(String package, ParsedPurchase p) {
  final minute = p.date.millisecondsSinceEpoch ~/ 60000;
  return '$package|${p.totalCents}|${plainText(p.name)}|$minute';
}

/// Monta a compra achada a partir da notificação lida, já com o cartão do
/// mesmo banco (se houver um).
DetectedPurchase detectedFrom(
  String package,
  ParsedPurchase p, {
  required String id,
  required List<SpendleCard> cards,
}) {
  final cardId = p.debit
      ? null
      : matchCardId(
          bank: p.bank,
          ending: p.cardEnding,
          cards: [for (final c in cards) (c.id, c.name)],
        );
  return DetectedPurchase(
    id: id,
    key: purchaseKey(package, p),
    bank: p.bank,
    name: p.name,
    totalCents: p.totalCents,
    date: p.date,
    kind: p.kind,
    installments: p.installments,
    cardId: cardId,
    companyId: cards.where((c) => c.id == cardId).firstOrNull?.companyId,
    cardEnding: p.cardEnding,
    debit: p.debit,
  );
}

/// O registro que a compra vira no Spendle: um gasto avulso, ou uma despesa
/// parcelada a partir da fatura em que a compra cai (as mesmas regras da
/// nota fiscal). O gasto avulso no cartão também entra na fatura (no dia do
/// fechamento ou depois, no mês seguinte); no débito ou sem cartão, fica no
/// mês da compra.
Entity recordFor(
  DetectedPurchase p, {
  required String id,
  required int closingDay,
  int? cardClosingDay,
}) {
  if (p.kind == PurchaseKind.installments) {
    final n = (p.installments ?? 2).clamp(2, 420);
    return Expense(
      id: id,
      name: p.name,
      amountCents: installmentFromTotal(p.totalCents, n),
      totalCents: p.totalCents,
      startMonth: billMonthFor(p.date, closingDay),
      installments: n,
      purchaseDate: p.date,
      cardId: p.cardId,
      companyId: p.companyId,
    );
  }
  return OneOffExpense(
    id: id,
    month: oneOffMonthFor(p.date, p.debit ? null : cardClosingDay),
    name: p.name,
    amountCents: p.totalCents,
    cardId: p.cardId,
    companyId: p.companyId,
  );
}

class NotificationPurchasesState {
  const NotificationPurchasesState({
    this.loaded = false,
    this.enabled = false,
    this.autoAdd = true,
    this.items = const [],
  });

  final bool loaded;

  /// A leitura das notificações está ligada (começa desligada).
  final bool enabled;

  /// Compras com tipo conhecido entram no Spendle sem perguntar.
  final bool autoAdd;
  final List<DetectedPurchase> items;

  List<DetectedPurchase> get pending =>
      items.where((p) => p.isPending).toList();
  List<DetectedPurchase> get added => items.where((p) => !p.isPending).toList();

  /// Compras que esperam o usuário marcar o tipo.
  int get toMark => items.where((p) => p.isPending && !p.kindKnown).length;

  NotificationPurchasesState copyWith({
    bool? loaded,
    bool? enabled,
    bool? autoAdd,
    List<DetectedPurchase>? items,
  }) => NotificationPurchasesState(
    loaded: loaded ?? this.loaded,
    enabled: enabled ?? this.enabled,
    autoAdd: autoAdd ?? this.autoAdd,
    items: items ?? this.items,
  );
}

class NotificationPurchases extends Notifier<NotificationPurchasesState> {
  static const _kEnabled = 'notifications.enabled';
  static const _kAutoAdd = 'notifications.autoAdd';
  static const _kItems = 'notifications.purchases';
  static const _kSeen = 'notifications.seen';

  /// Quanto tempo as compras já adicionadas ficam na lista.
  static const keepAdded = Duration(days: 30);

  /// Quanto tempo uma compra já vista não é lida de novo.
  static const keepSeen = Duration(days: 60);

  Map<String, int> _seen = {};
  bool _syncing = false;

  @override
  NotificationPurchasesState build() => const NotificationPurchasesState();

  NotificationBridge get _bridge => ref.read(notificationBridgeProvider);

  Future<void> load() async {
    if (state.loaded) return;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kItems);
    final items = <DetectedPurchase>[];
    if (raw != null) {
      try {
        for (final m in jsonDecode(raw) as List) {
          items.add(DetectedPurchase.fromJson(m as Map<String, dynamic>));
        }
      } catch (_) {
        // Lista corrompida: começa do zero em vez de travar o app.
      }
    }
    try {
      _seen = {
        for (final e
            in (jsonDecode(prefs.getString(_kSeen) ?? '{}') as Map).entries)
          e.key as String: (e.value as num).toInt(),
      };
    } catch (_) {
      _seen = {};
    }
    state = NotificationPurchasesState(
      loaded: true,
      enabled: prefs.getBool(_kEnabled) ?? false,
      autoAdd: prefs.getBool(_kAutoAdd) ?? true,
      items: _prune(items),
    );
  }

  List<DetectedPurchase> _prune(List<DetectedPurchase> items) {
    final now = DateTime.now();
    return [
      for (final p in items)
        if (p.isPending ||
            p.addedAt == null ||
            now.difference(p.addedAt!) < keepAdded)
          p,
    ];
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _kItems,
      jsonEncode([for (final p in state.items) p.toJson()]),
    );
    final limit = DateTime.now().subtract(keepSeen).millisecondsSinceEpoch;
    _seen.removeWhere((_, t) => t < limit);
    await prefs.setString(_kSeen, jsonEncode(_seen));
  }

  Future<void> setEnabled(bool on) async {
    await load();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kEnabled, on);
    state = state.copyWith(enabled: on);
    if (_bridge.supported) {
      await _bridge.configure(enabled: on, packages: bankPackages);
    }
  }

  /// Apaga deste aparelho as compras lidas das notificações e desliga a
  /// leitura. Usado ao sair da conta e ao excluí-la, para a próxima pessoa
  /// que entrar no aparelho não ver as compras da anterior.
  Future<void> clearDevice() async {
    _seen = {};
    state = const NotificationPurchasesState(loaded: true);
    await forgetDevice(_bridge);
  }

  /// Apaga as compras e a leitura deste aparelho sem precisar do estado: serve
  /// também quando a sessão acaba fora do menu (outro aparelho, conta
  /// excluída). Cada passo segue mesmo se o anterior falhar.
  static Future<void> forgetDevice(NotificationBridge bridge) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final k in [_kEnabled, _kAutoAdd, _kItems, _kSeen]) {
        await prefs.remove(k);
      }
    } catch (e) {
      debugPrint('Spendle: não consegui apagar as compras do aparelho: $e');
    }
    if (!bridge.supported) return;
    try {
      await bridge.configure(enabled: false, packages: const []);
      // Joga fora o que o Android guardou e ainda não foi lido.
      await bridge.drain();
    } catch (e) {
      debugPrint('Spendle: não consegui desligar a leitura: $e');
    }
  }

  /// As compras guardadas neste aparelho, para o arquivo de dados.
  Future<List<Map<String, dynamic>>> exportDevice() async {
    await load();
    return [for (final p in state.items) p.toJson()];
  }

  Future<void> setAutoAdd(bool on) async {
    await load();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kAutoAdd, on);
    state = state.copyWith(autoAdd: on);
  }

  /// Busca as notificações novas, monta as compras e adiciona sozinho as que
  /// já têm tipo (se [NotificationPurchasesState.autoAdd]). Devolve quantas
  /// compras esperam o usuário marcar.
  Future<int> sync() async {
    await load();
    if (!state.enabled || !_bridge.supported || _syncing) return state.toMark;
    final data = ref.read(spendleDataProvider).value;
    if (data == null) return state.toMark;
    _syncing = true;
    try {
      // Confirma ao serviço do Android que a leitura está ligada e quais são
      // os bancos: a lista muda entre versões do app e o serviço só a recebia
      // ao ligar a leitura.
      try {
        await _bridge.configure(enabled: true, packages: bankPackages);
      } catch (e) {
        debugPrint('Spendle: não consegui configurar a leitura: $e');
      }
      final raw = await _bridge.drain();
      final known = {for (final p in state.items) p.key};
      final fresh = <DetectedPurchase>[];
      for (final n in raw) {
        final parsed = parsePurchaseNotification(
          package: n.package,
          title: n.title,
          text: n.text,
          postedAt: n.postedAt,
        );
        if (parsed == null) continue;
        final key = purchaseKey(n.package, parsed);
        if (known.contains(key) || _seen.containsKey(key)) continue;
        known.add(key);
        _seen[key] = DateTime.now().millisecondsSinceEpoch;
        fresh.add(
          detectedFrom(n.package, parsed, id: newId(), cards: data.cards),
        );
      }
      if (fresh.isNotEmpty) {
        state = state.copyWith(items: [...state.items, ...fresh]);
        await _save();
      }
      // Antes de adicionar sozinho: a compra que pagou o que passou de um
      // vale da casa não vira gasto avulso.
      await linkVoucherExcess();
      // addToSpendle pula as que o vale já levou (não estão mais pendentes).
      if (fresh.isNotEmpty) {
        if (state.autoAdd) {
          await addToSpendle({
            for (final p in fresh)
              if (p.kindKnown) p.id,
          });
        }
      }
      state = state.copyWith(items: _prune(state.items));
      return state.toMark;
    } finally {
      _syncing = false;
    }
  }

  void _replace(
    Set<String> ids,
    DetectedPurchase Function(DetectedPurchase) f,
  ) {
    state = state.copyWith(
      items: [for (final p in state.items) ids.contains(p.id) ? f(p) : p],
    );
  }

  /// Procura, entre as compras dos últimos 30 dias, as que pagaram o que
  /// passou de um vale da casa (ver [excessPaidBy]) e diz no vale que quem
  /// pagou foi quem usa este celular. Se a compra já tinha entrado sozinha
  /// como gasto avulso, ele sai: o valor já está no excedente do vale. O
  /// excedente continua sem o Pago, que a pessoa marca quando pagar a conta.
  Future<void> linkVoucherExcess() async {
    await load();
    if (!state.enabled || _linking) return;
    final data = ref.read(spendleDataProvider).value;
    if (data == null) return;
    _linking = true;
    try {
      await _link(data);
    } finally {
      _linking = false;
    }
  }

  bool _linking = false;

  Future<void> _link(SpendleData data) async {
    final repo = ref.read(repositoryProvider);
    final taken = <String>{};
    for (final p in [...state.items]) {
      if (p.voucherId != null) continue;
      if (!p.isPending && !(p.recordIsOneOff && p.recordId != null)) continue;
      final hit = excessPaidBy(p, data, taken: taken);
      if (hit == null) continue;
      final (voucher, month) = hit;
      taken.add('${voucher.id}|$month');
      await repo.vouchers.upsert(voucher.withPayer(month, data.userId));
      if (!p.isPending) await repo.oneOffs.delete(p.recordId!);
      _replace(
        {p.id},
        (x) => x.copyWith(
          status: DetectedStatus.added,
          clearRecord: true,
          recordIsOneOff: false,
          addedAt: DateTime.now(),
          voucherId: voucher.id,
        ),
      );
      await _save();
    }
  }

  /// Marca as compras como gasto avulso.
  Future<void> markOneOff(Set<String> ids) async {
    _replace(
      ids,
      (p) => p.isPending
          ? p.copyWith(kind: PurchaseKind.oneOff, clearInstallments: true)
          : p,
    );
    await _save();
  }

  /// Marca as compras como parceladas em [n] vezes.
  Future<void> markInstallments(Set<String> ids, int n) async {
    _replace(
      ids,
      (p) => p.isPending
          ? p.copyWith(kind: PurchaseKind.installments, installments: n)
          : p,
    );
    await _save();
  }

  Future<void> rename(String id, String name) async {
    _replace({id}, (p) => p.copyWith(name: name));
    await _save();
  }

  /// Troca o cartão (e com ele a empresa) das compras ainda não adicionadas.
  Future<void> setCard(Set<String> ids, SpendleCard? card) async {
    _replace(
      ids,
      (p) => !p.isPending
          ? p
          : card == null
          ? p.copyWith(clearCard: true)
          : p.copyWith(cardId: card.id, companyId: card.companyId),
    );
    await _save();
  }

  /// Põe no Spendle as compras de [ids] que já têm tipo. Devolve quantas
  /// entraram.
  Future<int> addToSpendle(Set<String> ids) async {
    final data = ref.read(spendleDataProvider).value;
    final repo = ref.read(repositoryProvider);
    var count = 0;
    for (final p in state.items) {
      if (!ids.contains(p.id) || !p.isPending || !p.kindKnown) continue;
      final closing =
          data?.closingDayFor(p.cardId, companyId: p.companyId) ?? 1;
      final record = recordFor(
        p,
        id: newId(),
        closingDay: closing,
        cardClosingDay: data?.cardClosingDay(p.cardId),
      );
      if (record is Expense) {
        await repo.expenses.upsert(record);
      } else {
        await repo.oneOffs.upsert(record as OneOffExpense);
      }
      _replace(
        {p.id},
        (x) => x.copyWith(
          status: DetectedStatus.added,
          recordId: record.id,
          recordIsOneOff: record is OneOffExpense,
          addedAt: DateTime.now(),
        ),
      );
      count++;
      await _save();
    }
    return count;
  }

  /// Põe de volta na lista uma compra tirada há pouco (o "Desfazer" de
  /// descartar). Só serve para compras que ainda não tinham entrado.
  Future<void> restore(DetectedPurchase p) async {
    if (!p.isPending || state.items.any((x) => x.id == p.id)) return;
    state = state.copyWith(items: [...state.items, p]);
    await _save();
  }

  /// Tira as compras da lista. As que já estavam no Spendle saem de lá também.
  /// A que tinha pagado o excedente de um vale da casa deixa de dizer que foi
  /// esta pessoa que pagou (volta a aparecer para todos da casa).
  Future<void> remove(Set<String> ids) async {
    final repo = ref.read(repositoryProvider);
    final data = ref.read(spendleDataProvider).value;
    for (final p in state.items) {
      if (!ids.contains(p.id)) continue;
      final v = data?.vouchers.where((v) => v.id == p.voucherId).firstOrNull;
      if (v != null) {
        final month = voucherCycleMonth(p.date, v.reloadDay);
        if (v.payerIn(month) == data!.userId) {
          await repo.vouchers.upsert(v.withPayer(month, null));
        }
      }
      if (p.isPending || p.recordId == null) continue;
      if (p.recordIsOneOff) {
        await repo.oneOffs.delete(p.recordId!);
      } else {
        await repo.expenses.delete(p.recordId!);
      }
    }
    state = state.copyWith(
      items: state.items.where((p) => !ids.contains(p.id)).toList(),
    );
    await _save();
  }
}

final notificationPurchasesProvider =
    NotifierProvider<NotificationPurchases, NotificationPurchasesState>(
      NotificationPurchases.new,
    );
