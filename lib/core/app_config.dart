import 'package:flutter/foundation.dart';

/// Configuração passada na compilação (`--dart-define`).
abstract final class AppConfig {
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

  /// Endereço do site publicado (ex.: https://richardbryanlr.github.io/Spendle).
  /// É de onde o app Android lê `version.json`.
  static const siteUrl = String.fromEnvironment('SITE_URL');

  /// Link fixo do APK mais recente (GitHub Releases).
  static const _apkUrl = String.fromEnvironment('APK_URL');

  /// Modo demonstração (dados só na memória). Liberado em debug; numa
  /// versão de produção só com `--dart-define=SPENDLE_DEMO=true`, para que
  /// ninguém use o app publicado sem login.
  static const _demoFlag = bool.fromEnvironment('SPENDLE_DEMO');

  static bool get hasBackend =>
      supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;
  static bool get demoAllowed => _demoFlag || !kReleaseMode;

  static String get apkUrl =>
      _apkUrl.isNotEmpty ? _apkUrl : '$siteUrl/download/spendle.apk';
  static String get versionUrl => '$siteUrl/version.json';
}
