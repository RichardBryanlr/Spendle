import 'dart:io' show exit;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

bool get _isDesktop =>
    defaultTargetPlatform == TargetPlatform.windows ||
    defaultTargetPlatform == TargetPlatform.macOS ||
    defaultTargetPlatform == TargetPlatform.linux;

/// No Windows a janela não tem moldura nem barra de título: o próprio app,
/// com os cantos arredondados, é a janela flutuante (como no protótipo).
/// O código nativo fica em `windows/runner/` e conversa com o app por este
/// canal.
bool get desktopWindowIsFrameless =>
    defaultTargetPlatform == TargetPlatform.windows;

/// Raio dos cantos da janela sem moldura. Precisa ser o mesmo de
/// `kWindowRadius` em `windows/runner/win32_window.cpp`.
double get desktopWindowRadius => desktopWindowIsFrameless ? 24 : 0;

const windowChannel = MethodChannel('spendle/window');

/// O tamanho inicial da janela (480 x 780, como o protótipo) é definido no
/// código nativo de cada plataforma (`windows/runner/main.cpp`,
/// `linux/runner/my_application.cc`).
Future<void> setupDesktopWindow() async {}

Future<void> _call(String method) async {
  try {
    await windowChannel.invokeMethod<void>(method);
  } on MissingPluginException {
    // Versão antiga do executável, sem o canal: nada a fazer.
  } on PlatformException {
    // A janela já está fechando.
  }
}

/// Botão X do cabeçalho.
void closeDesktopWindow() {
  if (desktopWindowIsFrameless) {
    _call('close');
  } else if (_isDesktop) {
    exit(0);
  }
}

/// Botão de minimizar do cabeçalho (só na janela sem moldura do Windows).
void minimizeDesktopWindow() {
  if (desktopWindowIsFrameless) _call('minimize');
}

/// Área que arrasta a janela quando o mouse a segura (o cabeçalho).
Widget desktopDragArea(Widget child) {
  if (!desktopWindowIsFrameless) return child;
  return GestureDetector(
    behavior: HitTestBehavior.translucent,
    onPanStart: (_) => _call('startDrag'),
    child: child,
  );
}
