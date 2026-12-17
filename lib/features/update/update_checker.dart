import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_config.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/spendle_widgets.dart';
import 'apk_installer.dart';
import 'update_info.dart';
import 'windows_updater.dart';
import '../../ui/platform/desktop_window.dart';
import '../../ui/platform/device_kind.dart';
import '../../ui/widgets/desktop_title_bar.dart';
import '../../core/i18n.dart';
import '../../data/friendly_error.dart';

/// Navegador do app, para o atualizador abrir os diálogos dele a partir da
/// faixa de aviso (que fica fora das telas).
final updateNavigatorKey = GlobalKey<NavigatorState>();

enum UpdatePhase {
  /// Ainda não procurou, ou não se aplica (web, Mac, Linux).
  idle,
  checking,
  upToDate,
  downloading,

  /// Versão nova baixada inteira (o APK, ou a pasta do Windows), esperando
  /// instalar.
  ready,

  /// Windows: versão nova publicada que o app não consegue trocar sozinho
  /// (pasta sem permissão, .zip sem impressão digital): para baixar pelo
  /// navegador.
  available,
  installing,
  failed,
}

/// Atualizador do app Android e do app do Windows.
///
/// No Windows o caminho é o mesmo (procura, baixa com a faixa no topo,
/// instala sozinho na abertura seguinte), mas a troca é feita pelo próprio
/// Spendle, que troca a pasta dele pela da versão nova e abre de novo (veja
/// windows_updater_io.dart).
///
/// O que mudou em relação à primeira versão (que procurava só ao abrir o
/// app, baixava sem mostrar nada e, se algo falhasse, mandava baixar pelo
/// navegador):
/// - procura ao abrir e também cada vez que o app volta para a tela (no
///   máximo a cada 15 minutos), porque o Android deixa o app aberto em
///   segundo plano por dias;
/// - mostra o download numa faixa no topo, com a porcentagem;
/// - continua um download interrompido em vez de começar do zero, e tenta
///   de novo sozinho quando a internet falha;
/// - se a versão nova já estava baixada, instala assim que o app abre, sem
///   perguntar (uma vez por versão);
/// - guarda o último erro, que aparece em Ajustes > Atualizações.
class UpdateController extends ChangeNotifier {
  UpdateController._();

  static final instance = UpdateController._();

  /// Um atualizador separado do app, para os testes.
  @visibleForTesting
  factory UpdateController.test() => UpdateController._();

  UpdatePhase phase = UpdatePhase.idle;

  /// Nos testes, [install] segue o caminho do Windows.
  @visibleForTesting
  bool testAsWindows = false;

  /// 0 a 1 durante o download (null quando o total não é conhecido).
  double? progress;
  UpdateInfo? update;
  String? apkPath;

  /// Explicação do último problema, em português, para a tela de Ajustes.
  String? lastError;
  DateTime? lastCheck;
  int? installedBuild;

  /// A pessoa fechou a faixa do topo para esta versão.
  bool bannerHidden = false;

  int? _autoTriedBuild;

  /// Build e impressão digital de um APK que veio diferente do publicado
  /// ("build:sha256"). Enquanto o version.json não mudar, o app não baixa
  /// esse mesmo arquivo de novo sozinho (só pelo botão), para não gastar os
  /// dados móveis baixando dezenas de MB a cada volta para o app.
  String? _badApk;
  bool _started = false;
  bool _busy = false;
  int _attempt = 0;
  Timer? _retry;
  AppLifecycleListener? _lifecycle;

  /// O atualizador que baixa e instala sozinho só existe no app Android
  /// publicado.
  static bool get supported =>
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android &&
      AppConfig.siteUrl.isNotEmpty;

  /// App do Windows publicado: baixa e troca a própria pasta pela da versão
  /// nova. Quando não consegue, avisa e abre o download no navegador.
  static bool get windowsApp =>
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.windows &&
      AppConfig.siteUrl.isNotEmpty;

  /// Procura versões novas (Android ou Windows).
  static bool get checks => supported || windowsApp;

