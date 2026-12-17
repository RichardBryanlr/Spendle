import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendle/core/i18n.dart';
import 'package:spendle/core/i18n_en.dart';
import 'package:spendle/core/i18n_es.dart';
import 'package:spendle/core/money.dart';
import 'package:spendle/core/year_month.dart';
import 'package:spendle/features/settings/language.dart';
import 'package:spendle/features/tutorial/tutorial.dart';

import 'usability_test.dart' show openPhone;

/// Textos em português escritos como tr('...') no código.
Set<String> sourceKeys() {
  final keys = <String>{};
  // tr('...' '...'): literais vizinhos se juntam num texto só.
  final call = RegExp(r"tr\(\s*((?:'(?:[^'\\]|\\.)*'\s*)+)");
  final piece = RegExp(r"'((?:[^'\\]|\\.)*)'");
  for (final file in Directory('lib').listSync(recursive: true)) {
    if (file is! File || !file.path.endsWith('.dart')) continue;
    for (final m in call.allMatches(file.readAsStringSync())) {
      final text = piece.allMatches(m.group(1)!).map((p) => p.group(1)!).join();
      keys.add(
        text
            .replaceAll(r'\n', '\n')
            .replaceAll(r"\'", "'")
            .replaceAll(r'\$', r'$'),
      );
    }
  }
  return keys;
}

void main() {
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    for (final l in AppLanguage.values) {
      await initializeDateFormatting(l.intlLocale);
    }
  });
  tearDown(I18n.instance.reset);

  test('todo texto do app tem tradução em inglês e espanhol', () {
    final keys = sourceKeys();
    expect(keys.length, greaterThan(300));
    expect(keys.where((k) => !enStrings.containsKey(k)), isEmpty);
    expect(keys.where((k) => !esStrings.containsKey(k)), isEmpty);
    expect(enStrings.keys.toSet(), esStrings.keys.toSet());
  });

  test('traduções mantêm os {0}, {1}... e não se traduzem de novo', () {
    final ph = RegExp(r'\{\d\}');
    List<String> marks(String s) =>
        ph.allMatches(s).map((m) => m[0]!).toList()..sort();
    for (final table in [enStrings, esStrings]) {
      for (final MapEntry(:key, :value) in table.entries) {
        expect(marks(value), marks(key), reason: key);
        // Passar tr() num texto já traduzido não muda nada.
        expect(table[value] ?? value, value, reason: key);
      }
    }
  });

  test('tr: português por padrão, troca de idioma e valores', () {
    expect(tr('Salário'), 'Salário');
    expect(tr('Texto que não existe'), 'Texto que não existe');
    I18n.instance.set(language: AppLanguage.en);
    expect(tr('Salário'), 'Salary');
    expect(tr('Fecha dia {0}', [5]), 'Closes on day 5');
    I18n.instance.set(language: AppLanguage.es);
    expect(tr('Fecha dia {0}', [5]), 'Cierra el día 5');
  });

  test('moeda muda o símbolo e o formato, sem converter', () {
    expect(formatCents(123456), 'R\$ 1.234,56');
    I18n.instance.set(language: AppLanguage.en, currency: AppCurrency.usd);
    expect(formatCents(123456), 'US\$1,234.56');
    expect(formatCents(-500), '-US\$5.00');
    I18n.instance.set(language: AppLanguage.es, currency: AppCurrency.eur);
    expect(formatCents(123456), contains('1.234,56'));
    expect(formatCents(123456), contains('€'));
    // O que se digita continua sendo lido pelos dígitos.
    expect(parseCents(formatCents(123456)), 123456);
  });

  test('meses no idioma escolhido', () {
    const dec = YearMonth(2026, 12);
    expect(dec.longLabel(), 'dezembro de 2026');
    I18n.instance.set(language: AppLanguage.en);
    expect(dec.longLabel(), 'December 2026');
    expect(dec.label(), 'December | 2026');
    I18n.instance.set(language: AppLanguage.es);
    expect(dec.longLabel(), 'diciembre de 2026');
  });

  test('idioma do aparelho é o padrão; real é a moeda padrão', () async {
    expect(AppLanguage.forDevice('en'), AppLanguage.en);
    expect(AppLanguage.forDevice('es'), AppLanguage.es);
    expect(AppLanguage.forDevice('pt'), AppLanguage.pt);
    expect(AppLanguage.forDevice('fr'), AppLanguage.pt);
    SharedPreferences.setMockInitialValues({
      'app.language': 'es',
      'app.currency': 'USD',
    });
    await loadLanguageChoice();
    expect(I18n.instance.language, AppLanguage.es);
    expect(I18n.instance.currency, AppCurrency.usd);
  });

  testWidgets('escolher inglês e dólar em Ajustes muda o app na hora', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'tutorial.welcome_seen': true,
      'tutorial.about_you_seen': true,
      'tutorial.intros_seen': [
        'home',
        'shopping',
        'vouchers',
        'settings',
        'plan',
        'goals',
        'households',
        'financing',
        'cards',
        'billImport',
      ],
      'tutorial.tips_seen': [for (final t in SpendleTip.values) t.name],
    });
    Tutorial.instance.resetForTest();
    await openPhone(tester);
    expect(find.text('Salário'), findsOneWidget);

    await tester.tap(find.text('Ajustes'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Idioma'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsWidgets);
    expect(find.text('Language'), findsOneWidget);

    await tester.tap(find.text('Currency'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('USD'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Home'));
    await tester.pumpAndSettle();
    expect(find.text('Salary'), findsOneWidget);
    expect(find.text('Monthly expenses'), findsOneWidget);
    expect(find.textContaining('US\$'), findsWidgets);
    expect(find.textContaining('R\$'), findsNothing);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('app.language'), 'en');
    expect(prefs.getString('app.currency'), 'USD');
  });
}
