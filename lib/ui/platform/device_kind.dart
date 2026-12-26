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

/// Aparelhos em que a câmera lê código de barras e QR Code (o leitor usado
/// pelo Spendle funciona no Android, iOS, macOS e no navegador). No app de
/// Windows e de Linux não há câmera para isso: o código é digitado.
bool get hasCameraScanner =>
    kIsWeb ||
    defaultTargetPlatform == TargetPlatform.android ||
    defaultTargetPlatform == TargetPlatform.iOS ||
    defaultTargetPlatform == TargetPlatform.macOS;

/// Aparelhos que leem o texto da etiqueta de preço na foto (o leitor de
/// texto roda no próprio celular, sem internet): só o app de Android e iOS.
bool get hasPriceTagReader =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS);

/// Aparelhos que abrem a nota fiscal no navegador do próprio app (ver
/// receipt_browser.dart): só o app de Android e iOS.
bool get hasReceiptBrowser => hasPriceTagReader;