  /// Com o app aberto por dias no computador, procura também de hora em
  /// hora, além de cada vez que a janela volta para a frente.
  Timer? _periodic;

  /// Confere se o .zip da versão nova já está na Release. Ele sobe alguns
  /// minutos depois do site, e antes disso o link daria erro.
  @visibleForTesting
  Future<bool> Function(Uri uri) zipPublished = _answersOk;

  static Future<bool> _answersOk(Uri uri) async {
    try {
      final res = await http.head(uri).timeout(const Duration(seconds: 10));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  /// Windows: a impressão digital publicada ao lado do .zip, ou null.
  @visibleForTesting
  Future<String?> Function(Uri zip) zipSha = _fetchZipSha;

  static Future<String?> _fetchZipSha(Uri zip) async {
    try {
      final res = await http
          .get(windowsShaUriFor(zip))
          .timeout(const Duration(seconds: 10));
      return res.statusCode == 200 ? parseShaFile(res.body) : null;
    } catch (_) {
      return null;
    }
  }

  // Passos do Windows, trocáveis nos testes (veja windows_updater_io.dart).
  @visibleForTesting
  Future<String?> Function() replaceProblem = windowsReplaceProblem;
  @visibleForTesting
  Future<String?> Function(int build) stagedApp = stagedWindowsApp;
  @visibleForTesting
  Future<String> Function(
    Uri zip,
    int build, {
    required String sha256,
    void Function(int received, int? total)? onProgress,
  })
  downloadApp = downloadWindowsUpdate;
  @visibleForTesting
  Future<String?> Function(String staged, int build) applyUpdate =
      applyWindowsUpdate;
  @visibleForTesting
  Future<void> Function({int? keepBuild}) deleteOldApps =
      deleteOldWindowsUpdates;

  void hideBanner() => _set(() => bannerHidden = true);

  void _set(VoidCallback change) {
    change();
    notifyListeners();
  }

  /// Chamado quando a tela inicial aparece. Procura já e depois a cada volta
  /// do app para a tela.
  Future<void> start() async {
    if (!checks || _started) return;
    _started = true;
    await _loadNotes();
    // Windows, abrindo depois de uma troca: apaga a pasta antiga e conta se
    // algo deu errado.
    final swapProblem = windowsApp
        ? await finishWindowsUpdate().catchError((_) => null)
        : null;
    _lifecycle = AppLifecycleListener(onResume: () => check());
    if (windowsApp) {
      _periodic = Timer.periodic(const Duration(hours: 1), (_) => check());
    }
    await check(coldStart: true);
    // Depois da procura, que limpa o último erro quando acha a versão.
    if (swapProblem != null && phase != UpdatePhase.upToDate) {
      _set(() => lastError = swapProblem);
      await _saveNotes();
    }
  }

  @override
  void dispose() {
    _lifecycle?.dispose();
    _retry?.cancel();
    _periodic?.cancel();
    super.dispose();
  }

  /// Procura uma versão nova e, se houver, baixa. [manual] = ignora o
  /// intervalo mínimo (botão e novas tentativas). [userAsked] = a pessoa
  /// tocou em "Procurar atualização": tenta de novo até um APK que antes
  /// veio diferente do publicado.
  Future<void> check({
    bool coldStart = false,
    bool manual = false,
    bool userAsked = false,
  }) async {
    if (userAsked) _badApk = null;
    if (!checks || _busy) return;
    if (phase == UpdatePhase.installing) return;
    if (!manual && !shouldCheckAgain(lastCheck, DateTime.now())) return;
    _busy = true;
    try {
      await _check(coldStart: coldStart, manual: manual);
    } finally {
      _busy = false;
    }
  }

  Future<void> _check({required bool coldStart, required bool manual}) async {
    _retry?.cancel();
    if (phase != UpdatePhase.ready &&
        phase != UpdatePhase.downloading &&
        phase != UpdatePhase.available) {
      _set(() => phase = UpdatePhase.checking);
    }
    final UpdateInfo? found;
    try {
      final info = await PackageInfo.fromPlatform();
      installedBuild = int.tryParse(info.buildNumber) ?? 0;
      final res = await http
          .get(
            Uri.parse(
              '${AppConfig.versionUrl}?t=${DateTime.now().millisecondsSinceEpoch}',
            ),
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) {
        throw Exception(tr('o site respondeu {0}', [res.statusCode]));
      }
      found = parseUpdateInfo(
        res.body,
        installedBuild: installedBuild!,
        fallbackApkUrl: AppConfig.apkUrl,
      );
      lastCheck = DateTime.now();
    } catch (e) {
      _fail(
        tr('Não deu para procurar a versão nova ({0}).', [friendlyError(e)]),
        retry: true,
      );
      return;
    }

    if (windowsApp) {
      await windowsFound(found, coldStart: coldStart);
      return;
    }

    if (found == null) {
      _set(() {
        phase = UpdatePhase.upToDate;
        update = null;
        apkPath = null;
        lastError = null;
        _attempt = 0;
      });
      unawaited(deleteOldApks().catchError((_) {}));
      unawaited(_saveNotes());
      return;
    }

    if (update?.build != found.build) bannerHidden = false;
    final alreadyHad = await downloadedApk(found.build, sha256: found.sha256);
    final apkKey = '${found.build}:${found.sha256}';
    if (alreadyHad == null && _badApk == apkKey) {
      _set(() => update = found);
      _fail(_mismatchMessage(found.build));
      return;
    }
    _set(() {
      update = found;
      if (alreadyHad == null) {
        phase = UpdatePhase.downloading;
        progress = 0;
      }
    });

    final String path;
    try {
      await deleteOldApks(keepBuild: found.build);
      path =
          alreadyHad ??
          await downloadApk(
            found.apkUri,
            found.fileName,
            sha256: found.sha256,
            onProgress: _onProgress,
          );
    } on ApkChecksumException {
      _badApk = apkKey;
      _fail(_mismatchMessage(found.build));
      return;
    } catch (e) {
      _fail(
        tr(
          'O download da versão {0} parou ({1}). Continua de onde parou na próxima tentativa.',
          [found.build, e],
        ),
        retry: true,
      );
      return;
    }
    _attempt = 0;
    _set(() {
      apkPath = path;
      phase = UpdatePhase.ready;
      progress = 1;
      lastError = null;
    });
    unawaited(_saveNotes());

    // Já estava baixada de antes e o app acabou de abrir: instala sozinho.
    final canInstall = await canInstallUpdates().catchError((_) => false);
    if (shouldAutoInstall(
      coldStart: coldStart,
      alreadyDownloaded: alreadyHad != null,
      canInstall: canInstall,
      build: found.build,
      autoTriedBuild: _autoTriedBuild,
    )) {
      _autoTriedBuild = found.build;
      await _saveNotes();
      await install();
    }
  }

  /// Windows: com uma versão nova [found] publicada, baixa e deixa pronta
  /// para trocar. Quando o app não consegue se trocar sozinho, ou o .zip não
  /// tem impressão digital, mostra o botão de baixar pelo navegador.
  @visibleForTesting
  Future<void> windowsFound(UpdateInfo? found, {bool coldStart = false}) async {
    final zip = found?.windowsZipUri;
    if (found == null ||
        zip == null ||
        (installedBuild ?? 0) <= 0 ||
        !await zipPublished(zip)) {
      _set(() {
        phase = UpdatePhase.upToDate;
        update = null;
        apkPath = null;
        lastError = null;
        _attempt = 0;
      });
      unawaited(deleteOldApps().catchError((_) {}));
      return;
    }
    if (update?.build != found.build) bannerHidden = false;

    final problem = await replaceProblem().catchError(
      (Object e) => tr('Não deu para conferir a pasta do Spendle ({0}).', [e]),
    );
    if (problem != null) {
      _set(() {
        update = found;
        phase = UpdatePhase.available;
        lastError = problem;
        _attempt = 0;
      });
      return;
    }

    final alreadyHad = await stagedApp(found.build).catchError((_) => null);
    final String path;
    if (alreadyHad != null) {
      path = alreadyHad;
    } else {
      final sha = await zipSha(zip);
      if (sha == null) {
        // Sem como conferir o arquivo: não troca nada sozinho.
        _set(() {
          update = found;
          phase = UpdatePhase.available;
          lastError = null;
          _attempt = 0;
        });
        return;
      }
      final key = '${found.build}:$sha';
      if (_badApk == key) {
        _set(() => update = found);
        _fail(_mismatchMessage(found.build));
        return;
      }
      _set(() {
        update = found;
        phase = UpdatePhase.downloading;
        progress = 0;
      });
      try {
        await deleteOldApps(keepBuild: found.build);
        path = await downloadApp(
          zip,
          found.build,
          sha256: sha,
          onProgress: _onProgress,
        );
      } on ApkChecksumException {
        _badApk = key;
        _fail(_mismatchMessage(found.build));
        return;
      } on FormatException catch (e) {
        _badApk = key;
        _fail(
          tr(
            'O arquivo da versão {0} não abriu ({1}). Toque em Procurar atualização para baixar de novo.',
            [found.build, e.message],
          ),
        );
        return;
      } catch (e) {
        _fail(
          tr(
            'O download da versão {0} parou ({1}). Continua de onde parou na próxima tentativa.',
            [found.build, friendlyError(e)],
          ),
          retry: true,
        );
        return;
      }
    }
    _attempt = 0;
    _set(() {
      update = found;
      apkPath = path;
      phase = UpdatePhase.ready;
      progress = 1;
      lastError = null;
    });
    unawaited(_saveNotes());

    // Já estava baixada de antes e o app acabou de abrir: troca sozinho.
    if (shouldAutoInstall(
      coldStart: coldStart,
      alreadyDownloaded: alreadyHad != null,
      canInstall: true,
      build: found.build,
      autoTriedBuild: _autoTriedBuild,
    )) {
      _autoTriedBuild = found.build;
      await _saveNotes();
      await install();
    }
  }

  void _onProgress(int got, int? total) {
    final p = total == null || total == 0 ? null : got / total;
    // Avisa a tela só quando muda 1 ponto, para não redesenhar a cada
    // pedacinho baixado.
    if (p == null || progress == null || (p - progress!) >= 0.01) {
      _set(() => progress = p);
    }
  }

  String _mismatchMessage(int build) => tr(
    'O arquivo da versão {0} veio diferente do publicado e foi descartado. Toque em Procurar atualização para baixar de novo.',
    [build],
  );

  void _fail(String message, {bool retry = false}) {
    _set(() {
      lastError = message;
      if (phase != UpdatePhase.ready && phase != UpdatePhase.available) {
        phase = UpdatePhase.failed;
      }
    });
    if (checks) unawaited(_saveNotes());
    if (retry && _attempt < 4) {
      _attempt++;
      _retry = Timer(retryDelay(_attempt), () => check(manual: true));
    }
  }

  /// Instala o APK baixado. Na primeira vez o Android pede para liberar o
  /// Spendle a instalar atualizações. No Windows, troca a pasta do app pela
  /// da versão nova: a janela fecha e abre de novo sozinha.
  Future<void> install() async {
    if (windowsApp || testAsWindows) return _installWindows();
    final path = apkPath;
    final context = updateNavigatorKey.currentState?.overlay?.context;
    if (path == null || context == null) return;
    try {
      if (!await canInstallUpdates()) {
        if (!context.mounted) return;
        final allow = await _ask(
          context,
          title: tr('Liberar atualizações'),
          text: tr(
            'Para o Spendle se atualizar sozinho, o Android pede uma permissão uma vez só. Na tela que abrir, ative "Permitir desta fonte" e volte para o app.',
          ),
          okLabel: tr('Abrir ajustes'),
          cancelLabel: tr('Agora não'),
        );
        if (allow != true) return;
        await _openPermissionAndWait();
        if (!await canInstallUpdates()) {
          _fail(tr('A permissão para instalar atualizações não foi liberada.'));
          return;
        }
      }
      _set(() => phase = UpdatePhase.installing);
      final error = await installApk(path);
      if (error == null) {
        // O Android fecha o app para instalar (ou mostra a tela dele).
        _set(() {
          phase = UpdatePhase.ready;
          lastError = null;
        });
        return;
      }
      if (error.badApk) {
        // O arquivo em si não serve: apaga para baixar de novo.
        await deleteApk(path);
        _set(() {
          apkPath = null;
          phase = UpdatePhase.failed;
        });
      } else {
        // O APK está bom: o próximo toque usa o mesmo, sem baixar de novo.
        _set(() => phase = UpdatePhase.ready);
      }
      _fail(installFailureMessage(error));
    } catch (e) {
      _set(() => phase = UpdatePhase.ready);
      _fail(tr('Não deu para instalar ({0}).', [friendlyError(e)]));
    }
  }

  Future<void> _installWindows() async {
    final path = apkPath;
    final build = update?.build;
    if (path == null || build == null) return;
    _set(() => phase = UpdatePhase.installing);
    final error = await applyUpdate(
      path,
      build,
    ).catchError((Object e) => tr('Não deu para instalar ({0}).', [e]));
    // Sem erro, a janela está fechando e o Spendle abre de novo, já na
    // versão nova.
    if (error == null) return;
    _set(() => phase = UpdatePhase.ready);
    _fail(error);
  }

  /// Último recurso: baixar o APK pelo navegador, como antes. No Windows,
  /// é o jeito de atualizar: baixa o .zip da versão nova.
  Future<void> openInBrowser() async {
    final apk = update?.apkUri ?? Uri.tryParse(AppConfig.apkUrl);
    final uri = windowsApp
        ? (update?.windowsZipUri ?? (apk == null ? null : windowsZipFor(apk)))
        : apk;
    if (uri != null) await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> _loadNotes() async {
    try {
      final raw = await readUpdaterNotes();
      if (raw == null) return;
      final map = jsonDecode(raw) as Map<String, dynamic>;
      _autoTriedBuild = (map['autoTriedBuild'] as num?)?.toInt();
      _badApk = map['badApk'] as String?;
      lastError = map['lastError'] as String?;
      final last = map['lastCheck'] as String?;
      lastCheck = last == null ? null : DateTime.tryParse(last);
      // Abrir o app sempre procura, mesmo logo depois da última vez.
      lastCheck = null;
    } catch (_) {}
  }

  Future<void> _saveNotes() => writeUpdaterNotes(
    jsonEncode({
      'autoTriedBuild': _autoTriedBuild,
      'badApk': _badApk,
      'lastError': lastError,
      'lastCheck': lastCheck?.toIso8601String(),
    }),
  );
}

/// Explicação, para a tela de Ajustes, de por que o Android não instalou.
@visibleForTesting
String installFailureMessage(InstallFailure error) {
  if (error.cancelled) {
    return tr(
      'A instalação foi cancelada na tela do Android. Toque em Atualizar agora para tentar de novo.',
    );
  }
  if (error.systemRefused) {
    return tr(
      'Este celular não deixou o Spendle se atualizar sozinho. Toque em Baixar no navegador para instalar pelo instalador do sistema.',
    );
  }
  if (error.code == InstallFailure.storage) {
    return tr(
      'Falta espaço no celular para instalar a versão nova. Libere um pouco de espaço e toque em Atualizar agora.',
    );
  }
  return tr('O Android recusou a instalação: {0}', [error.message]);
}

/// Abre a tela de permissão e espera o usuário voltar para o app.
Future<void> _openPermissionAndWait() async {
  final back = Completer<void>();
  final listener = AppLifecycleListener(
    onResume: () {
      if (!back.isCompleted) back.complete();
    },
  );
  try {
    await openInstallPermission();
    await back.future.timeout(const Duration(minutes: 5));
  } on TimeoutException {
    // Segue e confere a permissão do mesmo jeito.
  } finally {
    listener.dispose();
  }
}

Future<bool?> _ask(
  BuildContext context, {
  required String title,
  required String text,
  required String okLabel,
  required String cancelLabel,
}) => showSpendleDialog<bool>(
  context,
  builder: (ctx) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      DialogLabel(title),
      const SizedBox(height: 8),
      Text(tr(text), textAlign: TextAlign.center),
      const SizedBox(height: 20),
      DialogActions(
        cancelLabel: cancelLabel,
        okLabel: okLabel,
        onOk: () => Navigator.pop(ctx, true),
      ),
    ],
  ),
);

String updateVersionLabel(UpdateInfo u) =>
    u.version.isEmpty ? 'build ${u.build}' : '${u.version} · build ${u.build}';

/// Faixa no topo da tela durante o download e quando a versão nova está
/// pronta. Não bloqueia nada; o X esconde até a próxima versão.
class UpdateBanner extends StatelessWidget {
  const UpdateBanner({super.key, this.controller});

