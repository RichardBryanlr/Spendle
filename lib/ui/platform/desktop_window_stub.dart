import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

const windowChannel = MethodChannel('spendle/window');

bool get desktopWindowIsFrameless => false;

final ValueNotifier<bool> desktopWindowMaximized = ValueNotifier(false);

double get desktopWindowRadius => 0;

Future<void> setupDesktopWindow() async {}

void closeDesktopWindow() {}

void minimizeDesktopWindow() {}

void toggleMaximizeDesktopWindow() {}

Widget desktopDragArea(Widget child) => child;
