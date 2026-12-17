/// A escolha de ajudar com estatísticas e o resumo do último mês fechado.
///
/// A escolha fica só neste aparelho, começa desligada e é apagada ao sair
/// da conta. Hoje ela não envia nada: guarda a resposta para quando o envio
/// existir (ver lib/core/usage_stats.dart).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/i18n.dart';
import '../core/usage_stats.dart';
import '../core/year_month.dart';
import 'providers.dart';
import 'suggestions_providers.dart';

class UsageStatsConsent {
  const UsageStatsConsent({
    this.enabled = false,
    this.changedAt,
    this.asked = false,
    this.loaded = false,
  });

  /// A pessoa ligou "Ajudar a melhorar o Spendle".
  final bool enabled;

  /// Quando ligou ou desligou pela última vez (registro do consentimento).
  final DateTime? changedAt;

  /// O app já mostrou a pergunta da primeira abertura neste aparelho.
  final bool asked;

  final bool loaded;
}

class UsageStatsConsentNotifier extends Notifier<UsageStatsConsent> {
  static const enabledKey = 'stats.enabled';
  static const changedKey = 'stats.changed_at';
  static const askedKey = 'stats.asked';

  bool _touched = false;

  @override
  UsageStatsConsent build() {
    _load();
    return const UsageStatsConsent();
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      // O que a pessoa mudou enquanto carregava vale mais.
      if (_touched) return;
      state = UsageStatsConsent(
        enabled: prefs.getBool(enabledKey) ?? false,
        changedAt: DateTime.tryParse(prefs.getString(changedKey) ?? ''),
        asked: prefs.getBool(askedKey) ?? false,
        loaded: true,
      );
    } catch (_) {
      if (!_touched) state = const UsageStatsConsent(loaded: true);
    }
  }

  Future<void> setEnabled(bool on, {DateTime? now}) async {
    _touched = true;
    final at = now ?? DateTime.now();
    state = UsageStatsConsent(
      enabled: on,
      changedAt: at,
      asked: state.asked,
      loaded: true,
    );
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(enabledKey, on);
      await prefs.setString(changedKey, at.toUtc().toIso8601String());
    } catch (_) {
      // Sem armazenamento: vale até fechar o app.
    }
  }

  /// Guarda que a pergunta da primeira abertura já apareceu.
  Future<void> markAsked() async {
    _touched = true;
    state = UsageStatsConsent(
      enabled: state.enabled,
      changedAt: state.changedAt,
      asked: true,
      loaded: true,
    );
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(askedKey, true);
    } catch (_) {}
  }

  /// Ao sair da conta: a próxima pessoa neste aparelho começa desligada e
  /// vê a pergunta de novo.
  Future<void> clearDevice() async {
    _touched = true;
    state = const UsageStatsConsent(loaded: true);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(enabledKey);
      await prefs.remove(changedKey);
      await prefs.remove(askedKey);
    } catch (_) {}
  }
}

final usageStatsConsentProvider =
    NotifierProvider<UsageStatsConsentNotifier, UsageStatsConsent>(
      UsageStatsConsentNotifier.new,
    );

/// O último mês que já fechou (o anterior ao de hoje).
YearMonth lastClosedMonth([DateTime? today]) =>
    YearMonth.fromDate(today ?? DateTime.now()).addMonths(-1);

/// O resumo que iria do último mês fechado. Null quando o mês não tem
/// nada para contar.
final monthStatsPreviewProvider = Provider<AsyncValue<MonthStats?>>((ref) {
  final prefs = ref.watch(suggestionPrefsProvider);
  final target = ref.watch(emergencyFundProvider).value?.targetCents ?? 0;
  final saved = ref.watch(emergencySavedProvider);
  return ref
      .watch(spendleDataProvider)
      .whenData(
        (d) => buildMonthStats(
          month: lastClosedMonth(),
          summaryFor: d.personalSummary,
          netSalaryCents: d.settings.salaryCents,
          currency: I18n.instance.currency.code,
          suggestionLevel: prefs.level.code,
          mutedSuggestions: prefs.muted.map((k) => k.code),
          dismissedSuggestions: prefs.dismissed,
          grossSalaryCents: d.settings.grossSalaryCents,
          emergencyTargetCents: target,
          emergencyMoves: d.emergencyMoves,
          suggestionSavedCents: saved,
          salaryBenefits: d.salaryBenefits,
          voucherCount: d.vouchersOf().length,
        ),
      );
});
