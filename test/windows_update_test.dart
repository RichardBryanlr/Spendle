import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:spendle/features/update/update_checker.dart';
import 'package:spendle/features/update/update_info.dart';
import 'package:spendle/features/update/windows_updater_io.dart';

/// Um .zip como o da Release: pasta Spendle com o executável, a biblioteca
/// do Flutter e a pasta data.
List<int> _appZip({String version = 'nova', Map<String, String>? extra}) {
  final archive = Archive();
  void add(String name, String content) =>
      archive.add(ArchiveFile.bytes(name, utf8.encode(content)));
  add('Spendle/spendle.exe', 'exe $version');
  add('Spendle/flutter_windows.dll', 'dll $version');
  add('Spendle/data/app.so', 'app $version');
  add('Spendle/data/flutter_assets/AssetManifest.bin', 'assets');
  extra?.forEach(add);
  return ZipEncoder().encode(archive);
}

String _sha(List<int> bytes) => crypto.sha256.convert(bytes).toString();

Future<void> _fakeApp(Directory dir, String version) async {
  await Directory('${dir.path}/data').create(recursive: true);
  File('${dir.path}/spendle.exe').writeAsStringSync('exe $version');
  File('${dir.path}/flutter_windows.dll').writeAsStringSync('dll $version');
  File('${dir.path}/data/app.so').writeAsStringSync('app $version');
}

