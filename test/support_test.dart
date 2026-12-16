import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;
import 'package:spendle/app.dart';
import 'package:spendle/core/i18n.dart';
import 'package:spendle/core/pix.dart';
import 'package:spendle/data/friendly_error.dart';
import 'package:spendle/data/repositories/spendle_repository.dart';
import 'package:spendle/data/repositories/support_repository.dart';
import 'package:spendle/state/providers.dart';

// Valores inventados (o exemplo do manual do Pix do Banco Central).
const _key = '123e4567-e12b-12d1-a456-426655440000';
const _info = SupportInfo(
  pixKey: _key,
  pixName: 'Fulano de Tal',
  pixCity: 'BRASILIA',
);
const _kofi = 'https://ko-fi.com/exemplo';
const _withKofi = SupportInfo(
  pixKey: _key,
  pixName: 'Fulano de Tal',
  pixCity: 'BRASILIA',
  cardLink: _kofi,
);

Future<MemorySupportRepository> openSettings(
  WidgetTester tester, {
  SupportInfo info = const SupportInfo(),
  bool admin = false,
}) async {
  tester.view.physicalSize = const Size(390, 844) * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  final support = MemorySupportRepository(info: info, admin: admin);
  final repo = SpendleRepository.memory(support: support);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [repositoryProvider.overrideWithValue(repo)],
      child: const SpendleApp(),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Ajustes'));
  await tester.pumpAndSettle();
  return support;
}

Future<void> tapRow(WidgetTester tester, String label) async {
  final item = find.text(label);
  await tester.scrollUntilVisible(
    item,
    200,
    scrollable: find.byType(Scrollable).first,
  );
  // Traz a linha para o meio da lista: na beirada de baixo ela pode ficar
  // atrás da barra de abas.
  await tester.ensureVisible(item);
  await Scrollable.ensureVisible(tester.element(item), alignment: 0.5);
  await tester.pumpAndSettle();
  await tester.tap(item);
  await tester.pumpAndSettle();
}

Finder field(String hint) => find.byWidgetPredicate(
  (w) => w is TextField && w.decoration?.hintText == hint,
);

