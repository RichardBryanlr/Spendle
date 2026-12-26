// Câmera da etiqueta: a tela fecha uma vez só. Antes, tocar em Usar logo
// antes de o preço valer sozinho fechava duas telas, e o app ficava preto.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spendle/features/shopping/price_tag.dart';
import 'package:spendle/features/shopping/price_tag_camera.dart';

void main() {
  const tag = PriceTag(priceCents: 2149);
  final scanner = GlobalKey<PriceTagScannerState>();
  late List<PriceTag?> results;

  Future<void> openScanner(WidgetTester tester, {bool autoUse = true}) async {
    results = [];
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async {
                  results.add(
                    await Navigator.of(context).push<PriceTag>(
                      MaterialPageRoute(
                        builder: (_) => PriceTagScanner(
                          key: scanner,
                          autoUse: autoUse,
                          startCamera: false,
                        ),
                      ),
                    ),
                  );
                },
                child: const Text('Lista'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Lista'));
    await tester.pumpAndSettle();
    expect(find.byType(PriceTagScanner), findsOneWidget);
  }

  void readPrice() {
    // O preço vale depois de aparecer igual em alguns quadros seguidos.
    for (var k = 0; k < 3; k++) {
      scanner.currentState!.debugRead(tag);
    }
  }

  testWidgets('tocar em Usar antes de o preço valer sozinho fecha uma vez', (
    tester,
  ) async {
    await openScanner(tester);
    readPrice();
    await tester.pump();
    expect(find.byKey(const ValueKey('price-tag-found')), findsOneWidget);
    await tester.tap(find.text('Usar'));
    // Passa o tempo do preço que vale sozinho, com a tela ainda saindo.
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(priceTagAutoUseDelay);
    await tester.pumpAndSettle();
    expect(find.text('Lista'), findsOneWidget);
    expect(results.map((t) => t?.priceCents), [2149]);
  });

  testWidgets('o preço vale sozinho e a tela de baixo continua', (
    tester,
  ) async {
    await openScanner(tester);
    readPrice();
    await tester.pump(priceTagAutoUseDelay);
    await tester.pumpAndSettle();
    expect(find.text('Lista'), findsOneWidget);
    expect(results.map((t) => t?.priceCents), [2149]);
  });

  testWidgets('fechar pelo X com o preço achado não deixa ele valer depois', (
    tester,
  ) async {
    await openScanner(tester);
    readPrice();
    await tester.pump();
    await tester.tap(find.byTooltip('Fechar'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(priceTagAutoUseDelay);
    await tester.pumpAndSettle();
    expect(find.text('Lista'), findsOneWidget);
    expect(results, [null]);
  });

  testWidgets('voltar pelo aparelho também fecha uma vez só', (tester) async {
    await openScanner(tester);
    readPrice();
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(priceTagAutoUseDelay);
    await tester.pumpAndSettle();
    expect(find.text('Lista'), findsOneWidget);
    expect(results, [null]);
  });
}
