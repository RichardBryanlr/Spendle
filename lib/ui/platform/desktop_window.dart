/// Controle da janela no desktop (Windows, macOS, Linux).
///
/// `window_manager` usa FFI, que não existe na web; por isso a
/// implementação real só é importada onde há `dart:io`.
library;

export 'desktop_window_stub.dart' if (dart.library.io) 'desktop_window_io.dart';