void main() {
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await initializeDateFormatting('pt_BR');
  });

  group('código Pix (BR Code)', () {
    test('igual ao exemplo do manual do Banco Central', () {
      expect(
        pixPayload(key: _key, name: 'Fulano de Tal', city: 'BRASILIA'),
        '00020126580014br.gov.bcb.pix0136$_key'
        '52040000530398658'
        '02BR5913Fulano de Tal6008BRASILIA62070503***63041D3D',
      );
    });

    test('com valor: campo 54 e CRC conferido', () {
      final code = pixPayload(
        key: _key,
        name: 'Fulano de Tal',
        city: 'BRASILIA',
        amountCents: 1000,
      );
      expect(code, contains('540510.00'));
      final body = code.substring(0, code.length - 4);
      expect(code.substring(code.length - 4), pixCrc16(body));
      expect(
        pixPayload(key: _key, name: 'A', city: 'B', amountCents: 123456),
        contains('54071234.56'),
      );
    });

    test('nome e cidade sem acentos e no tamanho do Pix', () {
      expect(pixText('São José dos Campos', pixCityMax), 'Sao Jose dos Ca');
      expect(pixText('  João   Ninguém  ', pixNameMax), 'Joao Ninguem');
      expect(
        pixText('Maria Aparecida de Souza Oliveira', pixNameMax).length,
        lessThanOrEqualTo(25),
      );
    });

    test('só aceita a chave aleatória', () {
      expect(isRandomPixKey(_key), isTrue);
      expect(isRandomPixKey(_key.toUpperCase()), isTrue);
      expect(isRandomPixKey('12345678900'), isFalse);
      expect(isRandomPixKey('alguem@exemplo.com'), isFalse);
      expect(isRandomPixKey('+5511999999999'), isFalse);
    });
  });

  test('só o dono grava os dados do apoio', () async {
    final repo = MemorySupportRepository();
    expect(() => repo.save(_info), throwsStateError);
    repo.admin = true;
    await repo.save(_info);
    expect((await repo.load()).hasPix, isTrue);
  });

  testWidgets('Ajustes em grupos; sem dados do apoio, nada de apoio', (
    tester,
  ) async {
    await openSettings(tester);
    expect(find.text('Alterar Tema'), findsOneWidget);
    expect(find.text('Apoiar o Spendle'), findsNothing);
    expect(find.text('Dados do apoio'), findsNothing);
    // Os grupos, na ordem da tela, e nada sumiu: os itens de antes
    // continuam lá.
    for (final label in [
      'Preferências',
      'Idioma',
      'Moeda',
      'Suas contas',
      'Financiamentos',
      'Gerenciar Vales',
      'Empresas',
      'Metas',
      'Casas compartilhadas',
      'Ferramentas',
      'Importar fatura do banco',
      'Resumo do mês',
      'Ajuda',
      'Ver o tutorial',
    ]) {
      await tester.scrollUntilVisible(
        find.text(label),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text(label), findsOneWidget, reason: label);
    }
  });

  testWidgets('apoiar com Pix: valor digitado, QR Code e código copiado', (
    tester,
  ) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    await openSettings(tester, info: _info);
    expect(find.text('Dados do apoio'), findsNothing);
    await tapRow(tester, 'Apoiar o Spendle');
    // Sem valores sugeridos: quem apoia escolhe.
    expect(find.text('R\$ 5'), findsNothing);
    expect(find.text('R\$ 10'), findsNothing);
    expect(find.text('Outro'), findsNothing);
    expect(find.text('Apoiar de fora do Brasil'), findsNothing);
    await tester.enterText(field('Valor em reais'), '1500');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apoiar com Pix'));
    await tester.pumpAndSettle();
    expect(find.text('R\$ 15,00'), findsOneWidget);
    expect(find.byType(QrImageView), findsOneWidget);
    expect(find.text('Obrigado pelo apoio!'), findsNothing);
    await tester.tap(find.text('Copiar código Pix'));
    await tester.pumpAndSettle();
    expect(copied, contains('540515.00'));
    expect(copied, contains(_key));
    expect(find.text('Código copiado'), findsOneWidget);
    expect(find.text('Obrigado pelo apoio!'), findsOneWidget);
  });

  testWidgets('sem valor, o código Pix vai sem valor', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    await openSettings(tester, info: _info);
    await tapRow(tester, 'Apoiar o Spendle');
    await tester.tap(find.text('Apoiar com Pix'));
    await tester.pumpAndSettle();
    expect(find.text('Valor livre'), findsOneWidget);
    expect(
      find.text('Prefere digitar o valor? Copiar só a chave'),
      findsNothing,
    );
    await tester.tap(find.text('Copiar código Pix'));
    await tester.pumpAndSettle();
    expect(copied, contains(_key));
    expect(copied, isNot(contains('5303986540')));
  });

  testWidgets('dono preenche os Dados do apoio; chave que não é aleatória '
      'é recusada', (tester) async {
    final support = await openSettings(tester, admin: true);
    // Sem dados, o dono vê o aviso de preencher.
    await tapRow(tester, 'Apoiar o Spendle');
    final notice = find.text(
      'Preencha os Dados do apoio, em Ajustes, para abrir o apoio por Pix.',
    );
    expect(notice, findsOneWidget);
    Navigator.of(tester.element(notice)).pop();
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Chave Pix e link de cartão'),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Só para você'), findsOneWidget);
    await tapRow(tester, 'Dados do apoio');
    await tester.enterText(
      field('Chave aleatória do seu banco'),
      '12345678900',
    );
    await tester.pumpAndSettle();
    expect(
      find.text('Use a chave aleatória. CPF e telefone ficariam visíveis.'),
      findsOneWidget,
    );
    await tester.enterText(field('Seu nome, até 25 letras'), 'Fulano de Tal');
    await tester.enterText(field('Sua cidade'), 'Brasília');
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();
    expect(support.info.isEmpty, isTrue);

    await tester.enterText(field('Chave aleatória do seu banco'), _key);
    // Só link do Ko-fi: outro site é recusado.
    await tester.enterText(
      field('https://ko-fi.com/sua-pagina'),
      'https://pagamento.exemplo.com/spendle',
    );
    await tester.pumpAndSettle();
    expect(
      find.text('Use o link da sua página, que começa com https://ko-fi.com/'),
      findsOneWidget,
    );
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();
    expect(support.info.isEmpty, isTrue);

    await tester.enterText(field('https://ko-fi.com/sua-pagina'), _kofi);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();
    expect(support.info.pixKey, _key);
    expect(support.info.pixCity, 'Brasília');
    expect(support.info.hasKofi, isTrue);
  });

  test('só vale link de página do Ko-fi', () {
    expect(isKofiLink(_kofi), isTrue);
    expect(isKofiLink('https://www.ko-fi.com/exemplo'), isTrue);
    expect(isKofiLink('https://ko-fi.com/'), isFalse);
    expect(isKofiLink('http://ko-fi.com/exemplo'), isFalse);
    expect(isKofiLink('https://ko-fi.com.exemplo.com/x'), isFalse);
    expect(isKofiLink('https://exemplo.com/ko-fi.com/x'), isFalse);
    expect(isKofiLink('https://alguem@ko-fi.com/x'), isFalse);
    expect(isKofiLink('ko-fi.com/exemplo'), isFalse);
  });

  test('link com HTTPS maiúsculo vale e é salvo em minúsculas', () {
    // O teclado do celular escreveu assim, e o banco só aceita "https://".
    const typed = 'HTTPS://ko-fi.com/richardbryan';
    expect(isKofiLink(typed), isTrue);
    expect(
      kofiLink(' Https://KO-FI.com/RichardBryan '),
      'https://ko-fi.com/RichardBryan',
    );
    final row = const SupportInfo(cardLink: typed).toMap();
    expect(row['card_link'], 'https://ko-fi.com/richardbryan');
  });

  test('recusa do banco ao link não diz que o texto é grande demais', () {
    final linkRule = friendlyError(
      const PostgrestException(
        message:
            'new row for relation "support_settings" violates check '
            'constraint "support_settings_card_link_check"',
        code: '23514',
      ),
    );
    expect(linkRule, contains('https://'));
    expect(linkRule, isNot(contains('grande demais')));
    final size = friendlyError(
      const PostgrestException(
        message:
            'new row for relation "products" violates check constraint '
            '"products_name_size"',
        code: '23514',
      ),
    );
    expect(size, contains('grande demais'));
  });

  group('apoio de fora do Brasil', () {
    tearDown(I18n.instance.reset);

    testWidgets('em reais: Pix primeiro, Ko-fi embaixo', (tester) async {
      await openSettings(tester, info: _withKofi);
      await tapRow(tester, 'Apoiar o Spendle');
      final pix = find.text('Apoiar com Pix');
      final kofi = find.text('Apoiar de fora do Brasil');
      expect(pix, findsOneWidget);
      expect(kofi, findsOneWidget);
      expect(find.text('Cartão ou PayPal, pelo Ko-fi.'), findsOneWidget);
      expect(tester.getTopLeft(pix).dy, lessThan(tester.getTopLeft(kofi).dy));
    });

    testWidgets('outra moeda: Ko-fi primeiro e Pix sem valor', (tester) async {
      await openSettings(tester, info: _withKofi);
      I18n.instance.set(currency: AppCurrency.usd);
      await tester.pumpAndSettle();
      await tapRow(tester, 'Apoiar o Spendle');
      final kofi = find.text('Apoiar com cartão ou PayPal');
      final pix = find.text('Está no Brasil? Apoiar com Pix');
      expect(kofi, findsOneWidget);
      expect(pix, findsOneWidget);
      expect(field('Valor em reais'), findsNothing);
      expect(tester.getTopLeft(kofi).dy, lessThan(tester.getTopLeft(pix).dy));
      await tester.tap(pix);
      await tester.pumpAndSettle();
      expect(find.text('Valor livre'), findsOneWidget);
    });

    testWidgets('sem link do Ko-fi, nada de apoio de fora', (tester) async {
      await openSettings(tester, info: _info);
      I18n.instance.set(currency: AppCurrency.usd);
      await tester.pumpAndSettle();
      await tapRow(tester, 'Apoiar o Spendle');
      expect(find.text('Apoiar com Pix'), findsOneWidget);
      expect(find.text('Apoiar de fora do Brasil'), findsNothing);
      expect(find.text('Apoiar com cartão ou PayPal'), findsNothing);
    });

    testWidgets('link que não é do Ko-fi não aparece', (tester) async {
      await openSettings(
        tester,
        info: const SupportInfo(
          pixKey: _key,
          pixName: 'Fulano de Tal',
          pixCity: 'BRASILIA',
          cardLink: 'https://pagamento.exemplo.com/spendle',
        ),
      );
      await tapRow(tester, 'Apoiar o Spendle');
      expect(find.text('Apoiar de fora do Brasil'), findsNothing);
    });
  });
}
