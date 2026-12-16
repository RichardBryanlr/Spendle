import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// Conferências simples nos arquivos de publicação, para uma mudança futura
// não desfazer sem querer as proteções.
void main() {
  test('backup do Android desligado', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml')
        .readAsStringSync();
    expect(manifest, contains('android:allowBackup="false"'));
    expect(manifest, contains('@xml/data_extraction_rules'));
    expect(
      File('android/app/src/main/res/xml/data_extraction_rules.xml')
          .existsSync(),
      isTrue,
    );
  });

  test('ações dos workflows presas a um commit', () {
    final uses = RegExp(r'uses:\s*([^\s#]+)');
    for (final f in Directory('.github/workflows').listSync()) {
      if (f is! File || !f.path.endsWith('.yml')) continue;
      for (final m in uses.allMatches(f.readAsStringSync())) {
        final ref = m.group(1)!;
        expect(
          RegExp(r'@[0-9a-f]{40}$').hasMatch(ref),
          isTrue,
          reason: '${f.path}: $ref',
        );
      }
    }
  });

  test('o Publicar grava a impressão digital do APK', () {
    final wf = File('.github/workflows/publicar.yml').readAsStringSync();
    expect(wf, contains('"sha256"'));
    expect(wf, contains('--enforce-lockfile'));
    expect(wf, contains('persist-credentials: false'));
  });
}
