/// Login com Google no computador: um servidor só no próprio computador
/// recebe a volta do navegador. Usa `dart:io`, que não existe na web.
library;

export 'loopback_login_stub.dart' if (dart.library.io) 'loopback_login_io.dart';
