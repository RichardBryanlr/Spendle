import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:spendle/data/models/models.dart';
import 'package:spendle/features/scanner/product_code.dart';
import 'package:spendle/features/scanner/scanner_screen.dart';
import 'package:spendle/features/shopping/price_tag_camera.dart';
import 'package:spendle/features/shopping/product_memory.dart';
import 'package:spendle/ui/theme/spendle_theme.dart';

/// Base que responde [found] só para o [host] dado; as outras dizem que
/// não conhecem o código.
MockClient _bases(Map<String, Map<String, dynamic>> found, List<Uri> asked) =>
    MockClient((req) async {
      asked.add(req.url);
      final product = found[req.url.host];
      if (product == null) {
        return http.Response(
          jsonEncode({'status': 0, 'status_verbose': 'product not found'}),
          404,
        );
      }
      return http.Response.bytes(
        utf8.encode(jsonEncode({'status': 1, 'product': product})),
        200,
      );
    });

void main() {
  group('código do produto', () {
    test('confere o dígito verificador', () {
      expect(isValidGtin('7891024134702'), isTrue); // EAN-13 brasileiro
      expect(isValidGtin('7891024134703'), isFalse); // um número trocado
      expect(isValidGtin('036000291452'), isTrue); // UPC-A
      expect(isValidGtin('78910241'), isFalse);
      expect(isValidGtin('789102414'), isFalse); // 9 números
    });

    test('código curto da fábrica ou com letra não vale', () {
      expect(productBarcode('015410'), isNull); // o do verso do tubo
      expect(productBarcode('PS0088852'), isNull);
      expect(productBarcode('7891024134703'), isNull);
      expect(productBarcode(' 789 1024 134702 '), '7891024134702');
      expect(productBarcode('789-1024134702'), '7891024134702');
    });

    test('abre o UPC-E', () {
      expect(expandUpcE('04252614'), '042100005264');
      expect(productBarcode('04252614'), '04252614');
      expect(searchBarcode('04252614'), '0042100005264');
    });

    test('UPC-A, EAN-13 com zero e GTIN-14 são o mesmo produto', () {
      expect(searchBarcode('036000291452'), '0036000291452');
      expect(sameBarcode('036000291452', '0036000291452'), isTrue);
      expect(sameBarcode('00036000291452', '036000291452'), isTrue);
      expect(sameBarcode('7891024134702', '7891000100103'), isFalse);
      expect(sameBarcode(null, '7891024134702'), isFalse);
    });

    test('da câmera, fica com o primeiro código de produto válido', () {
      expect(
        pickScannedCode(ScanKind.barcode, [
          null,
          '',
          '015410',
          '7891024134702',
        ]),
        '7891024134702',
      );
      expect(pickScannedCode(ScanKind.barcode, ['7891024134703']), isNull);
      expect(
        pickScannedCode(ScanKind.receipt, ['https://nfce.example/qr?p=1']),
        'https://nfce.example/qr?p=1',
      );
    });

    test('acha o produto guardado com o código escrito de outro jeito', () {
      const p = Product(id: 'p', name: 'Pasta', barcode: '036000291452');
      expect(findProduct([p], barcode: '0036000291452'), p);
    });
  });

  group('busca do nome', () {
    test('acha Colgate na base de cosméticos', () async {
      final asked = <Uri>[];
      final name = await lookupProductName(
        '7891024134702',
        client: _bases({
          'world.openbeautyfacts.org': {
            'product_name': 'Creme Dental Total 12 Clean Mint',
            'brands': 'Colgate, Colgate-Palmolive',
            'quantity': '90 g',
          },
        }, asked),
      );
      expect(name, 'Creme Dental Total 12 Clean Mint Colgate 90 g');
      expect(asked.map((u) => u.host).toSet(), containsAll(productDatabases));
      expect(asked.first.path, '/api/v2/product/7891024134702.json');
    });

    test('acha produto de limpeza na base de outros produtos', () async {
      final name = await lookupProductName(
        '7891000100103',
        client: _bases({
          'world.openproductsfacts.org': {
            'product_name_pt': 'Detergente Ypê Neutro',
            'brands': 'Ypê',
            'quantity': '500 ml',
          },
        }, []),
      );
      expect(name, 'Detergente Ypê Neutro 500 ml');
    });

    test('UPC-A é buscado com 13 números', () async {
      final asked = <Uri>[];
      await lookupProductName('036000291452', client: _bases({}, asked));
      expect(
        asked.every((u) => u.path == '/api/v2/product/0036000291452.json'),
        isTrue,
      );
    });

    test('nenhuma base conhece ou sem internet: null', () async {
      expect(
        await lookupProductName('7891024134702', client: _bases({}, [])),
        isNull,
      );
      expect(
        await lookupProductName(
          '7891024134702',
          client: MockClient((_) async => throw http.ClientException('off')),
        ),
        isNull,
      );
    });

    test('monta o nome em português, com marca e tamanho', () {
      expect(
        productNameFrom({
          'product_name_pt': 'Sabonete',
          'product_name': 'Soap',
          'brands': 'Palmolive',
          'quantity': '85 g',
        }),
        'Sabonete Palmolive 85 g',
      );
      expect(
        productNameFrom({'generic_name': 'Sabonete em barra'}),
        'Sabonete em barra',
      );
      expect(productNameFrom({'brands': 'Palmolive'}), isNull);
    });
  });

  group('tela da câmera', () {
    Future<void> open(
      WidgetTester tester, {
      bool showHelp = false,
      bool zoomed = false,
      VoidCallback? onZoom,
    }) async {
      tester.view.physicalSize = const Size(390, 844) * 2;
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: SpendleColors.all.first.toThemeData(),
          home: Scaffold(
            body: ScannerOverlay(
              kind: ScanKind.barcode,
              onClose: () {},
              onTorch: () {},
              onTypeCode: () {},
              onZoom: onZoom ?? () {},
              zoomed: zoomed,
              showHelp: showHelp,
            ),
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('ajuda de onde fica o código só quando demora', (tester) async {
      await open(tester);
      expect(find.text('Não está lendo?'), findsNothing);
      await open(tester, showHelp: true);
      expect(find.text('Não está lendo?'), findsOneWidget);
      expect(find.textContaining('começa com 789'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('botão de aproximar e afastar', (tester) async {
      var taps = 0;
      await open(tester, onZoom: () => taps++);
      await tester.tap(find.byTooltip('Aproximar'));
      expect(taps, 1);
      await open(tester, zoomed: true);
      expect(find.byTooltip('Afastar'), findsOneWidget);
    });

    test('no Android a câmera abre com zoom para ler de longe', () {
      expect(scannerInitialZoom(TargetPlatform.android), 2.0);
      // No iPhone o valor seria lido como 0 a 1: abre sem zoom.
      expect(scannerInitialZoom(TargetPlatform.iOS), isNull);
    });

    test('a câmera da etiqueta abre com zoom dentro do que ela aceita', () {
      expect(priceTagZoomLevel(1, 8), 1.5);
      expect(priceTagZoomLevel(1, 1.2), 1.2);
      expect(priceTagZoomLevel(1, 1), isNull);
    });

    test('a ajuda aparece depois de alguns segundos', () {
      expect(scannerHelpDelay, const Duration(seconds: 6));
    });
  });
}
