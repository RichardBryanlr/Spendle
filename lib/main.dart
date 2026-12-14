import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'data/repositories/spendle_repository.dart';
import 'features/auth/auth.dart';
import 'state/providers.dart';
import 'ui/platform/desktop_window.dart';

/// Chaves do Supabase, passadas na compilação:
///   flutter run --dart-define-from-file=env.json
/// Sem elas o app abre em "modo demonstração" (dados só em memória).
const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('pt_BR');
  await setupDesktopWindow();

  if (supabaseUrl.isEmpty || supabaseAnonKey.isEmpty) {
    runApp(
      ProviderScope(
        overrides: [repositoryProvider.overrideWithValue(SpendleRepository.memory())],
        child: const SpendleApp(),
      ),
    );
    return;
  }

  await Supabase.initialize(url: supabaseUrl, publishableKey: supabaseAnonKey);
  final client = Supabase.instance.client;
  runApp(
    _AuthGate(
      auth: AuthService(client.auth),
      repository: SpendleRepository.supabase(client),
    ),
  );
}

/// Mostra o login ou o app. A cada troca de usuário cria um ProviderScope
/// novo, para que nenhum dado de uma conta fique na memória da outra.
class _AuthGate extends StatelessWidget {
  const _AuthGate({required this.auth, required this.repository});

  final AuthService auth;
  final SpendleRepository repository;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<AuthState>(
      stream: auth.changes,
      builder: (context, _) {
        final user = auth.session?.user;
        if (user == null) return BareApp(home: LoginPage(auth: auth));
        return ProviderScope(
          key: ValueKey(user.id),
          overrides: [
            repositoryProvider.overrideWithValue(repository),
            userIdProvider.overrideWithValue(user.id),
            authServiceProvider.overrideWithValue(auth),
          ],
          child: const SpendleApp(),
        );
      },
    );
  }
}