void main() {
  late Directory tmp;
  setUp(() async => tmp = await Directory.systemTemp.createTemp('spendle_win'));
  tearDown(() => tmp.delete(recursive: true));

  final zipUri = Uri.parse(
    'https://github.com/x/y/releases/download/v1-build.70/spendle-windows.zip',
  );

  group('impressão digital do .zip', () {
    test('fica ao lado do .zip, no formato do sha256sum', () {
      expect(
        windowsShaUriFor(zipUri).toString(),
        '${zipUri.toString()}.sha256',
      );
      expect(parseShaFile('${'A' * 64}  spendle-windows.zip\n'), 'a' * 64);
      expect(parseShaFile('${'b' * 64}\n'), 'b' * 64);
      expect(parseShaFile('Not Found'), isNull);
      expect(parseShaFile(''), isNull);
    });
  });

  group('baixar e descompactar', () {
    test('baixa, confere, descompacta e marca como pronta', () async {
      final bytes = _appZip();
      final updates = Directory('${tmp.path}/updates');
      final client = MockClient((req) async => http.Response.bytes(bytes, 200));
      final app = await downloadWindowsUpdate(
        zipUri,
        70,
        sha256: _sha(bytes),
        updates: updates,
        client: client,
      );
      expect(app, endsWith('Spendle'));
      expect(File('$app/spendle.exe').readAsStringSync(), 'exe nova');
      expect(await stagedWindowsApp(70, updates: updates), app);
      expect(await stagedWindowsApp(71, updates: updates), isNull);
      // O .zip some depois de descompactado.
      expect(
        File('${updates.path}/spendle-windows-70.zip').existsSync(),
        false,
      );
    });

    test('.zip diferente do publicado: descartado, nada pronto', () async {
      final bytes = _appZip();
      final updates = Directory('${tmp.path}/updates');
      await expectLater(
        downloadWindowsUpdate(
          zipUri,
          70,
          sha256: 'a' * 64,
          updates: updates,
          client: MockClient((_) async => http.Response.bytes(bytes, 200)),
        ),
        throwsA(isA<ApkChecksumException>()),
      );
      expect(await stagedWindowsApp(70, updates: updates), isNull);
      expect(
        File('${updates.path}/spendle-windows-70.zip').existsSync(),
        false,
      );
    });

    test('.zip sem o executável não fica pronto', () async {
      final archive = Archive()
        ..add(ArchiveFile.bytes('Spendle/leia.txt', utf8.encode('oi')));
      final bytes = ZipEncoder().encode(archive);
      final updates = Directory('${tmp.path}/updates');
      await expectLater(
        downloadWindowsUpdate(
          zipUri,
          70,
          sha256: _sha(bytes),
          updates: updates,
          client: MockClient((_) async => http.Response.bytes(bytes, 200)),
        ),
        throwsA(isA<FormatException>()),
      );
      expect(await stagedWindowsApp(70, updates: updates), isNull);
    });

    test('nomes que sairiam da pasta são recusados', () async {
      expect(safeZipEntryParts('Spendle/data/app.so'), [
        'Spendle',
        'data',
        'app.so',
      ]);
      expect(safeZipEntryParts(r'Spendle\data\app.so'), [
        'Spendle',
        'data',
        'app.so',
      ]);
      expect(safeZipEntryParts('Spendle/'), ['Spendle']);
      expect(safeZipEntryParts('../fora.txt'), isNull);
      expect(safeZipEntryParts('Spendle/../../fora.txt'), isNull);
      expect(safeZipEntryParts('/etc/passwd'), isNull);
      expect(safeZipEntryParts(r'C:\Windows\x.dll'), isNull);

      final zip = File('${tmp.path}/mau.zip')
        ..writeAsBytesSync(_appZip(extra: {'../fora.txt': 'x'}));
      await expectLater(
        extractZipSafely(zip, Directory('${tmp.path}/saida')),
        throwsA(isA<FormatException>()),
      );
      expect(File('${tmp.path}/fora.txt').existsSync(), isFalse);
    });

    test('apaga downloads de outras versões, menos a que fica', () async {
      final updates = Directory('${tmp.path}/updates');
      await Directory('${updates.path}/windows-68').create(recursive: true);
      await Directory('${updates.path}/windows-70').create(recursive: true);
      File('${updates.path}/spendle-windows-69.zip.part').createSync();
      File('${updates.path}/notes.json').writeAsStringSync('{}');
      await deleteOldWindowsUpdates(keepBuild: 70, updates: updates);
      final left = updates
          .listSync()
          .map((e) => e.uri.pathSegments.lastWhere((s) => s.isNotEmpty))
          .toSet();
      expect(left, {'windows-70', 'notes.json'});
    });
  });

  group('trocar a pasta', () {
    late Directory install;
    late Directory staged;
    setUp(() async {
      install = Directory('${tmp.path}/Spendle');
      staged = Directory('${tmp.path}/updates/windows-70/Spendle');
      await _fakeApp(install, 'velha');
      await _fakeApp(staged, 'nova');
    });

    test(
      'a pasta ao lado leva a versão nova e o que a pessoa guardou',
      () async {
        File('${install.path}/minhas notas.txt').writeAsStringSync('meu');
        final next = nextDirFor(install);
        await prepareNextDir(staged, install, next);
        expect(File('${next.path}/spendle.exe').readAsStringSync(), 'exe nova');
        expect(File('${next.path}/data/app.so').readAsStringSync(), 'app nova');
        expect(File('${next.path}/minhas notas.txt').readAsStringSync(), 'meu');
        // A pasta atual não muda antes da troca.
        expect(
          File('${install.path}/spendle.exe').readAsStringSync(),
          'exe velha',
        );
      },
    );

    test(
      'troca: nova no lugar, antiga guardada até a próxima abertura',
      () async {
        final next = nextDirFor(install);
        await prepareNextDir(staged, install, next);
        final result = await swapFolders(install, next, backupDirFor(install));
        expect(result, SwapResult.ok);
        expect(
          File('${install.path}/spendle.exe').readAsStringSync(),
          'exe nova',
        );
        expect(backupDirFor(install).existsSync(), isTrue);
        expect(next.existsSync(), isFalse);

        // A versão nova abre e limpa.
        final updates = Directory('${tmp.path}/updates');
        File('${updates.path}/resultado-troca.json')
            .writeAsStringSync(jsonEncode({'result': 'ok', 'build': 70}));
        expect(
          await finishWindowsUpdate(install: install, updates: updates),
          isNull,
        );
        expect(backupDirFor(install).existsSync(), isFalse);
        expect(
          File('${updates.path}/resultado-troca.json').existsSync(),
          false,
        );
      },
    );

    test('Spendle antigo não fecha: desiste sem mexer em nada', () async {
      final next = nextDirFor(install);
      await prepareNextDir(staged, install, next);
      var tries = 0;
      final result = await swapFolders(
        install,
        next,
        backupDirFor(install),
        wait: const Duration(milliseconds: 50),
        step: const Duration(milliseconds: 10),
        rename: (from, to) async {
          tries++;
          throw FileSystemException('em uso', from.path);
        },
      );
      expect(result, SwapResult.busy);
      expect(tries, greaterThan(1), reason: 'tenta de novo enquanto espera');
      expect(
        File('${install.path}/spendle.exe').readAsStringSync(),
        'exe velha',
      );
    });

    test('espera o Spendle antigo fechar e troca', () async {
      final next = nextDirFor(install);
      await prepareNextDir(staged, install, next);
      var closed = false;
      Future<void>.delayed(
        const Duration(milliseconds: 60),
        () => closed = true,
      );
      final result = await swapFolders(
        install,
        next,
        backupDirFor(install),
        step: const Duration(milliseconds: 10),
        rename: (from, to) async {
          if (from.path == install.path && !closed) {
            throw FileSystemException('em uso', from.path);
          }
          await from.rename(to);
        },
      );
      expect(result, SwapResult.ok);
      expect(
        File('${install.path}/spendle.exe').readAsStringSync(),
        'exe nova',
      );
    });

    test('a nova não entra no lugar: a antiga volta', () async {
      final next = nextDirFor(install);
      await prepareNextDir(staged, install, next);
      final result = await swapFolders(
        install,
        next,
        backupDirFor(install),
        step: const Duration(milliseconds: 1),
        settle: const Duration(milliseconds: 50),
        rename: (from, to) async {
          if (from.path == next.path) {
            throw FileSystemException('antivírus', from.path);
          }
          await from.rename(to);
        },
      );
      expect(result, SwapResult.rolledBack);
      expect(
        File('${install.path}/spendle.exe').readAsStringSync(),
        'exe velha',
      );
    });

    test('o resultado da troca vira o aviso em Ajustes', () async {
      final updates = Directory('${tmp.path}/updates');
      File('${updates.path}/resultado-troca.json')
          .writeAsStringSync(jsonEncode({'result': 'busy', 'build': 70}));
      final msg = await finishWindowsUpdate(install: install, updates: updates);
      expect(msg, contains('outro programa estava usando a pasta'));
      expect(swapResultMessage(SwapResult.ok, backup: 'x'), isNull);
      expect(
        swapResultMessage(SwapResult.broken, backup: r'C:\Spendle.antiga'),
        contains(r'C:\Spendle.antiga'),
      );
    });

    test('nunca apaga a pasta de onde o Spendle está aberto', () async {
      // Troca parada no meio: abriu a versão de antes, da pasta guardada.
      final fromBackup = Directory('${tmp.path}/Spendle.antiga');
      await _fakeApp(fromBackup, 'velha');
      await finishWindowsUpdate(
        install: fromBackup,
        updates: Directory('${tmp.path}/updates'),
      );
      expect(fromBackup.existsSync(), isTrue);
    });

    test('consegue se trocar numa pasta comum', () async {
      final updates = Directory('${tmp.path}/updates');
      expect(
        await windowsReplaceProblem(install: install, updates: updates),
        isNull,
      );
      expect(
        await windowsReplaceProblem(install: staged, updates: updates),
        contains('pasta de atualizações'),
      );
      File('${install.path}/spendle.exe').deleteSync();
      expect(
        await windowsReplaceProblem(install: install, updates: updates),
        contains('spendle.exe'),
      );
    });

    test('argumentos do ajudante', () {
      expect(parseHelperArgs([]), isNull);
      expect(parseHelperArgs(['--outra-coisa']), isNull);
      final job = parseHelperArgs([
        updateHelperFlag,
        r'C:\Apps\Spendle',
        r'C:\Apps\Spendle.nova',
        r'C:\dados\resultado-troca.json',
        '70',
      ])!;
      expect(job.install, r'C:\Apps\Spendle');
      expect(job.build, 70);
      expect(
        parseHelperArgs([updateHelperFlag, 'a', 'b', 'c', 'setenta']),
        isNull,
      );
    });
  });

  group('atualizador no Windows', () {
    final info = UpdateInfo(
      build: 70,
      version: '1.0.0',
      apkUri: Uri.parse(
        'https://github.com/x/y/releases/download/v1-build.70/spendle.apk',
      ),
    );

    UpdateController controller({
      String? problem,
      String? sha,
      String? staged,
      String? Function()? applyError,
      List<String>? applied,
      List<int>? downloads,
      Object? downloadError,
    }) {
      final c = UpdateController.test()
        ..testAsWindows = true
        ..installedBuild = 69
        ..zipPublished = ((_) async => true)
        ..zipSha = ((_) async => sha)
        ..replaceProblem = (() async => problem)
        ..stagedApp = ((_) async => staged)
        ..deleteOldApps = (({keepBuild}) async {})
        ..downloadApp = (zip, build, {required sha256, onProgress}) async {
          downloads?.add(build);
          if (downloadError != null) throw downloadError;
          onProgress?.call(5, 10);
          return '/updates/windows-$build/Spendle';
        }
        ..applyUpdate = (path, build) async {
          applied?.add(path);
          return applyError?.call();
        };
      addTearDown(c.dispose);
      return c;
    }

    test('baixa sozinho e fica pronta para trocar', () async {
      final downloads = <int>[];
      final applied = <String>[];
      final c = controller(
        sha: 'a' * 64,
        downloads: downloads,
        applied: applied,
      );
      await c.windowsFound(info, coldStart: true);
      expect(downloads, [70]);
      expect(c.phase, UpdatePhase.ready);
      expect(c.apkPath, '/updates/windows-70/Spendle');
      expect(applied, isEmpty, reason: 'acabou de baixar: espera o toque');
    });

    test('já baixada ao abrir: troca sozinha, uma vez por versão', () async {
      final applied = <String>[];
      final c = controller(
        staged: '/updates/windows-70/Spendle',
        applied: applied,
        applyError: () => 'em uso',
      );
      await c.windowsFound(info, coldStart: true);
      expect(applied, ['/updates/windows-70/Spendle']);
      expect(c.phase, UpdatePhase.ready, reason: 'falhou: fica o botão');
      expect(c.lastError, 'em uso');
      await c.windowsFound(info, coldStart: true);
      expect(applied, hasLength(1), reason: 'não tenta a cada abertura');

      // O botão continua trocando.
      await c.install();
      expect(applied, hasLength(2));
    });

    test('pasta sem permissão: avisa e oferece o navegador', () async {
      final downloads = <int>[];
      final c = controller(
        sha: 'a' * 64,
        problem: 'O Windows não deixa',
        downloads: downloads,
      );
      await c.windowsFound(info);
      expect(c.phase, UpdatePhase.available);
      expect(c.lastError, 'O Windows não deixa');
      expect(downloads, isEmpty);
    });

    test('.zip sem impressão digital: só o navegador', () async {
      final downloads = <int>[];
      final c = controller(downloads: downloads);
      await c.windowsFound(info);
      expect(c.phase, UpdatePhase.available);
      expect(downloads, isEmpty);
    });

    test('.zip diferente do publicado: não baixa de novo sozinho', () async {
      final downloads = <int>[];
      final c = controller(
        sha: 'a' * 64,
        downloads: downloads,
        downloadError: const ApkChecksumException(),
      );
      await c.windowsFound(info);
      expect(c.phase, UpdatePhase.failed);
      expect(c.lastError, contains('diferente do publicado'));
      await c.windowsFound(info);
      expect(downloads, [70]);
    });

    test('sem versão nova: nada aparece', () async {
      final c = controller(sha: 'a' * 64);
      await c.windowsFound(null);
      expect(c.phase, UpdatePhase.upToDate);
      expect(c.update, isNull);
    });
  });
}
