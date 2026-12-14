import 'dart:io' show exit;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

bool get _isDesktop =>
    defaultTargetPlatform == TargetPlatform.windows ||
    defaultTargetPlatform == TargetPlatform.macOS ||
    defaultTargetPlatform == TargetPlatform.linux;

/// O tamanho inicial da janela (480 x 780, como o protótipo) é definido no
/// código nativo de cada plataforma (`windows/runner/main.cpp`,
/// `linux/runner/my_application.cc`).
Future<void> setupDesktopWindow() async {}

/// Botão X do cabeçalho.
void closeDesktopWindow() {
  if (_isDesktop) exit(0);
}

Widget desktopDragArea(Widget child) => child;
