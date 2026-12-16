/// Estado das sugestões: o nível escolhido, os tipos silenciados e as
/// sugestões dispensadas. Tudo fica guardado só neste aparelho.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/suggestions.dart';
import '../data/models/models.dart';
import 'goals_providers.dart';
import 'providers.dart';

class SuggestionPrefs {
  const SuggestionPrefs({
    this.level = SuggestionLevel.standard,
    this.muted = const {},
    this.dismissed = const {},
  });

  final SuggestionLevel level;
  final Set<SuggestionKind> muted;
  final Set<String> dismissed;

  SuggestionPrefs copyWith({
    SuggestionLevel? level,
    Set<SuggestionKind>? muted,
    Set<String>? dismissed,
  }) => SuggestionPrefs(
    level: level ?? this.level,
    muted: muted ?? this.muted,
    dismissed: dismissed ?? this.dismissed,
  );
}

class SuggestionPrefsNotifier extends Notifier<SuggestionPrefs> {
  static const _levelKey = 'suggestions.level';
  static const _mutedKey = 'suggestions.muted';
  static const _dismissedKey = 'suggestions.dismissed';

  /// Quantas dispensadas guardar (as mais antigas saem).
  static const _maxDismissed = 200;

  bool _touched = false;

  @override
  SuggestionPrefs build() {
    _load();
    return const SuggestionPrefs();
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      // O que a pessoa mudou enquanto carregava vale mais.
      if (_touched) return;
      state = SuggestionPrefs(
        level: SuggestionLevel.fromCode(prefs.getString(_levelKey)),
        muted: {
          for (final c in prefs.getStringList(_mutedKey) ?? const <String>[])
            ?SuggestionKind.fromCode(c),
        },
        dismissed: {...?prefs.getStringList(_dismissedKey)},
      );
    } catch (_) {
      // Sem armazenamento: vale até fechar o app.
    }
  }

  Future<void> _save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_levelKey, state.level.code);
      await prefs.setStringList(_mutedKey, [
        for (final k in state.muted) k.code,
      ]);
      await prefs.setStringList(_dismissedKey, state.dismissed.toList());
    } catch (_) {
      // Sem armazenamento: vale até fechar o app.
    }
  }

  void setLevel(SuggestionLevel level) {
    _touched = true;
    state = state.copyWith(level: level);
    _save();
  }

  void setMuted(SuggestionKind kind, bool muted) {
    _touched = true;
    state = state.copyWith(
      muted: muted ? {...state.muted, kind} : ({...state.muted}..remove(kind)),
    );
    _save();
  }

  void dismiss(String id) {
    _touched = true;
    final list = [...state.dismissed, id];
    state = state.copyWith(
      dismissed:
          (list.length > _maxDismissed
                  ? list.sublist(list.length - _maxDismissed)
                  : list)
              .toSet(),
    );
    _save();
  }
}

final suggestionPrefsProvider =
    NotifierProvider<SuggestionPrefsNotifier, SuggestionPrefs>(
      SuggestionPrefsNotifier.new,
    );

/// Quanto já está guardado numa meta de emergência (nome com "emerg"), se
/// houver. null quando não há meta assim ou as metas não puderam ser lidas.
final emergencySavedProvider = Provider<int?>((ref) {
  final views = ref.watch(goalViewsProvider).value;
  if (views == null) return null;
  final matches = views.where(
    (v) => normalizeProductName(v.goal.name).contains('emerg'),
  );
  if (matches.isEmpty) return null;
  return matches.fold<int>(0, (t, v) => t + v.progress.savedCents);
});

/// Sugestões do mês selecionado, já filtradas pelo nível e pelo que a
/// pessoa dispensou ou silenciou.
final suggestionsProvider = Provider<AsyncValue<List<Suggestion>>>((ref) {
  final month = ref.watch(selectedMonthProvider);
  final prefs = ref.watch(suggestionPrefsProvider);
  if (prefs.level == SuggestionLevel.off) return const AsyncValue.data([]);
  final saved = ref.watch(emergencySavedProvider);
  return ref
      .watch(spendleDataProvider)
      .whenData(
        (d) => pickSuggestions(
          buildSuggestions(
            SuggestionInput(
              month: month,
              today: DateTime.now(),
              summaryFor: d.personalSummary,
              emergencySavedCents: saved,
            ),
          ),
          prefs.level,
          muted: prefs.muted,
          dismissed: prefs.dismissed,
        ),
      );
});
