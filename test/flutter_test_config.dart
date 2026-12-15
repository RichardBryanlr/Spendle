import 'dart:async';

import 'package:spendle/features/home/main_screen.dart';

/// Roda antes de cada arquivo de teste.
///
/// O app abre na aba Gastos Avulsos, mas a maioria dos testes da tela inicial
/// é sobre as despesas mensais: eles começam na aba 0. Os testes da aba
/// inicial ([MainScreen.startTab]) trocam isso no próprio teste.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  MainScreen.startTab = 0;
  await testMain();
}
