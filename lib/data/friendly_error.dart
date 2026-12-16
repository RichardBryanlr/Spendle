import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' show ClientException;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/i18n.dart';

/// true quando o erro diz que a tabela não existe no servidor (falta rodar
/// um arquivo .sql de supabase/migrations). Qualquer outro erro, como uma
/// queda de internet, não conta: a tabela pode estar lá.
bool isMissingTableError(Object error) {
  if (error is PostgrestException &&
      (error.code == 'PGRST205' || error.code == '42P01')) {
    return true;
  }
  final text = error.toString().toLowerCase();
  return text.contains('could not find the table') ||
      (text.contains('relation') && text.contains('does not exist'));
}

/// Tipos de erro de rede que vêm de pacotes que o app não importa
/// diretamente, ou de dart:io, que não existe na web. Por isso são
/// conferidos pelo nome.
const _connectionTypes = {
  'SocketException',
  'HttpException',
  'HandshakeException',
  'TlsException',
  'OSError',
  'WebSocketException',
  'WebSocketChannelException',
  'RealtimeCloseEvent',
};

/// true quando o erro é falta de internet ou conexão fraca demais: sem
/// rede, servidor que não responde a tempo, conexão em tempo real que caiu
/// ou não conseguiu entrar.
bool isConnectionError(Object error) {
  final e = error;
  if (e is ClientException || e is TimeoutException) return true;
  if (_connectionTypes.contains(e.runtimeType.toString())) return true;
  // A lista em tempo real do Supabase (`.stream()`) avisa assim quando a
  // conexão não entra a tempo (timedOut) ou cai (channelError). Um
  // channelError com uma mensagem do servidor (um `Exception('...')`) é
  // recusa do servidor, não falta de internet.
  if (e is RealtimeSubscribeException) {
    if (e.status == RealtimeSubscribeStatus.timedOut) return true;
    if (e.status == RealtimeSubscribeStatus.channelError) {
      final details = e.details;
      return details == null || isConnectionError(details);
    }
    return false;
  }
  // O login do Supabase embrulha a falha de rede assim, sem código HTTP.
  // Com código (5xx), o servidor respondeu: não é falta de internet.
  if (e is AuthRetryableFetchException) return e.statusCode == null;
  return false;
}

/// Troca um erro técnico (do Supabase, da rede...) por uma frase que a
/// pessoa entende. O texto original vai só para o log.
String friendlyError(Object error) {
  debugPrint('Spendle: $error');
  final e = error;
  if (e is PostgrestException) {
    switch (e.code) {
      // Tabela que ainda não existe no servidor (falta rodar um .sql).
      case 'PGRST205':
      case '42P01':
      // Coluna que ainda não existe (ex.: household_id dos vales, 0009).
      case 'PGRST204':
        return tr('Esta parte do Spendle ainda não foi ativada no servidor.');
      case '42501':
        return tr('O servidor não deixou fazer essa alteração.');
      case '23505':
        return tr('Já existe um item igual a esse.');
      // Regras do banco: o link do apoio precisa começar com "https://"
      // (migração 0012); as outras são de tamanho (migração 0013).
      case '23514':
        if (e.message.contains('card_link')) {
          return tr('O link precisa começar com https://');
        }
        return tr('Esse texto ficou grande demais. Encurte e tente de novo.');
      case 'PGRST301':
      case '401':
        return tr('Sua sessão expirou. Entre de novo para continuar.');
    }
    return tr('O servidor recusou a alteração. Tente de novo.');
  }
  if (isConnectionError(e)) {
    return tr('Sem conexão com a internet. Tente de novo.');
  }
  if (e is AuthRetryableFetchException) {
    // O servidor de login respondeu com erro (5xx): não é a sessão.
    return tr('Algo deu errado. Tente de novo.');
  }
  if (e is AuthException) {
    return tr('Sua sessão expirou. Entre de novo para continuar.');
  }
  final type = e.runtimeType.toString();
  // Mensagens que o próprio app escreve (ex.: "Código de convite inválido").
  if (type == '_Exception') {
    final text = e.toString().replaceFirst('Exception: ', '').trim();
    if (text.isNotEmpty) return text;
  }
  return tr('Algo deu errado. Tente de novo.');
}
