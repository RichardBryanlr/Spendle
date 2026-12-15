import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' show ClientException;
import 'package:material_ui/material_ui.dart';
import 'package:spendle/core/card_brands.dart';
import 'package:spendle/data/friendly_error.dart';
import 'package:spendle/features/cards/card_editor.dart';
import 'package:spendle/ui/theme/spendle_theme.dart';
import 'package:spendle/ui/widgets/secondary_screen.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Widget _themed(Widget child) => MaterialApp(
  theme: SpendleColors.byId('musgo_lima').toThemeData(),
  home: Scaffold(body: child),
);

CardBrand _bank(String name) => cardBrands.firstWhere((b) => b.name == name);

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  group('mensagens de erro', () {
    test('tabela que falta no servidor', () {
      final text = friendlyError(
        const PostgrestException(
          message: "Could not find the table 'public.financings'",
          code: 'PGRST205',
        ),
      );
      expect(text, contains('ainda não foi ativada'));
      expect(text, isNot(contains('Postgrest')));
    });

    test('permissão negada', () {
      final text = friendlyError(
        const PostgrestException(message: 'permission denied', code: '42501'),
      );
      expect(text, isNot(contains('GRANT')));
      expect(text, contains('servidor'));
    });

    test('sem internet', () {
      expect(friendlyError(ClientException('x')), contains('internet'));
      expect(friendlyError(TimeoutException('x')), contains('internet'));
    });

    test('mensagem do próprio app passa como está', () {
      expect(
        friendlyError(Exception('Código de convite inválido')),
        'Código de convite inválido',
      );
    });

    test('erro desconhecido não mostra detalhes técnicos', () {
      expect(friendlyError(StateError('boom')), isNot(contains('boom')));
    });
  });

  group('apelido do cartão', () {
    test('troca quando é vazio ou o nome de um banco', () {
      expect(nicknameForBank(current: '', bank: _bank('Itaú')), 'Itaú');
      expect(
        nicknameForBank(
          current: 'nubank',
          bank: _bank('Itaú'),
          previous: _bank('Nubank'),
        ),
        'Itaú',
      );
    });

    test('troca só o nome do banco dentro do apelido', () {
      expect(
        nicknameForBank(
          current: 'Nubank Black',
          bank: _bank('Itaú'),
          previous: _bank('Nubank'),
        ),
        'Itaú Black',
      );
    });

    test('um apelido próprio fica', () {
      expect(
        nicknameForBank(
          current: 'Cartão da Ana',
          bank: _bank('Itaú'),
          previous: _bank('Nubank'),
        ),
        isNull,
      );
    });

    testWidgets('tocar no banco troca o apelido e marca a opção', (
      tester,
    ) async {
      final name = TextEditingController(text: 'Nubank');
      final closing = TextEditingController(text: '1');
      final color = ValueNotifier<int>(_bank('Nubank').color);
      await tester.pumpWidget(
        _themed(
          SingleChildScrollView(
            child: SizedBox(
              width: 420,
              child: CardEditorForm(
                name: name,
                closing: closing,
                color: color,
                editing: true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      bool selected(String bank) => tester
          .widget<Semantics>(
            find.byWidgetPredicate(
              (w) =>
                  w is Semantics &&
                  w.properties.label == bank &&
                  w.properties.button == true,
            ),
          )
          .properties
          .selected!;
      expect(selected('Nubank'), isTrue);

      await tester.tap(find.text('Itaú').first);
      await tester.pumpAndSettle();
      expect(name.text, 'Itaú');
      expect(color.value, _bank('Itaú').color);
      expect(selected('Itaú'), isTrue);
      expect(selected('Nubank'), isFalse);
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    });
  });

  group('lista de opções', () {
    Widget picker(ValueChanged<String?> onSelected, {String? current}) =>
        _themed(
          Column(
            children: [
              const Spacer(),
              const TextField(key: Key('campo'), autofocus: true),
              SizedBox(
                width: 300,
                child: PillDropdown<String?>(
                  key: const Key('cartao'),
                  label: 'Nubank',
                  items: const [
                    (null, 'Sem cartão definido'),
                    ('n', 'Nubank'),
                    ('i', 'Itaú'),
                  ],
                  onSelected: onSelected,
                  isSelected: (v) => v == current,
                  height: 44,
                ),
              ),
              const SizedBox(height: 200),
            ],
          ),
        );

    testWidgets('abre logo abaixo do campo e marca a opção atual', (
      tester,
    ) async {
      String? picked;
      await tester.pumpWidget(picker((v) => picked = v, current: 'n'));
      await tester.tap(find.byKey(const Key('cartao')));
      await tester.pumpAndSettle();
      final field = tester.getRect(find.byKey(const Key('cartao')));
      final first = tester.getRect(find.text('Sem cartão definido').last);
      expect(first.top, greaterThan(field.bottom - 1));
      expect(first.top - field.bottom, lessThan(40));
      expect(find.byType(PopupMenuItem<(String?,)>), findsNWidgets(3));
      await tester.tap(find.text('Itaú').last);
      await tester.pumpAndSettle();
      expect(picked, 'i');
    });

    testWidgets('com o teclado aberto, fecha o teclado antes de abrir', (
      tester,
    ) async {
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(picker((_) {}));
      await tester.pump();
      final before = tester.getRect(find.byKey(const Key('cartao')));

      await tester.tap(find.byKey(const Key('cartao')));
      await tester.pump(const Duration(milliseconds: 40));
      // O teclado some e o campo desce.
      tester.view.viewInsets = FakeViewPadding.zero;
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pumpAndSettle();
      final after = tester.getRect(find.byKey(const Key('cartao')));
      expect(after.top, greaterThan(before.top));
      final first = tester.getRect(find.text('Sem cartão definido').last);
      // A lista acompanha o campo na posição nova (antes ficava lá no alto).
      expect(first.top, greaterThan(after.bottom - 1));
    });
  });

  group('lima no fundo claro', () {
    test('o lima ganha uma borda mais escura; cores fortes não', () {
      final lima = SpendleColors.byId('lima_claro');
      final edge = lima.edgeFor(lima.mainButtons)!;
      expect(
        edge.computeLuminance(),
        lessThan(lima.mainButtons.computeLuminance()),
      );
      // Continua sendo um verde-lima, só mais fechado.
      expect(
        HSLColor.fromColor(edge).hue,
        closeTo(HSLColor.fromColor(lima.mainButtons).hue, 3),
      );
      final musgo = SpendleColors.byId('musgo_lima');
      expect(musgo.edgeFor(musgo.accent), isNotNull);
      expect(musgo.edgeFor(musgo.mainButtons), isNull);
      for (final t in SpendleColors.all) {
        if (t.brightness == Brightness.dark) {
          expect(t.edgeFor(t.mainButtons), isNull, reason: t.id);
        }
      }
    });
  });
}
