/// Botão (i) pequeno ao lado de um rótulo: abre uma explicação curta, em vez
/// de deixar um texto longo fixo na tela. As explicações das contas mostram
/// a conta do mês com os valores da própria pessoa ([InfoMath]).
library;

import 'package:material_ui/material_ui.dart';

import '../../core/i18n.dart';
import '../../core/money.dart';
import '../theme/spendle_theme.dart';
import 'spendle_widgets.dart';

/// O (i). [title] e os textos dentro de [builder] vão em português e passam
/// por [tr] aqui ou em quem monta o conteúdo.
class InfoButton extends StatelessWidget {
  const InfoButton({
    super.key,
    required this.title,
    required this.builder,
    this.size = 16,
    this.color,
  });

  final String title;
  final WidgetBuilder builder;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return Semantics(
      button: true,
      label: tr('Como funciona: {0}', [tr(title)]),
      excludeSemantics: true,
      child: InkResponse(
        onTap: () => showInfoSheet(context, title: title, builder: builder),
        radius: 20,
        // Área de toque maior que o ícone, sem empurrar o rótulo.
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: _InfoGlyph(
            size: size,
            color: color ?? c.text.withValues(alpha: 0.7),
          ),
        ),
      ),
    );
  }
}

/// Um "i" num círculo, desenhado aqui para não depender da fonte de ícones.
class _InfoGlyph extends StatelessWidget {
  const _InfoGlyph({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      border: Border.all(color: color, width: size / 11),
    ),
    child: Text(
      'i',
      textScaler: TextScaler.noScaling,
      style: TextStyle(
        color: color,
        fontSize: size * 0.62,
        height: 1,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}

/// Abre a explicação (painel no celular, diálogo no computador).
Future<void> showInfoSheet(
  BuildContext context, {
  required String title,
  required WidgetBuilder builder,
}) => showSpendleDialog<void>(
  context,
  builder: (ctx) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        tr(title),
        textAlign: TextAlign.center,
        style: TextStyle(
          color: SpendleColors.of(ctx).text,
          fontSize: 18,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 14),
      builder(ctx),
      const SizedBox(height: 18),
      PillButton(
        label: tr('Entendi'),
        onPressed: () => Navigator.of(ctx).pop(),
      ),
    ],
  ),
);

/// Uma linha da conta: "− Gastos avulsos   R$ 80,00".
class InfoLine {
  const InfoLine(this.label, this.cents, {this.minus = false});

  /// Texto já traduzido.
  final String label;
  final int cents;

  /// Linha que diminui o total (aparece com "−").
  final bool minus;
}

/// A conta do mês em linhas, com o resultado embaixo de um traço.
class InfoMath extends StatelessWidget {
  const InfoMath({
    super.key,
    required this.lines,
    required this.resultLabel,
    required this.result,
  });

  final List<InfoLine> lines;
  final String resultLabel;
  final int result;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    Widget row(String sign, String label, int cents, {bool bold = false}) {
      final style = TextStyle(
        color: bold && cents < 0 ? SpendleColors.danger : c.onField,
        fontSize: bold ? 15 : 14,
        fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
      );
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          children: [
            SizedBox(width: 18, child: Text(sign, style: style)),
            Expanded(child: Text(label, style: style)),
            const SizedBox(width: 8),
            Text(formatCents(cents), style: style),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: BoxDecoration(
        color: c.fieldFill,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: c.fieldBorder, width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, l) in lines.indexed)
            row(i == 0 ? '' : (l.minus ? '−' : '+'), l.label, l.cents),
          Divider(color: c.fieldBorder, height: 12, thickness: 1.2),
          row('=', resultLabel, result, bold: true),
        ],
      ),
    );
  }
}

/// Uma ou duas frases curtas embaixo da conta.
class InfoNote extends StatelessWidget {
  const InfoNote(this.text, {super.key});

  /// Texto já traduzido.
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: TextStyle(
        color: SpendleColors.of(context).text.withValues(alpha: 0.8),
        fontSize: 13.5,
        height: 1.4,
      ),
    ),
  );
}
