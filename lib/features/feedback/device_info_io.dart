import 'dart:io';

/// Versão do sistema, como "Windows 11 Pro 10.0 (Build 26100)". Não tem
/// nada da pessoa: só ajuda a repetir um erro que acontece num sistema.
String systemVersion() {
  try {
    return Platform.operatingSystemVersion;
  } catch (_) {
    return '';
  }
}
