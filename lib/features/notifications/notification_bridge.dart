import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Notificação de um app de banco, como o serviço do Android guardou.
class RawNotification {
  const RawNotification({
    required this.package,
    required this.title,
    required this.text,
    required this.postedAt,
  });

  factory RawNotification.fromMap(Map<Object?, Object?> map) => RawNotification(
    package: (map['package'] as String?) ?? '',
    title: (map['title'] as String?) ?? '',
    text: (map['text'] as String?) ?? '',
    postedAt: DateTime.fromMillisecondsSinceEpoch(
      (map['postedAt'] as num?)?.toInt() ?? 0,
    ),
  );

  final String package;
  final String title;
  final String text;
  final DateTime postedAt;
}

/// Ponte com o serviço do Android que recebe as notificações
/// (PurchaseNotificationListener.kt).
///
/// O serviço só guarda notificações dos apps de banco que o Spendle passa em
/// [configure], e só enquanto a leitura estiver ligada aqui no app. Elas
/// ficam num arquivo dentro do app, neste aparelho, até [drain] buscar e
/// apagar. Nada é mandado para a internet.
abstract class NotificationBridge {
  /// Só o app de Android consegue ler notificações de outros apps.
  bool get supported;

  /// O usuário já deu o "Acesso a notificações" ao Spendle no Android.
  Future<bool> hasAccess();

  /// Abre a tela do Android onde se dá (ou tira) o acesso.
  Future<void> openAccessSettings();

  /// Liga ou desliga a leitura e diz de quais apps ler. Desligar também
  /// apaga o que estiver guardado.
  Future<void> configure({
    required bool enabled,
    required List<String> packages,
  });

  /// Devolve as notificações guardadas desde a última vez e as apaga.
  Future<List<RawNotification>> drain();
}

class _UnsupportedBridge implements NotificationBridge {
  const _UnsupportedBridge();

  @override
  bool get supported => false;

  @override
  Future<bool> hasAccess() async => false;

  @override
  Future<void> openAccessSettings() async {}

  @override
  Future<void> configure({
    required bool enabled,
    required List<String> packages,
  }) async {}

  @override
  Future<List<RawNotification>> drain() async => const [];
}

class _AndroidBridge implements NotificationBridge {
  const _AndroidBridge();

  static const _channel = MethodChannel('spendle/notifications');

  @override
  bool get supported => true;

  @override
  Future<bool> hasAccess() async =>
      (await _channel.invokeMethod<bool>('hasAccess')) ?? false;

  @override
  Future<void> openAccessSettings() =>
      _channel.invokeMethod<void>('openAccessSettings');

  @override
  Future<void> configure({
    required bool enabled,
    required List<String> packages,
  }) => _channel.invokeMethod<void>('configure', {
    'enabled': enabled,
    'packages': packages,
  });

  @override
  Future<List<RawNotification>> drain() async {
    final list = await _channel.invokeListMethod<Object?>('drain') ?? const [];
    return [
      for (final item in list)
        if (item is Map) RawNotification.fromMap(item),
    ];
  }
}

/// A ponte deste aparelho, também fora do Riverpod (ao trocar de conta).
NotificationBridge platformNotificationBridge() =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android
    ? const _AndroidBridge()
    : const _UnsupportedBridge();

final notificationBridgeProvider = Provider<NotificationBridge>(
  (ref) => platformNotificationBridge(),
);
