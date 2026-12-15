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
      case 'PGRST301':
      case '401':
        return tr('Sua sessão expirou. Entre de novo para continuar.');
    }
    return tr('O servidor recusou a alteração. Tente de novo.');
  }
  if (e is AuthException) {
    return tr('Sua sessão expirou. Entre de novo para continuar.');
  }
  // SocketException e HttpException são de dart:io, que não existe na web;
  // por isso o tipo é conferido pelo nome.
  final type = e.runtimeType.toString();
  if (e is ClientException ||
      e is TimeoutException ||
      type == 'SocketException' ||
      type == 'HttpException') {
    return tr('Sem conexão com a internet. Tente de novo.');
  }
  // Mensagens que o próprio app escreve (ex.: "Código de convite inválido").
  if (type == '_Exception') {
    final text = e.toString().replaceFirst('Exception: ', '').trim();
    if (text.isNotEmpty) return text;
  }
  return tr('Algo deu errado. Tente de novo.');
}
