/// Entrar com a conta Google, pelo login do Supabase.
///
/// O Google devolve a pessoa para um endereço diferente em cada plataforma:
///
/// - **web:** o próprio site (o endereço aberto agora, sem `?` e `#`);
/// - **Android:** o link `com.spendle.spendle://login-callback`, que o
///   AndroidManifest entrega ao app;
/// - **Windows e Linux:** `http://127.0.0.1:43823/login`, um servidor que o
///   app abre só no próprio computador enquanto espera o navegador.
///
/// Todos esses endereços precisam estar em Supabase › Authentication › URL
/// Configuration › Redirect URLs. O login usa PKCE: o código que volta pelo
/// navegador só vira sessão junto com um segredo que ficou no app, então
/// outro programa que pegue o código não consegue entrar com ele.
library;

import 'package:flutter/foundation.dart';

/// Esquema e endereço do link que traz a pessoa de volta ao app Android.
const mobileLoginScheme = 'com.spendle.spendle';
const mobileLoginHost = 'login-callback';
const mobileLoginRedirect = '$mobileLoginScheme://$mobileLoginHost';

/// Porta fixa do servidor local do login no computador. É fixa porque o
/// Supabase só aceita voltar para endereços cadastrados.
const desktopLoginPort = 43823;
const desktopLoginPath = '/login';
const desktopLoginRedirect =
    'http://127.0.0.1:$desktopLoginPort$desktopLoginPath';

/// Como o login com Google acontece em cada plataforma.
enum GoogleLoginMode {
  /// O site vai para o Google e volta com a sessão no endereço.
  web,

  /// O navegador do celular volta pelo link do app.
  deepLink,

  /// O navegador do computador volta para o servidor local do app.
  loopback,

  /// Plataforma ainda sem o endereço de volta configurado (iOS e macOS,
  /// que não são publicados): o botão não aparece.
  unsupported,
}

GoogleLoginMode googleLoginModeFor({
  required bool web,
  required TargetPlatform platform,
}) {
  if (web) return GoogleLoginMode.web;
  return switch (platform) {
    TargetPlatform.android => GoogleLoginMode.deepLink,
    TargetPlatform.windows || TargetPlatform.linux => GoogleLoginMode.loopback,
    _ => GoogleLoginMode.unsupported,
  };
}

GoogleLoginMode get currentGoogleLoginMode =>
    googleLoginModeFor(web: kIsWeb, platform: defaultTargetPlatform);

/// Para onde o Google devolve a pessoa no site: o endereço aberto agora,
/// sem consulta nem fragmento (ex.: https://richardbryanlr.github.io/Spendle/).
String webLoginRedirect(Uri current) => Uri(
  scheme: current.scheme,
  host: current.host,
  port: current.hasPort ? current.port : null,
  path: current.path,
).toString();

/// true quando um link recebido é a volta do login. No celular, só o link
/// do Spendle conta, para que outro link com `?code=` (de um arquivo aberto
/// pelo app, por exemplo) não seja tratado como login. No site, vale o
/// comportamento do Supabase: o endereço com `code` ou `error`.
bool isLoginCallback(Uri uri, {bool web = kIsWeb}) {
  if (!web &&
      (uri.scheme != mobileLoginScheme || uri.host != mobileLoginHost)) {
    return false;
  }
  final fragment = Uri.splitQueryString(uri.fragment);
  bool has(String key) =>
      uri.queryParameters.containsKey(key) || fragment.containsKey(key);
  return has('code') ||
      has('access_token') ||
      has('error') ||
      has('error_code') ||
      has('error_description');
}
