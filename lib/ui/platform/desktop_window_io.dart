import 'dart:io' show exit;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

bool get _isDesktop =>
    defaultTargetPlatform == TargetPlatform.windows ||
    defaultTargetPlatform == TargetPlatform.macOS ||
    defaultTargetPlatform == TargetPlatform.linux;

/// No Windows a janela não tem moldura do sistema: o próprio app desenha a
/// barra de cima (com arrastar, minimizar, maximizar e fechar) e, com a
/// janela normal, os cantos arredondados. O código nativo fica em
/// `windows/runner/` e conversa com o app por este canal.
bool get desktopWindowIsFrameless =>
    defaultTargetPlatform == TargetPlatform.windows;

/// Janela maximizada (só no Windows). O código nativo avisa quando muda,
/// pelo próprio botão, pelo duplo clique na barra, pelo Windows + seta ou
/// ao arrastar a janela para o alto da tela.
final ValueNotifier<bool> desktopWindowMaximized = ValueNotifier(false);

/// Raio dos cantos da janela sem moldura. Precisa ser o mesmo de
/// `kWindowRadius` em `windows/runner/win32_window.cpp`. Maximizada, a
/// janela ocupa a tela toda e fica sem cantos.
double get desktopWindowRadius =>
    desktopWindowIsFrameless && !desktopWindowMaximized.value ? 24 : 0;

const windowChannel = MethodChannel('spendle/window');

/// O tamanho inicial da janela (480 x 780, como o protótipo) é definido no
/// código nativo de cada plataforma (`windows/runner/main.cpp`,
/// `linux/runner/my_application.cc`). Aqui o app passa a ouvir o aviso de
/// janela maximizada.
Future<void> setupDesktopWindow() async {
  if (!desktopWindowIsFrameless) return;
  windowChannel.setMethodCallHandler((call) async {
    if (call.method == 'maximizedChanged') {
      desktopWindowMaximized.value = call.arguments == true;
    }
    return null;
  });
  try {
    final max = await windowChannel.invokeMethod<bool>('isMaximized');
    desktopWindowMaximized.value = max ?? false;
  } on MissingPluginException {
    // Executável antigo, sem o canal.
  } on PlatformException {
    // Idem.
  }
}

Future<void> _call(String method) async {
  try {
    await windowChannel.invokeMethod<void>(method);
  } on MissingPluginException {
    // Versão antiga do executável, sem o canal: nada a fazer.
  } on PlatformException {
    // A janela já está fechando.
  }
}

/// Botão X.
void closeDesktopWindow() {
  if (desktopWindowIsFrameless) {
    _call('close');
  } else if (_isDesktop) {
    exit(0);
  }
}

/// Botão de minimizar (só na janela sem moldura do Windows).
void minimizeDesktopWindow() {
  if (desktopWindowIsFrameless) _call('minimize');
}

/// Botão de maximizar e restaurar, e duplo clique na barra de cima.
void toggleMaximizeDesktopWindow() {
  if (desktopWindowIsFrameless) _call('toggleMaximize');
}

/// Área que arrasta a janela quando o mouse a segura (a barra de cima).
/// Dois cliques maximizam ou restauram, como na barra de título do Windows.
Widget desktopDragArea(Widget child) {
  if (!desktopWindowIsFrameless) return child;
  return GestureDetector(
    behavior: HitTestBehavior.opaque,
    onPanStart: (_) => _call('startDrag'),
    onDoubleTap: toggleMaximizeDesktopWindow,
    child: child,
  );
}
