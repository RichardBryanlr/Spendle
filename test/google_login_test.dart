import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendle/app.dart';
import 'package:spendle/features/auth/auth.dart';
import 'package:spendle/features/auth/google_login.dart';
import 'package:spendle/features/auth/loopback_login_io.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Faz um GET cru, sem HttpClient (os testes de tela trocam o HttpClient
/// por um falso), e devolve a primeira linha e o corpo da resposta.
Future<(String, String)> _get(Uri url) async {
  final socket = await Socket.connect(url.host, url.port);
  socket.write(
    'GET ${url.path}${url.hasQuery ? '?${url.query}' : ''} HTTP/1.1\r\n'
    'Host: ${url.host}:${url.port}\r\nConnection: close\r\n\r\n',
  );
  await socket.flush();
  final text = await utf8.decoder.bind(socket).join();
  socket.destroy();
  final status = text.split('\r\n').first;
  final start = text.indexOf('\r\n\r\n');
  final body = start < 0 ? '' : text.substring(start + 4);
  return (status, body);
}

/// Login no computador com o Google fingido: [answer] é o que o "navegador"
/// faz com o endereço de volta.
LoopbackLogin _login({
  required Future<void> Function(Uri redirect) answer,
  List<String>? exchanged,
  Duration timeout = const Duration(seconds: 5),
}) => LoopbackLogin(
  port: 0,
  timeout: timeout,
  loginUrl: (redirect) async =>
      'https://exemplo.supabase.co/auth/v1/authorize?provider=google'
      '&redirect_to=${Uri.encodeComponent(redirect)}',
  exchange: (code) async => exchanged?.add(code),
  open: (url) async {
    final redirect = Uri.parse(url.queryParameters['redirect_to']!);
    unawaited(answer(redirect));
    return true;
  },
);

