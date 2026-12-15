/// Idioma e moeda do Spendle.
///
/// Os textos do app são escritos em português direto no código. Para os
/// outros idiomas, [tr] procura o texto em português numa tabela e devolve a
/// tradução; o que não estiver na tabela aparece em português mesmo. Assim
/// nenhum texto some se faltar uma tradução.
///
/// Partes que mudam (valores, nomes, datas) entram como `{0}`, `{1}`... no
/// texto e vão em [args], na mesma ordem.
///
/// A escolha fica guardada neste aparelho. A moeda muda só o símbolo e o
/// formato dos valores: o Spendle não converte nada entre moedas.
library;

import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';

import 'i18n_en.dart';
import 'i18n_es.dart';

enum AppLanguage {
  pt('pt', 'BR', 'Português'),
  en('en', 'US', 'English'),
  es('es', 'ES', 'Español');

  const AppLanguage(this.code, this.country, this.nativeName);

  final String code;
  final String country;

  /// Nome do idioma escrito nele mesmo, para a lista de escolha.
  final String nativeName;

  /// Locale do `intl` (datas e números), como "pt_BR".
  String get intlLocale => '${code}_$country';

  static AppLanguage fromCode(String? code) =>
      values.where((l) => l.code == code).firstOrNull ?? pt;

  /// Idioma do aparelho, se for um dos três; senão português.
  static AppLanguage forDevice(String? languageCode) => switch (languageCode) {
    'en' => en,
    'es' => es,
    _ => pt,
  };
}

/// Moedas oferecidas. Todas com centavos (duas casas), porque os valores são
/// guardados em centavos.
enum AppCurrency {
  brl('BRL', r'R$', 'Real brasileiro'),
  usd('USD', r'US$', 'Dólar americano'),
  eur('EUR', '€', 'Euro'),
  gbp('GBP', '£', 'Libra esterlina'),
  cad('CAD', r'CA$', 'Dólar canadense'),
  aud('AUD', r'AU$', 'Dólar australiano'),
  chf('CHF', 'CHF', 'Franco suíço'),
  mxn('MXN', r'MX$', 'Peso mexicano'),
  ars('ARS', r'AR$', 'Peso argentino'),
  cop('COP', r'COL$', 'Peso colombiano'),
  pen('PEN', 'S/', 'Sol peruano'),
  uyu('UYU', r'$U', 'Peso uruguaio');

  const AppCurrency(this.code, this.symbol, this.name);

  final String code;
  final String symbol;

  /// Nome em português (passa por [tr] na tela).
  final String name;

  static AppCurrency fromCode(String? code) =>
      values.where((c) => c.code == code).firstOrNull ?? brl;
}

/// Idioma e moeda em uso. Quem desenha a tela ouve [I18n.instance] para
/// redesenhar tudo quando a escolha muda.
class I18n extends ChangeNotifier {
  I18n._();

  static final I18n instance = I18n._();

  AppLanguage _language = AppLanguage.pt;
  AppCurrency _currency = AppCurrency.brl;
  NumberFormat? _money;

  AppLanguage get language => _language;
  AppCurrency get currency => _currency;

  void set({AppLanguage? language, AppCurrency? currency}) {
    final changed =
        (language != null && language != _language) ||
        (currency != null && currency != _currency);
    _language = language ?? _language;
    _currency = currency ?? _currency;
    _money = null;
    if (changed) notifyListeners();
  }

  NumberFormat get money => _money ??= NumberFormat.currency(
    locale: _language.intlLocale,
    name: _currency.code,
    symbol: _currency.symbol,
    decimalDigits: 2,
  );

  Map<String, String>? get _table => switch (_language) {
    AppLanguage.pt => null,
    AppLanguage.en => enStrings,
    AppLanguage.es => esStrings,
  };

  String translate(String pt, [List<Object?> args = const []]) {
    var text = _table?[pt] ?? pt;
    for (var i = 0; i < args.length; i++) {
      text = text.replaceAll('{$i}', '${args[i] ?? ''}');
    }
    return text;
  }

  /// Só para testes.
  @visibleForTesting
  void reset() {
    _language = AppLanguage.pt;
    _currency = AppCurrency.brl;
    _money = null;
  }
}

/// Texto no idioma escolhido. [pt] é o texto em português, com `{0}`,
/// `{1}`... no lugar das partes que vêm em [args].
String tr(String pt, [List<Object?> args = const []]) =>
    I18n.instance.translate(pt, args);

/// Locale do `intl` em uso, para datas.
String get currentIntlLocale => I18n.instance.language.intlLocale;

/// Como [tr], para textos opcionais.
String? trOrNull(String? pt) => pt == null ? null : tr(pt);
