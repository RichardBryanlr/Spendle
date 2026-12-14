import 'package:flutter/foundation.dart';

/// Configuração passada na compilação (`--dart-define`).
abstract final class AppConfig {
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

  /// Endereço do site publicado (ex.: https://spendle-app.pages.dev).
  /// É de onde o app Android baixa `version.json` e o APK novo.
  static const siteUrl = String.fromEnvironment('SITE_URL');

  /// Modo demonstração (dados só na memória). Liberado em debug; numa
  /// versão de produção só com `--dart-define=SPENDLE_DEMO=true`, para que
  /// ninguém use o app publicado sem login.
  static const _demoFlag = bool.fromEnvironment('SPENDLE_DEMO');

  static bool get hasBackend => supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;
  static bool get demoAllowed => _demoFlag || !kReleaseMode;

  static String get apkUrl => '$siteUrl/download/spendle.apk';
  static String get versionUrl => '$siteUrl/version.json';
}
