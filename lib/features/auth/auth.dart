import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/app_config.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/spendle_widgets.dart';
import '../../core/i18n.dart';
import 'google_login.dart';
import 'loopback_login.dart';

/// Login no Supabase: com a conta Google (que também cria a conta na
/// primeira vez) ou com e-mail e senha de uma conta criada no painel.
///
/// Quem pode entrar com Google é decidido no Supabase (Authentication ›
/// Sign In / Providers): com "Allow new users to sign up" desligado, só
/// entra quem já tem conta; ligado, qualquer conta Google cria a sua.
/// Veja "Entrar com Google" no README.
///
/// Cada usuário tem os próprios dados; ao entrar com a mesma conta no
/// celular, no computador e na web, todos veem a mesma informação.
class AuthService {
  AuthService(this._auth);

  final GoTrueClient _auth;

  Stream<AuthState> get changes => _auth.onAuthStateChange;
  Session? get session => _auth.currentSession;
  String? get currentEmail => _auth.currentUser?.email;

  Future<void> signIn(String email, String password) =>
      _auth.signInWithPassword(email: email, password: password);

  /// Web e Android: abre o Google. A sessão chega depois, por [changes],
  /// quando o navegador volta para o site ou para o app.
  Future<void> openGoogleLogin() async {
    final redirect = currentGoogleLoginMode == GoogleLoginMode.web
        ? webLoginRedirect(Uri.base)
        : mobileLoginRedirect;
    await _auth.signInWithOAuth(
      OAuthProvider.google,
      redirectTo: redirect,
      queryParams: _googleParams,
    );
  }

  /// Windows e Linux: login pelo navegador com servidor local.
  LoopbackLogin desktopGoogleLogin() => LoopbackLogin(
    loginUrl: (redirect) async => (await _auth.getOAuthSignInUrl(
      provider: OAuthProvider.google,
      redirectTo: redirect,
      queryParams: _googleParams,
    )).url,
    exchange: (code) => _auth.exchangeCodeForSession(code),
    open: (url) => launchUrl(url, mode: LaunchMode.externalApplication),
  );

  /// Deixa escolher a conta Google, para quem tem mais de uma.
  static const _googleParams = {'prompt': 'select_account'};

  Future<void> signOut() => _auth.signOut();
}

/// Mensagem do erro de login para a tela. O Supabase responde em inglês;
/// a recusa de conta nova vira um aviso claro para quem está testando.
String loginErrorMessage(Object error) {
  final text = switch (error) {
    AuthException(:final message) => message,
    LoopbackLoginError(:final message) => message,
    _ => '$error',
  };
  final lower = text.toLowerCase();
  if (lower.contains('signups not allowed') ||
      lower.contains('signup is disabled')) {
    return tr(
      'Esta conta ainda não tem acesso ao Spendle. '
      'Peça a quem te convidou para liberar o seu e-mail.',
    );
  }
  return text;
}

/// `null` no modo demonstração (sem Supabase).
final authServiceProvider = Provider<AuthService?>((ref) => null);

class LoginPage extends StatefulWidget {
  const LoginPage({super.key, required this.auth});

  final AuthService auth;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _message;

  /// Login com Google no computador esperando o navegador.
  LoopbackLogin? _desktopLogin;
  StreamSubscription<AuthState>? _errors;

  @override
  void initState() {
    super.initState();
    // No site e no Android, a volta do Google chega pelo endereço; se o
    // Supabase recusar (conta sem acesso, por exemplo), o erro vem aqui.
    _errors = widget.auth.changes.listen(
      (_) {},
      onError: (Object e) {
        if (mounted) setState(() => _message = loginErrorMessage(e));
      },
    );
  }

  @override
  void dispose() {
    _errors?.cancel();
    _desktopLogin?.cancel();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _google() async {
    if (currentGoogleLoginMode != GoogleLoginMode.loopback) {
      return _run(widget.auth.openGoogleLogin);
    }
    final login = widget.auth.desktopGoogleLogin();
    setState(() => _desktopLogin = login);
    try {
      await _run(login.run);
    } finally {
      if (mounted) setState(() => _desktopLogin = null);
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) setState(() => _message = loginErrorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final email = _email.text.trim();
    final password = _password.text;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SpendleFrame(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Spendle',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: c.text,
                    fontSize: 40,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 40),
                if (currentGoogleLoginMode != GoogleLoginMode.unsupported) ...[
                  if (_desktopLogin == null)
                    PillButton(
                      label: tr('Entrar com Google'),
                      bold: true,
                      onPressed: _busy ? null : _google,
                    )
                  else ...[
                    Text(
                      tr('Termine o login no navegador que abriu.'),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: c.text),
                    ),
                    const SizedBox(height: 12),
                    PillButton(
                      label: tr('Cancelar'),
                      primary: false,
                      onPressed: _desktopLogin!.cancel,
                    ),
                  ],
                  const SizedBox(height: 28),
                  Text(
                    tr('Ou entre com e-mail e senha:'),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: c.text),
                  ),
                  const SizedBox(height: 12),
                ],
                DialogLabel(tr('E-mail:')),
                PillTextField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 16),
                DialogLabel(tr('Senha:')),
                PillTextField(
                  controller: _password,
                  obscureText: true,
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) => _run(
                    () =>
                        widget.auth.signIn(_email.text.trim(), _password.text),
                  ),
                ),
                const SizedBox(height: 28),
                PillButton(
                  label: tr('Entrar'),
                  bold: true,
                  primary:
                      currentGoogleLoginMode == GoogleLoginMode.unsupported,
                  onPressed: _busy || email.isEmpty || password.isEmpty
                      ? null
                      : () => _run(() => widget.auth.signIn(email, password)),
                ),
                if (kIsWeb && AppConfig.siteUrl.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  PillButton(
                    label: tr('Baixar app Android'),
                    primary: false,
                    onPressed: () => launchUrl(Uri.parse(AppConfig.apkUrl)),
                  ),
                ],
                if (_message != null) ...[
                  const SizedBox(height: 16),
                  Text(
                    _message!,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: c.text),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
