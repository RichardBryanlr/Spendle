import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../core/i18n.dart';
import 'google_login.dart';

/// Falha do login com Google no computador, já com a mensagem para a tela.
class LoopbackLoginError implements Exception {
  const LoopbackLoginError(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Login com Google no computador (Windows e Linux).
///
/// Abre um servidor só em 127.0.0.1 (nada de fora do computador alcança),
/// abre o Google no navegador e espera ele voltar com o código. O código
/// sozinho não serve: [exchange] troca ele pela sessão junto com o segredo
/// PKCE que ficou guardado no app. O servidor fecha assim que o login
/// termina, é cancelado ou passa de [timeout].
class LoopbackLogin {
  LoopbackLogin({
    required this.loginUrl,
    required this.exchange,
    required this.open,
    this.port = desktopLoginPort,
    this.timeout = const Duration(minutes: 5),
  });

  /// Monta o endereço do Google, dizendo para onde voltar.
  final Future<String> Function(String redirectTo) loginUrl;

  /// Troca o código que voltou pela sessão.
  final Future<void> Function(String code) exchange;

  /// Abre o endereço no navegador.
  final Future<bool> Function(Uri url) open;

  /// 0 escolhe uma porta livre (só nos testes: o Supabase só volta para a
  /// porta cadastrada).
  final int port;
  final Duration timeout;

  final _cancelled = Completer<void>();

  /// A pessoa desistiu (botão Cancelar na tela de login).
  void cancel() {
    if (!_cancelled.isCompleted) _cancelled.complete();
  }

  /// true quando entrou; false quando foi cancelado. Erros chegam como
  /// [LoopbackLoginError] (ou o erro do Supabase na troca do código).
  Future<bool> run() async {
    final HttpServer server;
    try {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
    } on SocketException {
      throw LoopbackLoginError(
        tr(
          'Não deu para esperar a volta do Google: outro programa está usando '
          'a porta do login. Feche as outras janelas do Spendle e tente de novo.',
        ),
      );
    }
    final result = Completer<String?>();
    // Um erro que chega quando ninguém mais espera não derruba o app.
    result.future.ignore();
    final subscription = server.listen((r) => _handle(r, result));
    final timer = Timer(timeout, () {
      if (!result.isCompleted) {
        result.completeError(
          LoopbackLoginError(
            tr('O login com Google demorou demais. Tente de novo.'),
          ),
        );
      }
    });
    unawaited(
      _cancelled.future.then((_) {
        if (!result.isCompleted) result.complete(null);
      }),
    );
    try {
      final redirect = 'http://127.0.0.1:${server.port}$desktopLoginPath';
      final url = await loginUrl(redirect);
      if (_cancelled.isCompleted) return false;
      if (!await open(Uri.parse(url))) {
        throw LoopbackLoginError(tr('Não deu para abrir o navegador.'));
      }
      final code = await result.future;
      if (code == null) return false;
      await exchange(code);
      return true;
    } finally {
      timer.cancel();
      await subscription.cancel();
      await server.close(force: true);
    }
  }

  Future<void> _handle(HttpRequest request, Completer<String?> result) async {
    final response = request.response;
    try {
      if (request.method != 'GET' ||
          request.uri.path != desktopLoginPath ||
          result.isCompleted) {
        response.statusCode = HttpStatus.notFound;
        await response.close();
        return;
      }
      final query = request.uri.queryParameters;
      final code = query['code'] ?? '';
      final error = query['error_description'] ?? query['error'];
      final ok = code.isNotEmpty;
      response.headers
        ..contentType = ContentType.html
        ..set(HttpHeaders.cacheControlHeader, 'no-store');
      response.write(loginDonePage(ok: ok));
      await response.close();
      if (result.isCompleted) return;
      if (ok) {
        result.complete(code);
      } else {
        result.completeError(
          LoopbackLoginError(error ?? tr('O Google não confirmou o login.')),
        );
      }
    } catch (_) {
      // O navegador fechou a conexão antes da resposta: nada a fazer.
    }
  }
}

/// Página que o navegador mostra quando volta do Google.
String loginDonePage({required bool ok}) {
  final escape = const HtmlEscape();
  final title = escape.convert(
    ok ? tr('Pronto! Pode voltar ao Spendle.') : tr('O login não terminou.'),
  );
  final body = escape.convert(
    ok
        ? tr('Esta aba já pode ser fechada.')
        : tr('Volte ao Spendle e tente de novo.'),
  );
  return '<!doctype html><html><head><meta charset="utf-8">'
      '<title>Spendle</title></head>'
      '<body style="font-family:sans-serif;text-align:center;padding:48px">'
      '<h2>$title</h2><p>$body</p></body></html>';
}
