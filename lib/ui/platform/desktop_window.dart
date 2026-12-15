/// Controle da janela no desktop (Windows, macOS, Linux).
///
/// A implementação real usa `dart:io` e um canal com o código nativo do
/// Windows, que não existem na web; por isso ela só é importada onde há
/// `dart:io`.
library;

export 'desktop_window_stub.dart' if (dart.library.io) 'desktop_window_io.dart';
