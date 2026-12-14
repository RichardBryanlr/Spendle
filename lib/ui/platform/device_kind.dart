import 'package:flutter/foundation.dart';

/// Celular ou tablet (Android e iOS), também no navegador do celular: no web o
/// Flutter descobre o sistema pelo navegador. Windows, macOS e Linux contam
/// como computador, no app instalado ou no navegador.
///
/// Usado para o que muda com o jeito de usar (dedo ou mouse), e não com o
/// tamanho da janela: o app do computador abre numa janela estreita, do
/// tamanho de um celular.
bool get isMobileDevice =>
    defaultTargetPlatform == TargetPlatform.android ||
    defaultTargetPlatform == TargetPlatform.iOS;
