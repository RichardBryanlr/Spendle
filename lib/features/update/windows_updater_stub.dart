// Web: o site já é sempre a versão mais nova, então nada disto é usado.

Future<String?> stagedWindowsApp(int build) async => null;

Future<String> downloadWindowsUpdate(
  Uri zip,
  int build, {
  required String sha256,
  void Function(int received, int? total)? onProgress,
}) => throw UnsupportedError('Só no Windows');

Future<void> deleteOldWindowsUpdates({int? keepBuild}) async {}

Future<String?> windowsReplaceProblem() async => 'Só no Windows';

Future<String?> applyWindowsUpdate(String staged, int build) async =>
    'Só no Windows';

Future<void> runUpdateHelperIfAsked(List<String> args) async {}

Future<String?> finishWindowsUpdate() async => null;