void main() {
  group('onde o login com Google acontece', () {
    test('site, celular e computador', () {
      expect(
        googleLoginModeFor(web: true, platform: TargetPlatform.android),
        GoogleLoginMode.web,
      );
      expect(
        googleLoginModeFor(web: false, platform: TargetPlatform.android),
        GoogleLoginMode.deepLink,
      );
      expect(
        googleLoginModeFor(web: false, platform: TargetPlatform.windows),
        GoogleLoginMode.loopback,
      );
      expect(
        googleLoginModeFor(web: false, platform: TargetPlatform.linux),
        GoogleLoginMode.loopback,
      );
      // iOS e macOS não são publicados e não têm o endereço de volta.
      expect(
        googleLoginModeFor(web: false, platform: TargetPlatform.iOS),
        GoogleLoginMode.unsupported,
      );
      expect(
        googleLoginModeFor(web: false, platform: TargetPlatform.macOS),
        GoogleLoginMode.unsupported,
      );
    });

    test('o site volta para o próprio endereço, sem ? nem #', () {
      expect(
        webLoginRedirect(
          Uri.parse('https://exemplo.github.io/Spendle/?code=velho#/inicio'),
        ),
        'https://exemplo.github.io/Spendle/',
      );
      expect(
        webLoginRedirect(Uri.parse('http://localhost:5000/')),
        'http://localhost:5000/',
      );
    });

    test('os endereços de volta são os cadastrados no Supabase', () {
      expect(mobileLoginRedirect, 'com.spendle.spendle://login-callback');
      expect(desktopLoginRedirect, 'http://127.0.0.1:43823/login');
    });
  });

  group('só a volta do login vira sessão', () {
    test('no celular, só o link do Spendle com o código', () {
      expect(
        isLoginCallback(
          Uri.parse('com.spendle.spendle://login-callback?code=abc'),
          web: false,
        ),
        isTrue,
      );
      expect(
        isLoginCallback(
          Uri.parse(
            'com.spendle.spendle://login-callback'
            '?error=access_denied&error_description=Signups+not+allowed',
          ),
          web: false,
        ),
        isTrue,
      );
      // Arquivo aberto pelo "Abrir com" que por acaso tem ?code=.
      expect(
        isLoginCallback(
          Uri.parse('content://banco/fatura.csv?code=abc'),
          web: false,
        ),
        isFalse,
      );
      expect(
        isLoginCallback(
          Uri.parse('com.spendle.spendle://outra-coisa?code=abc'),
          web: false,
        ),
        isFalse,
      );
      expect(
        isLoginCallback(
          Uri.parse('com.spendle.spendle://login-callback'),
          web: false,
        ),
        isFalse,
      );
    });

    test('no site, o endereço com o código', () {
      expect(
        isLoginCallback(
          Uri.parse('https://exemplo.github.io/Spendle/?code=abc'),
          web: true,
        ),
        isTrue,
      );
      expect(
        isLoginCallback(
          Uri.parse('https://exemplo.github.io/Spendle/#/'),
          web: true,
        ),
        isFalse,
      );
    });
  });

  group('login com Google no computador', () {
    test('o navegador volta com o código e o app troca pela sessão', () async {
      final exchanged = <String>[];
      String? page;
      final answered = Completer<void>();
      final login = _login(
        exchanged: exchanged,
        answer: (redirect) async {
          expect(redirect.host, '127.0.0.1');
          expect(redirect.path, '/login');
          // Outro endereço no servidor não atrapalha a espera.
          final (other, _) = await _get(redirect.replace(path: '/favicon.ico'));
          expect(other, contains('404'));
          final (status, body) = await _get(
            redirect.replace(queryParameters: {'code': 'codigo-1'}),
          );
          expect(status, contains('200'));
          page = body;
          answered.complete();
        },
      );
      expect(await login.run(), isTrue);
      await answered.future;
      expect(exchanged, ['codigo-1']);
      expect(page, contains('Pode voltar ao Spendle'));
    });

    test('o servidor fecha depois do login', () async {
      late Uri redirect;
      final login = _login(
        answer: (r) async {
          redirect = r;
          await _get(r.replace(queryParameters: {'code': 'x'}));
        },
      );
      await login.run();
      await expectLater(
        Socket.connect(redirect.host, redirect.port),
        throwsA(isA<SocketException>()),
      );
    });

    test('a recusa do Google vira a mensagem do erro', () async {
      final login = _login(
        answer: (r) async {
          await _get(
            r.replace(
              queryParameters: {
                'error': 'access_denied',
                'error_description': 'Signups not allowed for this instance',
              },
            ),
          );
        },
      );
      final error = await login.run().then<Object?>(
        (_) => null,
        onError: (Object e) => e,
      );
      expect(error, isA<LoopbackLoginError>());
      expect(
        loginErrorMessage(error!),
        contains('ainda não tem acesso ao Spendle'),
      );
    });

    test('Cancelar para de esperar', () async {
      late LoopbackLogin login;
      login = _login(answer: (_) async => login.cancel());
      expect(await login.run(), isFalse);
    });

    test('sem resposta, desiste depois do tempo', () async {
      final login = _login(
        answer: (_) async {},
        timeout: const Duration(milliseconds: 200),
      );
      await expectLater(login.run(), throwsA(isA<LoopbackLoginError>()));
    });

    test('porta ocupada avisa em vez de travar', () async {
      final busy = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(busy.close);
      final login = LoopbackLogin(
        port: busy.port,
        loginUrl: (_) async => fail('não deveria abrir o Google'),
        exchange: (_) async {},
        open: (_) async => true,
      );
      await expectLater(
        login.run(),
        throwsA(
          isA<LoopbackLoginError>().having(
            (e) => e.message,
            'message',
            contains('outro programa está usando'),
          ),
        ),
      );
    });
  });

  test('erros do login viram texto para a tela', () {
    expect(
      loginErrorMessage(
        const AuthException('Signups not allowed for this instance'),
      ),
      contains('Peça a quem te convidou'),
    );
    expect(
      loginErrorMessage(const AuthException('Invalid login credentials')),
      'Invalid login credentials',
    );
  });

  testWidgets('a tela de login oferece entrar com Google', (tester) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    SharedPreferences.setMockInitialValues({});
    final client = GoTrueClient(
      url: 'https://exemplo.supabase.co/auth/v1',
      autoRefreshToken: false,
    );
    addTearDown(client.dispose);
    await tester.pumpWidget(
      BareApp(home: LoginPage(auth: AuthService(client))),
    );
    await tester.pump();
    expect(find.text('Entrar com Google'), findsOneWidget);
    expect(find.text('Ou entre com e-mail e senha:'), findsOneWidget);
    expect(find.text('Entrar'), findsOneWidget);
  });
}
