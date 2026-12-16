/// Nome do sistema para o e-mail de sugestão. Usa `dart:io`, que não existe
/// na web; por isso a implementação real só é importada onde há `dart:io`.
library;

export 'device_info_stub.dart' if (dart.library.io) 'device_info_io.dart';
