import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spendle/app.dart';
import 'package:spendle/data/models/models.dart';
import 'package:spendle/data/repositories/spendle_repository.dart';
import 'package:spendle/features/cards/card_carousel.dart';
import 'package:spendle/state/providers.dart';

Future<void> _open(WidgetTester tester) async {
  tester.view.physicalSize = const Size(360, 780) * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  final repo = SpendleRepository.memory();
  await repo.cards.upsert(
    const SpendleCard(id: 'nu', name: 'Nubank', color: 0xFF820AD1),
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [repositoryProvider.overrideWithValue(repo)],
      child: const SpendleApp(),
    ),
  );
  await tester.pumpAndSettle();
}

/// A transformação 3D (com perspectiva) em volta do cartão com [label].
Matrix4 _matrixOf(WidgetTester tester, String label) {
  final t = tester.widget<Transform>(
    find
        .ancestor(
          of: find.descendant(
            of: find.byType(CardCarousel),
            matching: find.text(label),
          ),
          matching: find.byWidgetPredicate(
            (w) => w is Transform && w.transform.entry(3, 2) != 0,
          ),
        )
        .first,
  );
  return t.transform;
}

void main() {
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await initializeDateFormatting('pt_BR');
  });

  testWidgets('cartões ao lado ficam virados e o do meio fica reto', (
    tester,
  ) async {
    await _open(tester);
    // "Todos" está no meio; o Nubank aparece à direita, virado.
    expect(_matrixOf(tester, 'Todos').entry(0, 2), closeTo(0, 0.001));
    expect(_matrixOf(tester, 'Nubank').entry(0, 2).abs(), greaterThan(0.3));
  });

  testWidgets('o cartão do meio inclina com o dedo e volta ao soltar', (
    tester,
  ) async {
    await _open(tester);
    final card = tester.getRect(find.byType(CardFace).first);
    final g = await tester.startGesture(card.centerRight - const Offset(10, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(_matrixOf(tester, 'Todos').entry(0, 2).abs(), greaterThan(0.1));

    await g.up();
    await tester.pumpAndSettle();
    expect(_matrixOf(tester, 'Todos').entry(0, 2), closeTo(0, 0.001));
  });
}
