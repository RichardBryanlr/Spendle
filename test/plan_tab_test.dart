import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spendle/app.dart';
import 'package:spendle/data/repositories/spendle_repository.dart';
import 'package:spendle/features/auth/auth.dart';
import 'package:spendle/features/goals/goals_screen.dart';
import 'package:spendle/features/plan/plan_screen.dart';
import 'package:spendle/features/settings/settings_screen.dart';
import 'package:spendle/state/providers.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show GoTrueClient;

Future<void> openPhone(WidgetTester tester, {bool signedIn = false}) async {
  tester.view.physicalSize = const Size(390, 844) * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        repositoryProvider.overrideWithValue(SpendleRepository.memory()),
        if (signedIn)
          authServiceProvider.overrideWithValue(
            AuthService(
              GoTrueClient(url: 'http://localhost:1', autoRefreshToken: false),
            ),
          ),
      ],
      child: const SpendleApp(),
    ),
  );
  await tester.pumpAndSettle();
}

Finder inSettings(String text) =>
    find.descendant(of: find.byType(SettingsScreen), matching: find.text(text));

void main() {
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await initializeDateFormatting('pt_BR');
  });

  testWidgets('a aba Planejar abre metas, financiamentos, férias e resumo', (
    tester,
  ) async {
    await openPhone(tester);
    await tester.tap(find.text('Planejar'));
    await tester.pumpAndSettle();
    expect(find.byType(PlanScreen), findsOneWidget);
    for (final label in [
      'Metas',
      'Reserva de emergência',
      'Financiamentos',
      'Férias e 13º',
      'Resumo do mês',
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    await tester.tap(find.text('Metas'));
    await tester.pumpAndSettle();
    expect(find.byType(GoalsScreen), findsOneWidget);
    // Volta para a aba, sem sair do app.
    await tester.tap(find.byTooltip('Voltar'));
    await tester.pumpAndSettle();
    expect(find.byType(PlanScreen), findsOneWidget);
  });

  testWidgets('Ajustes fica sem o que foi para Planejar e para Vales', (
    tester,
  ) async {
    await openPhone(tester);
    await tester.tap(find.text('Ajustes'));
    await tester.pumpAndSettle();
    for (final label in [
      'Metas',
      'Reserva de emergência',
      'Financiamentos',
      'Resumo do mês',
      'Gerenciar Vales',
      'Planejar',
    ]) {
      expect(inSettings(label), findsNothing, reason: label);
    }
    // Um grupo "Ajuda" só, com o tutorial dentro.
    await tester.scrollUntilVisible(
      inSettings('Ver o tutorial'),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    expect(inSettings('Ajuda'), findsOneWidget);
  });

  testWidgets('privacidade e conta ficam numa linha que abre os itens', (
    tester,
  ) async {
    await openPhone(tester, signedIn: true);
    await tester.tap(find.text('Ajustes'));
    await tester.pumpAndSettle();
    final row = inSettings('Seus dados e a conta');
    await tester.scrollUntilVisible(
      row,
      100,
      scrollable: find.byType(Scrollable).first,
    );
    expect(inSettings('Baixar meus dados'), findsNothing);
    expect(inSettings('Excluir a conta'), findsNothing);
    await tester.ensureVisible(row);
    await Scrollable.ensureVisible(tester.element(row), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.byType(SettingsSubScreen), findsOneWidget);
    expect(find.text('Baixar meus dados'), findsOneWidget);
    expect(find.text('Excluir a conta'), findsOneWidget);
    // Sair da conta continua na lista principal.
    await tester.tap(find.byTooltip('Voltar'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      inSettings('Sair da conta'),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    expect(inSettings('Sair da conta'), findsOneWidget);
  });
}
