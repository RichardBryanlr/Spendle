// Web: o site volta do Google pelo próprio endereço, sem servidor local.

/// Ver `loopback_login_io.dart`.
class LoopbackLogin {
  LoopbackLogin({
    required Future<String> Function(String redirectTo) loginUrl,
    required Future<void> Function(String code) exchange,
    required Future<bool> Function(Uri url) open,
    int port = 0,
    Duration timeout = const Duration(minutes: 5),
  });

  Future<bool> run() => throw UnsupportedError('Só no computador');

  void cancel() {}
}

/// Ver `loopback_login_io.dart`.
class LoopbackLoginError implements Exception {
  const LoopbackLoginError(this.message);

  final String message;

  @override
  String toString() => message;
}
