import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart' show Size;
import 'package:spendle/features/goals/goals_screen.dart';
import 'package:spendle/features/home/desktop_shell.dart';
import 'package:spendle/features/settings/settings_screen.dart';
import 'package:spendle/ui/platform/desktop_window.dart';
import 'package:spendle/ui/widgets/desktop_title_bar.dart';

import 'usability_test.dart' show openPhone;

const _wide = Size(1440, 860);
const _narrow = Size(480, 780);

void main() {
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await initializeDateFormatting('pt_BR');
  });
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(windowChannel, (call) async => null);
  });
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(windowChannel, null);
  });

  testWidgets('no Windows maximizado o menu fica na lateral', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    await openPhone(tester, size: _wide);
    expect(find.byType(DesktopSidebar), findsOneWidget);
    expect(find.byType(DesktopTitleBar), findsOneWidget);
    expect(find.text('Internet'), findsOneWidget);
    // Sem engrenagem nem carrinho no topo: estão na lateral.
    expect(find.byTooltip('Configurações'), findsNothing);
    expect(find.byTooltip('Compras e vales'), findsNothing);

    await tester.tap(find.text('Metas'));
    await tester.pumpAndSettle();
    expect(find.byType(GoalsScreen), findsOneWidget);
    expect(find.byType(DesktopSidebar), findsOneWidget);

    // Ajustes não repete o que já está na lateral.
    await tester.tap(find.text('Ajustes'));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(SettingsScreen),
        matching: find.text('Metas'),
      ),
      findsNothing,
    );

    await tester.tap(find.text('Início'));
    await tester.pumpAndSettle();
    expect(find.text('Internet'), findsOneWidget);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('no Windows em janela pequena fica o layout de sempre', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    await openPhone(tester, size: _narrow);
    expect(find.byType(DesktopSidebar), findsNothing);
    expect(find.byType(DesktopTitleBar), findsOneWidget);
    expect(find.byTooltip('Maximizar'), findsOneWidget);

    // A engrenagem abre os Ajustes em grupos, com voltar.
    await tester.tap(find.byTooltip('Configurações'));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(find.text('Metas'), findsWidgets);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('no navegador largo do computador há lateral sem barra', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    await openPhone(tester, size: _wide);
    expect(find.byType(DesktopSidebar), findsOneWidget);
    expect(find.byTooltip('Maximizar'), findsNothing);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('tablet não ganha o layout de computador', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await openPhone(tester, size: _wide);
    expect(find.byType(DesktopSidebar), findsNothing);
    expect(find.byTooltip('Maximizar'), findsNothing);
    debugDefaultTargetPlatformOverride = null;
  });
}
