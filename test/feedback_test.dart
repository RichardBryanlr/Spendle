import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendle/app.dart';
import 'package:spendle/data/repositories/spendle_repository.dart';
import 'package:spendle/features/feedback/feedback.dart';
import 'package:spendle/features/settings/settings_screen.dart';
import 'package:spendle/state/providers.dart';

List<(String, String)> _details() => feedbackDetails(
  version: 'Versão 1.0.0 · build 64',
  platform: 'Android',
  system: 'Linux 5.15',
  language: 'Português',
  screen: const Size(411.4, 891.2),
);

void main() {
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await initializeDateFormatting('pt_BR');
  });
  setUp(
    () => SharedPreferences.setMockInitialValues({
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
    }),
  );

  test('nome da plataforma', () {
    expect(platformName(web: true, platform: TargetPlatform.android), 'Web');
    expect(
      platformName(web: false, platform: TargetPlatform.android),
      'Android',
    );
    expect(
      platformName(web: false, platform: TargetPlatform.windows),
      'Windows',
    );
  });

  test('os detalhes ajudam a repetir o erro e não têm dados da conta', () {
    expect(_details(), [
      ('Versão do app', 'Versão 1.0.0 · build 64'),
      ('Plataforma', 'Android (Linux 5.15)'),
      ('Idioma', 'Português'),
      ('Tela', '411 x 891'),
    ]);
    final web = feedbackDetails(
      version: null,
      platform: 'Web',
      system: '',
      language: 'English',
      screen: const Size(1280, 720),
    );
    expect(web[0].$2, '?');
    expect(web[1].$2, 'Web');
  });

  test('o e-mail vai para o suporte com assunto e detalhes', () {
    final uri = feedbackMailUri(_details());
    expect(uri.scheme, 'mailto');
    expect(uri.path, 'spendle.suporte@gmail.com');
    expect(uri.queryParameters['subject'], 'Spendle: sugestão ou bug');
    final body = uri.queryParameters['body']!;
    expect(body, startsWith('Conte o problema ou a sua ideia:'));
    expect(body, contains('Versão do app: Versão 1.0.0 · build 64'));
    expect(body, contains('Plataforma: Android (Linux 5.15)'));
    expect(body, contains('Tela: 411 x 891'));
    // Espaço como %20: alguns apps de e-mail mostram o + no texto.
    expect(uri.toString(), isNot(contains('+')));
  });

  Future<void> openSettings(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          repositoryProvider.overrideWithValue(SpendleRepository.memory()),
          appVersionProvider.overrideWith(
            (_) async => 'Versão 1.0.0 · build 7',
          ),
        ],
        child: const SpendleApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ajustes'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Enviar sugestão ou bug'),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    // Sai de baixo da barra de abas.
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -200));
    await tester.pumpAndSettle();
  }

  testWidgets('Ajustes tem "Enviar sugestão ou bug" na parte Ajuda', (
    tester,
  ) async {
    await openSettings(tester);
    expect(find.text('Enviar sugestão ou bug'), findsOneWidget);
    expect(find.text('Conte um problema ou uma ideia'), findsOneWidget);
    expect(settingsSections.firstWhere((s) => s.$1 == 'Ajuda').$2, [
      'Enviar sugestão ou bug',
    ]);
  });

  testWidgets('abre o app de e-mail com a mensagem começada', (tester) async {
    Uri? opened;
    openMail = (uri) async {
      opened = uri;
      return true;
    };
    addTearDown(() => openMail = _unused);
    await openSettings(tester);
    await tester.tap(find.text('Enviar sugestão ou bug'));
    await tester.pumpAndSettle();
    expect(opened?.path, 'spendle.suporte@gmail.com');
    expect(
      opened?.queryParameters['body'],
      contains('Versão do app: Versão 1.0.0 · build 7'),
    );
    expect(opened?.queryParameters['body'], contains('Tela: 390 x 844'));
    expect(find.text('Copiar e-mail'), findsNothing);
  });

  testWidgets('sem app de e-mail, mostra o endereço para copiar', (
    tester,
  ) async {
    openMail = (_) async => false;
    addTearDown(() => openMail = _unused);
    await openSettings(tester);
    await tester.tap(find.text('Enviar sugestão ou bug'));
    await tester.pumpAndSettle();
    expect(find.text('spendle.suporte@gmail.com'), findsOneWidget);
    await tester.tap(find.text('Copiar e-mail'));
    await tester.pumpAndSettle();
    expect(find.text('E-mail copiado.'), findsOneWidget);
  });
}

/// Fora dos testes acima, ninguém abre e-mail de verdade.
Future<bool> _unused(Uri uri) async => false;