  final UpdateController? controller;

  @override
  Widget build(BuildContext context) {
    final u = controller ?? UpdateController.instance;
    return ListenableBuilder(
      listenable: u,
      builder: (context, _) {
        final show =
            !u.bannerHidden &&
            u.update != null &&
            (u.phase == UpdatePhase.downloading ||
                u.phase == UpdatePhase.ready ||
                u.phase == UpdatePhase.available ||
                u.phase == UpdatePhase.installing);
        // No Windows a faixa fica abaixo da barra de cima da janela, sem
        // cobrir os botões de minimizar e fechar.
        final titleBar = desktopWindowIsFrameless ? desktopTitleBarHeight : 0.0;
        return Align(
          alignment: Alignment.topCenter,
          child: SafeArea(
            minimum: EdgeInsets.only(top: titleBar),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 250),
              transitionBuilder: (child, anim) => SizeTransition(
                sizeFactor: anim,
                alignment: Alignment.topCenter,
                child: FadeTransition(opacity: anim, child: child),
              ),
              child: show
                  ? _BannerBody(key: ValueKey(u.phase), controller: u)
                  : const SizedBox(width: double.infinity),
            ),
          ),
        );
      },
    );
  }
}

class _BannerBody extends StatelessWidget {
  const _BannerBody({super.key, required this.controller});

