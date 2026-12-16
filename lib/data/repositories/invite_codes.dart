import 'dart:math';

import '../../core/i18n.dart';

/// Letras e números sem os que se confundem (0, O, 1, I), como no banco.
const inviteCodeAlphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

/// Tamanho dos códigos novos (migração 0013).
const inviteCodeLength = 10;

/// Código como o banco compara: maiúsculo, só letras e números. Assim
/// "abcde-fghjk" e "ABCDEFGHJK" valem o mesmo.
String normalizeInviteCode(String code) =>
    code.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');

/// Código novo para os modos em memória, com o mesmo formato do banco.
String newInviteCode([Random? random]) {
  final r = random ?? Random.secure();
  return List.generate(
    inviteCodeLength,
    (_) => inviteCodeAlphabet[r.nextInt(inviteCodeAlphabet.length)],
  ).join();
}

/// As funções de casa e meta do banco respondem em português. Aqui elas
/// passam pela tradução; o que não estiver na lista aparece como veio.
String serverMessage(String message) => switch (message) {
  'Faça login primeiro' => tr('Faça login primeiro'),
  'Código de convite inválido' => tr('Código de convite inválido'),
  'Muitos códigos errados. Tente de novo daqui a uma hora.' => tr(
    'Muitos códigos errados. Tente de novo daqui a uma hora.',
  ),
  'Só quem criou a casa pode trocar o código.' => tr(
    'Só quem criou a casa pode trocar o código.',
  ),
  'Só quem criou a casa pode remover alguém.' => tr(
    'Só quem criou a casa pode remover alguém.',
  ),
  'Para sair da casa, use "Sair da casa".' => tr(
    'Para sair da casa, use "Sair da casa".',
  ),
  'Só quem criou a meta pode trocar o código.' => tr(
    'Só quem criou a meta pode trocar o código.',
  ),
  'Só quem criou a meta pode remover alguém.' => tr(
    'Só quem criou a meta pode remover alguém.',
  ),
  'Para sair da meta, use "Sair da meta".' => tr(
    'Para sair da meta, use "Sair da meta".',
  ),
  'Item não encontrado' => tr('Item não encontrado'),
  'Só quem lançou pode mudar onde isso fica.' => tr(
    'Só quem lançou pode mudar onde isso fica.',
  ),
  'Itens de empresa não vão para casas.' => tr(
    'Itens de empresa não vão para casas.',
  ),
  'Você não faz parte dessa casa.' => tr('Você não faz parte dessa casa.'),
  _ => message,
};
