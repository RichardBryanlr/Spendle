import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'core/app_config.dart';
import 'data/offline/offline_store.dart';
import 'data/offline/offline_sync.dart';
import 'data/repositories/spendle_repository.dart';
import 'features/auth/auth.dart';
import 'features/auth/google_login.dart';
import 'features/notifications/notification_bridge.dart';
import 'features/notifications/notification_purchases.dart';
import 'features/update/windows_updater.dart';
import 'features/settings/language.dart';
import 'state/providers.dart';
import 'ui/platform/desktop_window.dart';
import 'core/i18n.dart';

Future<void> main(List<String> args) async {
  // Windows: aberto só para trocar a pasta pela versão nova, faz isso e
  // encerra sem abrir a janela (veja windows_updater_io.dart).
  await runUpdateHelperIfAsked(args);
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('pt_BR');
  await initializeDateFormatting('en_US');
  await initializeDateFormatting('es_ES');
  await loadLanguageChoice();
  await setupDesktopWindow();

  if (!AppConfig.hasBackend) {
    // Sem as chaves do Supabase: modo demonstração só em desenvolvimento.
    // Uma versão publicada sem chaves não abre, para não ficar utilizável
    // sem login.
    if (!AppConfig.demoAllowed) {
      runApp(const BareApp(home: _NotConfiguredPage()));
      return;
    }
    runApp(
      ProviderScope(
        overrides: [
          repositoryProvider.overrideWithValue(SpendleRepository.memory()),
        ],
        child: const SpendleApp(),
      ),
    );
    return;
  }

  await Supabase.initialize(
    url: AppConfig.supabaseUrl,
    publishableKey: AppConfig.supabaseAnonKey,
    // Só a volta do login com Google vira sessão (veja google_login.dart).
    authOptions: const FlutterAuthClientOptions(
      detectSessionInUriPredicate: isLoginCallback,
    ),
  );
  final client = Supabase.instance.client;
  runApp(_AuthGate(auth: AuthService(client.auth), client: client));
}

/// Mostra o login ou o app. A cada troca de usuário cria um ProviderScope
/// novo, para que nenhum dado de uma conta fique na memória da outra.
///
/// Cada conta tem a própria cópia offline no aparelho ([HiveOfflineStore]):
/// o app abre com os últimos dados mesmo sem internet. Sair da conta pelo
/// menu apaga essa cópia.
class _AuthGate extends StatefulWidget {
  const _AuthGate({required this.auth, required this.client});

  final AuthService auth;
  final SupabaseClient client;

  @override
  State<_AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<_AuthGate> {
  String? _userId;
  SpendleRepository? _repository;
  OfflineSync? _offline;

  SpendleRepository _repositoryFor(String userId) {
    if (_userId != userId || _repository == null) {
      _forgetPrevious();
      _userId = userId;
      _offline = OfflineSync(store: HiveOfflineStore(userId));
      _repository = SpendleRepository.supabase(
        widget.client,
        offline: _offline,
        userId: userId,
      );
    }
    return _repository!;
  }

  /// A sessão anterior acabou (saiu pelo menu, em outro aparelho, conta
  /// excluída ou outra conta entrou). Apaga o que ela deixou neste aparelho,
  /// para a próxima pessoa não ver. Só a cópia offline com alterações ainda
  /// não enviadas fica, para não perder o que a pessoa lançou sem internet;
  /// sair pelo menu já perguntou e apagou essa também.
  void _forgetPrevious() {
    final oldId = _userId;
    final old = _offline;
    _userId = null;
    _repository = null;
    _offline = null;
    if (oldId == null) return;
    final keepPending = (old?.pendingCount ?? 0) > 0;
    // A conta anterior sai da tela neste mesmo quadro: só depois dele.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      old?.dispose();
      if (!keepPending) await HiveOfflineStore.deleteFor(oldId);
      await NotificationPurchases.forgetDevice(platformNotificationBridge());
    });
  }

  @override
  void dispose() {
    _offline?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final auth = widget.auth;
    return StreamBuilder<AuthState>(
      stream: auth.changes,
      builder: (context, _) {
        final user = auth.session?.user;
        if (user == null) {
          if (_userId != null) _forgetPrevious();
          return BareApp(home: LoginPage(auth: auth));
        }
        return ProviderScope(
          key: ValueKey(user.id),
          overrides: [
            repositoryProvider.overrideWithValue(_repositoryFor(user.id)),
            userIdProvider.overrideWithValue(user.id),
            authServiceProvider.overrideWithValue(auth),
          ],
          child: const SpendleApp(),
        );
      },
    );
  }
}

class _NotConfiguredPage extends StatelessWidget {
  const _NotConfiguredPage();

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(child: Text(tr('Spendle indisponível no momento.'))),
  );
}
