import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/i18n.dart';
import '../../core/suggestions.dart';
import '../../state/suggestions_providers.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/glass.dart';
import '../../ui/widgets/spendle_widgets.dart';

/// Seção "Sugestões" do Resumo do mês. Some quando as sugestões estão
/// desligadas ou não há nenhuma no nível escolhido.
class SuggestionsSection extends ConsumerWidget {
  const SuggestionsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = SpendleColors.of(context);
    final list = ref.watch(suggestionsProvider).value ?? const <Suggestion>[];
    if (list.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 0, 8),
          child: Row(
            children: [
              SpendleIcon(SpendleIcons.sparkle, color: c.labelColor, size: 14),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  tr('Sugestões'),
                  style: TextStyle(
                    color: c.labelColor,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              _SmallLink(
                label: tr('Ajustar'),
                onTap: () => showSuggestionSettings(context),
              ),
            ],
          ),
        ),
        for (final s in list) SuggestionTile(suggestion: s),
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 2, 6, 18),
          child: Text(
            suggestionsDisclaimer(),
            style: TextStyle(
              color: c.text.withValues(alpha: 0.65),
              fontSize: 11.5,
              height: 1.35,
            ),
          ),
        ),
      ],
    );
  }
}

/// Uma sugestão, com a etiqueta "Sugestão", o porquê e os botões para
/// dispensar ou parar de ver o tipo.
class SuggestionTile extends ConsumerWidget {
  const SuggestionTile({super.key, required this.suggestion});

  final Suggestion suggestion;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = SpendleColors.of(context);
    final prefs = ref.read(suggestionPrefsProvider.notifier);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Glass(
        radius: 18,
        color: c.window,
        opacity: c.brightness == Brightness.dark ? 0.45 : 0.7,
        blur: 12,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: ShapeDecoration(
                      color: c.accent,
                      shape: const StadiumBorder(),
                    ),
                    child: Text(
                      tr('Sugestão'),
                      style: TextStyle(
                        color: c.onAccent,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.3,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      tr(suggestion.kind.label),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: c.text.withValues(alpha: 0.6),
                        fontSize: 11,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                suggestion.title,
                style: TextStyle(
                  color: c.text,
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                suggestion.why,
                style: TextStyle(
                  color: c.text.withValues(alpha: 0.78),
                  fontSize: 12.5,
                  height: 1.4,
                ),
              ),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 4,
                children: [
                  _SmallLink(
                    label: tr('Dispensar'),
                    onTap: () => prefs.dismiss(suggestion.id),
                  ),
                  _SmallLink(
                    label: tr('Não mostrar este tipo'),
                    onTap: () => prefs.setMuted(suggestion.kind, true),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SmallLink extends StatelessWidget {
  const _SmallLink({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minHeight: isPhoneLayout(context) ? phoneTapTarget : 32,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Center(
            widthFactor: 1,
            child: Text(
              label,
              style: TextStyle(
                color: c.labelColor,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Ajustes > Sugestões: quantas aparecem (ou desligar) e quais tipos.
Future<void> showSuggestionSettings(BuildContext context) =>
    showSpendleDialog<void>(
      context,
      width: 440,
      builder: (_) => const _SuggestionSettings(),
    );

class _SuggestionSettings extends ConsumerWidget {
  const _SuggestionSettings();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = SpendleColors.of(context);
    final prefs = ref.watch(suggestionPrefsProvider);
    final notifier = ref.read(suggestionPrefsProvider.notifier);
    final off = prefs.level == SuggestionLevel.off;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const DialogLabel('Sugestões'),
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(
            tr(
              'O Spendle pode sugerir quanto guardar para emergências e '
              'avisar quando algum gasto está pesando. {0}',
              [suggestionsDisclaimer()],
            ),
            style: TextStyle(
              color: c.onField.withValues(alpha: 0.85),
              fontSize: 12.5,
              height: 1.4,
            ),
          ),
        ),
        const FieldLabel('Quantas sugestões mostrar'),
        for (final level in SuggestionLevel.values)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _LevelOption(
              level: level,
              selected: prefs.level == level,
              onTap: () => notifier.setLevel(level),
            ),
          ),
        const SizedBox(height: 6),
        FieldLabel(
          'Tipos de sugestão',
          trailing: off ? tr('desligadas') : null,
        ),
        for (final kind in SuggestionKind.values)
          Opacity(
            opacity: off ? 0.5 : 1,
            child: Row(
              children: [
                RoundCheck(
                  value: !prefs.muted.contains(kind),
                  onChanged: off
                      ? null
                      : (show) => notifier.setMuted(kind, !show),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    tr(kind.label),
                    style: TextStyle(color: c.text, fontSize: 13.5),
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 14),
        PillButton(
          label: 'Pronto',
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }
}

class _LevelOption extends StatelessWidget {
  const _LevelOption({
    required this.level,
    required this.selected,
    required this.onTap,
  });

  final SuggestionLevel level;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final fg = selected ? c.icons1 : c.onField;
    return Material(
      color: selected ? c.mainButtons : c.fieldFill,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: selected
              ? (c.edgeFor(c.mainButtons) ?? c.mainButtons)
              : c.fieldBorder,
          width: 1.2,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr(level.label) +
                          (level == SuggestionLevel.standard
                              ? ' · ${tr('Padrão')}'
                              : ''),
                      style: TextStyle(color: fg, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      tr(level.description),
                      style: TextStyle(
                        color: fg.withValues(alpha: 0.8),
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
              if (selected) ...[
                const SizedBox(width: 8),
                SpendleIcon(SpendleIcons.check, color: c.icons1, size: 16),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
