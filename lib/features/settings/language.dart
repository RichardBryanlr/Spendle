import 'dart:ui' show PlatformDispatcher;

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/i18n.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/spendle_widgets.dart';

const _languageKey = 'app.language';
const _currencyKey = 'app.currency';

/// Lê o idioma e a moeda guardados neste aparelho. Na primeira vez usa o
/// idioma do aparelho (se for português, inglês ou espanhol) e o real.
Future<void> loadLanguageChoice() async {
  AppLanguage language;
  AppCurrency currency = AppCurrency.brl;
  try {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_languageKey);
    language = saved != null
        ? AppLanguage.fromCode(saved)
        : AppLanguage.forDevice(
            PlatformDispatcher.instance.locale.languageCode,
          );
    currency = AppCurrency.fromCode(prefs.getString(_currencyKey));
  } catch (_) {
    language = AppLanguage.forDevice(
      PlatformDispatcher.instance.locale.languageCode,
    );
  }
  I18n.instance.set(language: language, currency: currency);
}

Future<void> saveLanguageChoice({
  AppLanguage? language,
  AppCurrency? currency,
}) async {
  I18n.instance.set(language: language, currency: currency);
  try {
    final prefs = await SharedPreferences.getInstance();
    if (language != null) await prefs.setString(_languageKey, language.code);
    if (currency != null) await prefs.setString(_currencyKey, currency.code);
  } catch (_) {
    // Sem armazenamento: a escolha vale até fechar o app.
  }
}

/// Lista para escolher o idioma.
Future<void> showLanguagePicker(BuildContext context) async {
  final current = I18n.instance.language;
  final picked = await showSpendleDialog<AppLanguage>(
    context,
    width: 380,
    builder: (ctx) => _ChoiceList<AppLanguage>(
      title: tr('Idioma'),
      values: AppLanguage.values,
      current: current,
      label: (l) => l.nativeName,
    ),
  );
  if (picked != null) await saveLanguageChoice(language: picked);
}

/// Lista para escolher a moeda.
Future<void> showCurrencyPicker(BuildContext context) async {
  final current = I18n.instance.currency;
  final picked = await showSpendleDialog<AppCurrency>(
    context,
    width: 380,
    builder: (ctx) => _ChoiceList<AppCurrency>(
      title: tr('Moeda'),
      note: tr(
        'Muda só o símbolo e o formato dos valores. O Spendle não converte '
        'valores entre moedas.',
      ),
      values: AppCurrency.values,
      current: current,
      label: (c) => '${c.symbol}  ${tr(c.name)}',
      trailing: (c) => c.code,
    ),
  );
  if (picked != null) await saveLanguageChoice(currency: picked);
}

class _ChoiceList<T> extends StatelessWidget {
  const _ChoiceList({
    required this.title,
    required this.values,
    required this.current,
    required this.label,
    this.trailing,
    this.note,
  });

  final String title;
  final List<T> values;
  final T current;
  final String Function(T) label;
  final String Function(T)? trailing;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DialogLabel(title),
        if (note != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              note!,
              style: TextStyle(
                color: c.onField.withValues(alpha: 0.85),
                fontSize: 12.5,
                height: 1.4,
              ),
            ),
          ),
        ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.55,
          ),
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final v in values)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Material(
                    color: v == current ? c.mainButtons : c.fieldFill,
                    shape: StadiumBorder(
                      side: BorderSide(
                        color: v == current
                            ? (c.edgeFor(c.mainButtons) ?? c.mainButtons)
                            : c.fieldBorder,
                        width: 1.2,
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => Navigator.of(context).pop(v),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 12,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                label(v),
                                style: TextStyle(
                                  color: v == current ? c.icons1 : c.onField,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            if (trailing != null)
                              Text(
                                trailing!(v),
                                style: TextStyle(
                                  color: (v == current ? c.icons1 : c.onField)
                                      .withValues(alpha: 0.75),
                                  fontSize: 12,
                                ),
                              ),
                            if (v == current) ...[
                              const SizedBox(width: 8),
                              SpendleIcon(
                                SpendleIcons.check,
                                color: c.icons1,
                                size: 16,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
