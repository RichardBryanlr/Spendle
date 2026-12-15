import 'dart:convert';

/// Uma versão nova publicada, lida do `version.json` do site.
class UpdateInfo {
  const UpdateInfo({
    required this.build,
    required this.version,
    required this.apkUri,
  });

  /// Número da build (o `versionCode` do Android).
  final int build;

  /// Versão legível, como `1.0.0`. Pode ser vazia.
  final String version;

  /// De onde baixar o APK desta build.
  final Uri apkUri;

  /// Nome do arquivo baixado no celular.
  String get fileName => apkFileName(build);
}

/// Lê o `version.json` e devolve a versão nova, ou `null` se a instalada já
/// for a mais nova (ou se o arquivo não fizer sentido).
///
/// O campo `apk` aponta para o APK exato desta build. Só é aceito se for um
/// endereço https do GitHub; senão vale o link fixo [fallbackApkUrl].
UpdateInfo? parseUpdateInfo(
  String body, {
  required int installedBuild,
  required String fallbackApkUrl,
}) {
  final Object? decoded;
  try {
    decoded = jsonDecode(body);
  } on FormatException {
    return null;
  }
  if (decoded is! Map<String, dynamic>) return null;
  final rawBuild = decoded['build'];
  final build = rawBuild is num ? rawBuild.toInt() : 0;
  if (build <= installedBuild) return null;

  final apk = decoded['apk'];
  final fromJson = apk is String ? Uri.tryParse(apk) : null;
  final Uri? apkUri = fromJson != null && isTrustedApkUri(fromJson)
      ? fromJson
      : Uri.tryParse(fallbackApkUrl);
  if (apkUri == null || !apkUri.hasScheme) return null;

  final version = decoded['version'];
  return UpdateInfo(
    build: build,
    version: version is String ? version : '',
    apkUri: apkUri,
  );
}

/// O APK só é baixado do GitHub, por https.
bool isTrustedApkUri(Uri uri) =>
    uri.scheme == 'https' && uri.host == 'github.com' && uri.port == 443;

String apkFileName(int build) => 'spendle-$build.apk';

/// Número da build no nome de um arquivo baixado, ou `null` se o nome não
/// for de um APK do Spendle.
int? buildFromApkFileName(String name) {
  final match = RegExp(r'^spendle-(\d+)\.apk$').firstMatch(name);
  return match == null ? null : int.tryParse(match.group(1)!);
}

/// Passou tempo bastante desde a última procura? O app procura ao abrir e
/// cada vez que volta para a tela, mas no máximo uma vez a cada [every].
bool shouldCheckAgain(
  DateTime? lastCheck,
  DateTime now, {
  Duration every = const Duration(minutes: 15),
}) => lastCheck == null || now.difference(lastCheck) >= every;

/// Instalar sozinho, sem perguntar? Só quando o app acabou de abrir, o APK
/// da versão nova já estava baixado de antes, o Android já deixou o Spendle
/// instalar atualizações e ainda não houve tentativa automática para essa
/// build (se uma falhar, não fica tentando a cada abertura).
bool shouldAutoInstall({
  required bool coldStart,
  required bool alreadyDownloaded,
  required bool canInstall,
  required int build,
  required int? autoTriedBuild,
}) => coldStart && alreadyDownloaded && canInstall && autoTriedBuild != build;

/// Espera antes da tentativa [attempt] (1, 2, 3...) de baixar de novo.
Duration retryDelay(int attempt) =>
    Duration(seconds: [5, 20, 60, 180][(attempt - 1).clamp(0, 3)]);
