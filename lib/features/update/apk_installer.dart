/// Baixa e instala a versão nova do app Android.
///
/// Usa `dart:io` e um canal com o código nativo, que não existem na web;
/// por isso a implementação real só é importada onde há `dart:io`.
library;

export 'apk_installer_stub.dart' if (dart.library.io) 'apk_installer_io.dart';
export 'install_failure.dart';
