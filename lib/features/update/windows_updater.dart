/// Atualização do app do Windows (veja windows_updater_io.dart).
///
/// Usa `dart:io`, que não existe na web; por isso a implementação real só é
/// importada onde há `dart:io`.
library;

export 'windows_updater_stub.dart'
    if (dart.library.io) 'windows_updater_io.dart';
