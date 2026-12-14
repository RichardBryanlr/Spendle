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
