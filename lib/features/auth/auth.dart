import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/spendle_widgets.dart';

/// Login com e-mail e senha no Supabase.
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

  /// Retorna `true` se a conta já está ativa, `false` se precisa confirmar
  /// o e-mail primeiro.
  Future<bool> signUp(String email, String password) async {
    final res = await _auth.signUp(email: email, password: password);
    return res.session != null;
  }

  Future<void> signOut() => _auth.signOut();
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

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await action();
    } on AuthException catch (e) {
      setState(() => _message = e.message);
    } catch (e) {
      setState(() => _message = '$e');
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
                  style: TextStyle(color: c.text, fontSize: 40, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 40),
                const DialogLabel('E-mail:'),
                PillTextField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 16),
                const DialogLabel('Senha:'),
                PillTextField(
                  controller: _password,
                  obscureText: true,
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) => _run(() => widget.auth.signIn(_email.text.trim(), _password.text)),
                ),
                const SizedBox(height: 28),
                PillButton(
                  label: 'Entrar',
                  bold: true,
                  onPressed: _busy || email.isEmpty || password.isEmpty
                      ? null
                      : () => _run(() => widget.auth.signIn(email, password)),
                ),
                const SizedBox(height: 12),
                PillButton(
                  label: 'Criar conta',
                  primary: false,
                  onPressed: _busy || email.isEmpty || password.length < 6
                      ? null
                      : () => _run(() async {
                            final active = await widget.auth.signUp(email, password);
                            if (!active) {
                              setState(() => _message =
                                  'Conta criada. Confirme pelo link enviado ao seu e-mail e depois entre.');
                            }
                          }),
                ),
                if (_message != null) ...[
                  const SizedBox(height: 16),
                  Text(_message!, textAlign: TextAlign.center, style: TextStyle(color: c.text)),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
