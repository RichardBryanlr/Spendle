/// Por que o Android não instalou a versão nova, como o código nativo
/// avisou (UpdateInstaller.kt).
class InstallFailure {
  const InstallFailure(this.message, {this.code});

  /// Mensagem do Android, em inglês (ex.: "INSTALL_FAILED_ABORTED: ...").
  final String message;

  /// PackageInstaller.STATUS_FAILURE_*, quando o Android informou.
  final int? code;

  // Valores de PackageInstaller.STATUS_FAILURE_*.
  static const blocked = 2;
  static const aborted = 3;
  static const invalid = 4;
  static const conflict = 5;
  static const storage = 6;
  static const incompatible = 7;

  /// O arquivo em si não serve (corrompido, assinatura ou versão errada):
  /// vale apagar e baixar de novo. Nos outros casos o mesmo APK é
  /// reaproveitado no próximo toque, sem baixar tudo outra vez.
  bool get badApk =>
      code == invalid || code == conflict || code == incompatible;

  /// O sistema recusou antes de mostrar qualquer tela (MIUI/HyperOS).
  bool get systemRefused =>
      code == aborted && message.toLowerCase().contains('permission denied');

  /// A pessoa fechou ou cancelou a tela de instalação do Android.
  bool get cancelled => code == aborted && !systemRefused;

  @override
  String toString() => message;
}
