/// Onde lançar cada gasto: despesa mensal, gasto avulso ou financiamento.
///
/// Alguns gastos confundem (faculdade vai em financiamento ou em despesas
/// mensais?). Pelo nome digitado, o formulário de gasto novo sugere o lugar
/// certo quando ele parece ser outro, com um botão para trocar. É só uma
/// sugestão: a pessoa pode ignorar e salvar onde estava.
///
/// A regra que o app usa:
/// - Financiamento: um valor emprestado com juros e saldo devedor (carro,
///   apartamento, FIES). O Spendle calcula cada parcela e quanto falta.
/// - Despesa mensal: se repete todo mês, mesmo que um dia acabe (aluguel,
///   internet, faculdade, compra parcelada no cartão).
/// - Gasto avulso: acontece uma vez (mercado, lanche, presente).
library;

import '../data/models/models.dart' show normalizeProductName;
import 'i18n.dart';

enum ExpenseKind { monthly, oneOff, financing }

/// Sugestão mostrada embaixo do nome. [goTo] é o lugar que o botão abre;
/// null quando a dica só confirma que o lugar atual está certo.
class KindHint {
  const KindHint(this.text, {this.goTo});

  /// Texto já traduzido.

  final String text;
  final ExpenseKind? goTo;

  @override
  bool operator ==(Object other) =>
      other is KindHint && other.text == text && other.goTo == goTo;

  @override
  int get hashCode => Object.hash(text, goTo);
}

/// Dinheiro emprestado com juros.
const _financing = [
  'financiamento',
  'financiad',
  'emprestimo',
  'consignado',
  'fies',
  'credito estudantil',
  'credito imobiliario',
  'credito pessoal',
  'pravaler',
];

/// Estudo pago por mês: o caso que mais confunde.
const _education = [
  'faculdade',
  'universidade',
  'escola',
  'colegio',
  'curso',
  'pos graduacao',
  'mba',
  'creche',
];

/// Ligado ao estudo, mas pago uma vez só.
const _educationOnce = ['matricula', 'material', 'livro', 'uniforme'];

/// Contas que se repetem todo mês.
const _monthly = [
  'aluguel',
  'condominio',
  'internet',
  'luz',
  'energia',
  'telefone',
  'plano de saude',
  'convenio',
  'academia',
  'mensalidade',
  'assinatura',
  'netflix',
  'spotify',
  'streaming',
  'seguro',
  'iptu',
  'pensao',
  'diarista',
];

/// Uma palavra casa com o começo de qualquer palavra do nome ("financiad"
/// pega "financiado" e "financiada"); com espaço, casa a expressão inteira.
bool _has(String normalized, List<String> words) {
  final tokens = normalized.split(' ');
  final padded = ' $normalized ';
  for (final w in words) {
    if (w.contains(' ')) {
      if (padded.contains(' $w ')) return true;
    } else if (tokens.any((t) => t.startsWith(w))) {
      return true;
    }
  }
  return false;
}

/// Dica para o gasto [name] sendo lançado em [current], já traduzida.
///
/// [financingAvailable] é false nas casas e empresas, que não têm
/// financiamentos.
KindHint? kindHintFor(
  String name,
  ExpenseKind current, {
  bool financingAvailable = true,
}) {
  final n = normalizeProductName(name);
  if (n.isEmpty) return null;
  if (_has(n, _financing)) {
    if (current == ExpenseKind.financing || !financingAvailable) return null;
    return KindHint(
      tr(
        'Empréstimo com juros vai em Financiamentos: lá o Spendle calcula '
        'cada parcela e quanto falta pagar.',
      ),
      goTo: ExpenseKind.financing,
    );
  }
  final education = _has(n, _education) && !_has(n, _educationOnce);
  if (education && current == ExpenseKind.monthly) {
    // O lugar está certo; só tira a dúvida do crédito estudantil.
    return financingAvailable
        ? KindHint(
            tr(
              'Mensalidade fica aqui, em despesas mensais. Se for crédito '
              'estudantil com juros, como o FIES, use Financiamentos.',
            ),
            goTo: ExpenseKind.financing,
          )
        : KindHint(tr('Mensalidade fica aqui, em despesas mensais.'));
  }
  if ((education || _has(n, _monthly)) && current == ExpenseKind.oneOff) {
    return KindHint(
      tr(
        'Se repete todo mês? Lance como despesa mensal para aparecer em '
        'todos os meses.',
      ),
      goTo: ExpenseKind.monthly,
    );
  }
  return null;
}
