/// O que os botões (i) do topo e do rodapé da tela inicial mostram: a conta
/// do mês com os valores da pessoa, em poucas linhas.
library;

import 'package:material_ui/material_ui.dart';

import '../../core/i18n.dart';
import '../../core/month_summary.dart';
import '../../core/year_month.dart';
import '../../ui/widgets/info_button.dart';

/// "Livre para gastar": o valor separado para o mês menos os gastos avulsos.
/// [reserveCents] é o que a pessoa separou (pessoal ou da empresa).
Widget freeToSpendInfo(MonthSummary s, int reserveCents) {
  if (reserveCents <= 0) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InfoNote(
          tr(
            'Separe um valor para os gastos do dia a dia no mês, como mercado, '
            'lanche e transporte. Toque no lápis para definir.',
          ),
        ),
        InfoNote(tr('Cada gasto avulso desconta desse valor.')),
      ],
    );
  }
  return Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      InfoMath(
        lines: [
          InfoLine(tr('Separado para o mês'), reserveCents),
          InfoLine(tr('Gastos avulsos'), s.oneOffTotal, minus: true),
        ],
        resultLabel: tr('Livre para gastar'),
        result: reserveCents - s.oneOffTotal,
      ),
      InfoNote(
        tr(
          'Cada gasto avulso desconta daqui. Se passar do valor, fica '
          'vermelho.',
        ),
      ),
    ],
  );
}

/// "Saldo": a renda do mês menos tudo o que saiu.
Widget balanceInfo(MonthSummary s, {bool company = false}) {
  return Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      InfoMath(
        lines: [
          InfoLine(
            company ? tr('Receita do mês') : tr('Renda do mês'),
            s.income,
          ),
          if (s.carryIn > 0)
            InfoLine(
              tr('Sobrou de {0}', [_monthName(s.month.previous)]),
              s.carryIn,
            ),
          if (s.carryIn < 0)
            InfoLine(
              tr('Faltou em {0}', [_monthName(s.month.previous)]),
              -s.carryIn,
              minus: true,
            ),
          if (s.reserveIn > 0)
            InfoLine(tr('Reserva da volta das férias'), s.reserveIn),
          InfoLine(tr('Despesas mensais'), s.expensesTotal, minus: true),
          InfoLine(tr('Gastos avulsos'), s.oneOffTotal, minus: true),
          if (s.financingTotal > 0)
            InfoLine(tr('Financiamentos'), s.financingTotal, minus: true),
          if (s.voucherOverflow > 0)
            InfoLine(
              tr('O que passou dos vales'),
              s.voucherOverflow,
              minus: true,
            ),
          if (s.householdShare > 0)
            InfoLine(tr('Sua parte nas casas'), s.householdShare, minus: true),
          if (s.emergencySaved > 0)
            InfoLine(
              tr('Guardado na reserva de emergência'),
              s.emergencySaved,
              minus: true,
            ),
          if (s.emergencySaved < 0)
            InfoLine(tr('Usado da reserva de emergência'), -s.emergencySaved),
          if (s.goalSaved > 0)
            InfoLine(tr('Guardado nas metas'), s.goalSaved, minus: true),
          if (s.goalSaved < 0) InfoLine(tr('Retirado das metas'), -s.goalSaved),
        ],
        resultLabel: tr('Saldo'),
        result: s.balance,
      ),
      if (s.carryIn != 0)
        InfoNote(
          tr(
            'O Saldo de um mês passa para o mês seguinte, como as férias e o '
            '13º entram no mês em que caem.',
          ),
        ),
      if (s.reserveIn > 0)
        InfoNote(
          tr(
            'A reserva da volta das férias saiu do Saldo do mês em que você '
            'guardou e entra aqui sozinha, sem precisar retirar.',
          ),
        ),
      InfoNote(
        tr(
          'O valor livre para gastar não sai de novo daqui: ele é só um '
          'limite para os avulsos.',
        ),
      ),
    ],
  );
}

/// "dezembro", sem o ano.
String _monthName(YearMonth m) => m.longLabel().split(' ').first;
