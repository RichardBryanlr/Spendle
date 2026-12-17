// Web: o site já é sempre a versão mais nova, então nada disto é usado.

import 'install_failure.dart';

Future<String> downloadApk(
  Uri uri,
  String fileName, {
  void Function(int received, int? total)? onProgress,
  String? sha256,
}) => throw UnsupportedError('Só no Android');

Future<String?> downloadedApk(int build, {String? sha256}) async => null;

Future<String?> readUpdaterNotes() async => null;

Future<void> writeUpdaterNotes(String json) async {}

Future<void> deleteOldApks({int? keepBuild}) async {}

Future<void> deleteApk(String path) async {}

Future<bool> canInstallUpdates() async => false;

Future<void> openInstallPermission() async {}

Future<InstallFailure?> installApk(String path) async =>
    const InstallFailure('Só no Android');