  final UpdateController controller;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final u = controller;
    final ready = u.phase == UpdatePhase.ready;
    final available = u.phase == UpdatePhase.available;
    final installing = u.phase == UpdatePhase.installing;
    final percent = u.progress == null
        ? ''
        : ' ${(u.progress! * 100).round()}%';
    final body = Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
      child: Material(
        color: c.mainButtons,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: c.edgeSide(c.mainButtons),
        ),
        elevation: 6,
        shadowColor: c.mainButtons.withValues(alpha: 0.5),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 6, 8),
          child: Row(
            children: [
              SizedBox(
                width: 22,
                height: 22,
                child: ready || available
                    ? Icon(Icons.system_update, color: c.icons1, size: 20)
                    : CircularProgressIndicator(
                        value: installing ? null : u.progress,
                        strokeWidth: 2.5,
                        color: c.icons1,
                        backgroundColor: c.icons1.withValues(alpha: 0.25),
                      ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  installing
                      ? tr('Atualizando o Spendle…')
                      : available
                      ? tr('Saiu uma versão nova do Spendle')
                      : ready
                      ? tr('Versão nova pronta')
                      : tr('Baixando a versão nova{0}', [percent]),
                  maxLines: 2,
                  style: TextStyle(
                    color: c.icons1,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (ready || available)
                TextButton(
                  onPressed: available ? u.openInBrowser : u.install,
                  style: TextButton.styleFrom(
                    backgroundColor: c.icons1,
                    foregroundColor: c.mainButtons,
                    shape: const StadiumBorder(),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    minimumSize: const Size(0, 36),
                  ),
                  child: Text(
                    available ? tr('Baixar') : tr('Atualizar'),
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              IconButton(
                tooltip: tr('Esconder'),
                onPressed: u.hideBanner,
                icon: Icon(Icons.close, color: c.icons1, size: 18),
              ),
            ],
          ),
        ),
      ),
    );
    // No computador a faixa não atravessa a janela inteira.
    return isMobileDevice
        ? body
        : ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: body,
          );
  }
}

