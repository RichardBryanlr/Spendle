// Web: o site já é sempre a versão mais nova, então nada disto é usado.

Future<String> downloadApk(Uri uri, String fileName) =>
    throw UnsupportedError('Só no Android');

Future<void> deleteOldApks({int? keepBuild}) async {}

Future<void> deleteApk(String path) async {}

Future<bool> canInstallUpdates() async => false;

Future<void> openInstallPermission() async {}

Future<String?> installApk(String path) async => 'Só no Android';