/// Bloco "Atualizações" da tela de Ajustes: versão, estado e o botão de
/// procurar agora. Mostra o último erro, para saber o que deu errado.
class UpdateSettingsCard extends StatelessWidget {
  const UpdateSettingsCard({super.key, required this.version});

  final String? version;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final u = UpdateController.instance;
    return ListenableBuilder(
      listenable: u,
      builder: (context, _) {
        final status = switch (u.phase) {
          UpdatePhase.idle => tr('O Spendle procura versões novas sozinho.'),
          UpdatePhase.checking => tr('Procurando versão nova…'),
          UpdatePhase.upToDate => tr('Você está na versão mais nova.'),
          UpdatePhase.downloading => tr('Baixando {0}{1}', [
            updateVersionLabel(u.update!),
            u.progress == null ? '' : ' (${(u.progress! * 100).round()}%)',
          ]),
          UpdatePhase.ready => tr('Versão {0} pronta para instalar.', [
            updateVersionLabel(u.update!),
          ]),
          UpdatePhase.available => tr('Saiu a versão {0}.', [
            updateVersionLabel(u.update!),
          ]),
          UpdatePhase.installing => tr('Instalando…'),
          UpdatePhase.failed => tr('Não deu certo da última vez.'),
        };
        return Container(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          decoration: BoxDecoration(
            color: c.fieldFill,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: c.fieldBorder, width: 1.2),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.system_update_alt, color: c.strong, size: 20),
                  const SizedBox(width: 8),
                  Text(
                    tr('Atualizações'),
                    style: TextStyle(
                      color: c.strong,
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (version != null)
                Text(
                  version!,
                  style: TextStyle(color: c.onField, fontSize: 13),
                ),
              const SizedBox(height: 4),
              Text(
                tr(status),
                style: TextStyle(color: c.onField, fontSize: 13),
              ),
              if (u.lastError != null && u.phase != UpdatePhase.upToDate) ...[
                const SizedBox(height: 6),
                Text(
                  u.lastError!,
                  style: TextStyle(
                    color: c.onField.withValues(alpha: 0.75),
                    fontSize: 11,
                  ),
                ),
              ],
              if (u.phase == UpdatePhase.ready &&
                  UpdateController.windowsApp) ...[
                const SizedBox(height: 6),
                Text(
                  tr(
                    'Ao atualizar, o Spendle fecha e abre de novo sozinho, já na versão nova. Seus dados continuam como estão.',
                  ),
                  style: TextStyle(
                    color: c.onField.withValues(alpha: 0.75),
                    fontSize: 11,
                  ),
                ),
              ],
              if (u.phase == UpdatePhase.available) ...[
                const SizedBox(height: 6),
                Text(
                  tr(
                    'Depois de baixar, feche o Spendle, descompacte o arquivo e troque a pasta antiga pela nova. Seus dados continuam na conta.',
                  ),
                  style: TextStyle(
                    color: c.onField.withValues(alpha: 0.75),
                    fontSize: 11,
                  ),
                ),
              ],
              if (UpdateController.checks ||
                  u.phase == UpdatePhase.available) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: PillButton(
                        label: u.phase == UpdatePhase.ready
                            ? tr('Atualizar agora')
                            : u.phase == UpdatePhase.available
                            ? tr('Baixar a versão nova')
                            : tr('Procurar atualização'),
                        icon: SpendleIcons.rightArrow,
                        onPressed: u.phase == UpdatePhase.ready
                            ? u.install
                            : u.phase == UpdatePhase.available
                            ? u.openInBrowser
                            : () => u.check(manual: true, userAsked: true),
                      ),
                    ),
                    if (u.phase == UpdatePhase.failed ||
                        (u.phase == UpdatePhase.ready &&
                            u.lastError != null)) ...[
                      const SizedBox(width: 10),
                      Expanded(
                        child: PillButton(
                          label: tr('Baixar no navegador'),
                          primary: false,
                          onPressed: u.openInBrowser,
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
