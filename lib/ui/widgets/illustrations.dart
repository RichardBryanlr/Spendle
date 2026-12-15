import 'dart:math' as math;

import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/spendle_theme.dart';
import '../../core/i18n.dart';

/// Ilustrações do Spendle, desenhadas nas cores do tema escolhido.
///
/// Cada uma é um SVG simples com três cores trocadas na hora: `#M` (cor
/// forte do tema), `#A` (destaque) e `#W` (claro). Sem círculo nem brilhos
/// atrás: só o desenho.
enum SpendleArt {
  emptyCart,
  emptyExpenses,
  emptyOneOffs,
  emptyVouchers,
  emptyFinancing,
  houses,
  welcome,
  cards,
  swipe,
  longPress,
  receipt,
  update,
  companies,
  goals,
}

const _art = <SpendleArt, String>{
  // 7. Carrinho vazio.
  SpendleArt.emptyCart:
      '<path fill="#W" d="M51 46h69l-10 34H60z"/>'
      '<path fill="none" stroke="#M" stroke-width="6" stroke-linecap="round" stroke-linejoin="round" d="M34 34h14l12 46h50l10-34H54"/>'
      '<circle cx="66" cy="96" r="7" fill="#M"/><circle cx="104" cy="96" r="7" fill="#M"/>',
  // 2. Recibo com moeda.
  SpendleArt.emptyExpenses:
      '<path fill="#W" stroke="#M" stroke-width="4" stroke-linejoin="round" d="M50 18h60v84l-8-6-8 6-8-6-8 6-8-6-8 6-8-6-6 6z"/>'
      '<path stroke="#M" stroke-width="4" stroke-linecap="round" d="M62 38h36M62 52h36M62 66h22"/>'
      '<circle cx="112" cy="84" r="18" fill="#A" stroke="#M" stroke-width="4"/>'
      '<path fill="none" stroke="#M" stroke-width="3.5" stroke-linecap="round" stroke-linejoin="round" d="M117.5 75.5h-8a4.25 4.25 0 0 0 0 8.5h5a4.25 4.25 0 0 1 0 8.5h-8.5M112 71v4.5M112 92.5v4.5"/>',
  // 3. Sacola.
  SpendleArt.emptyOneOffs:
      '<path fill="#W" stroke="#M" stroke-width="4" stroke-linejoin="round" d="M46 44h68l-6 56H52z"/>'
      '<path fill="none" stroke="#M" stroke-width="4" stroke-linecap="round" d="M64 50V38a16 16 0 0132 0v12"/>'
      '<path fill="#A" d="M66 68h28v10H66z"/>',
  // 8. Ticket (vale).
  SpendleArt.emptyVouchers:
      '<path fill="#W" stroke="#M" stroke-width="4" stroke-linejoin="round" d="M32 36h96v14a10 10 0 000 20v14H32V70a10 10 0 000-20z"/>'
      '<path stroke="#M" stroke-width="3" stroke-linecap="round" d="M94 41v5M94 49.25v5M94 57.5v5M94 65.75v5M94 74v5"/>'
      '<circle cx="62" cy="60" r="12" fill="#A"/>',
  // 9. Casa com chave.
  SpendleArt.emptyFinancing:
      '<path fill="#W" stroke="#M" stroke-width="4" stroke-linejoin="round" d="M30 62l38-32 38 32v40H30z"/>'
      '<rect x="58" y="76" width="20" height="26" rx="3" fill="#A" stroke="#M" stroke-width="3"/>'
      '<path fill="none" stroke="#M" stroke-width="5" stroke-linecap="round" stroke-linejoin="round" d="M131 88h17M142 88v8M135 88v6"/>'
      '<circle cx="120" cy="88" r="11" fill="#A" stroke="#M" stroke-width="4"/>'
      '<circle cx="120" cy="88" r="4" fill="#W" stroke="#M" stroke-width="2"/>',
  // 10. Duas casas do mesmo tamanho.
  SpendleArt.houses:
      '<path fill="#W" stroke="#M" stroke-width="4" stroke-linejoin="round" d="M22 66l28-24 28 24v36H22z"/>'
      '<rect x="42" y="80" width="16" height="22" rx="3" fill="#A" stroke="#M" stroke-width="3"/>'
      '<path fill="#M" stroke="#M" stroke-width="4" stroke-linejoin="round" d="M82 66l28-24 28 24v36H82z"/>'
      '<path fill="#W" d="M110 74c-6-6-14 0-8 8l8 8 8-8c6-8-2-14-8-8z"/>',
  // 1. Carteira com cartões.
  SpendleArt.welcome:
      '<rect x="40" y="22" width="64" height="40" rx="6" fill="#A" stroke="#M" stroke-width="4" transform="rotate(-8 72 42)"/>'
      '<rect x="58" y="28" width="60" height="38" rx="6" fill="#M" transform="rotate(6 88 47)"/>'
      '<rect x="26" y="48" width="108" height="58" rx="12" fill="#W" stroke="#M" stroke-width="4"/>'
      '<path fill="#A" stroke="#M" stroke-width="4" stroke-linejoin="round" d="M134 64h-26a10 10 0 0 0 0 20h26z"/>'
      '<circle cx="110" cy="74" r="4" fill="#M"/>',
  // 4. Cartões.
  SpendleArt.cards:
      '<g transform="rotate(-8 72 56)">'
      '<rect x="30" y="30" width="84" height="52" rx="9" fill="#W"/>'
      '<rect x="32" y="40" width="80" height="10" fill="#A"/>'
      '<rect x="30" y="30" width="84" height="52" rx="9" fill="none" stroke="#M" stroke-width="4"/>'
      '</g>'
      '<rect x="46" y="48" width="84" height="52" rx="9" fill="#M"/>'
      '<rect x="58" y="61" width="18" height="13" rx="3" fill="#W"/>'
      '<path stroke="#W" stroke-width="4" stroke-linecap="round" d="M58 88h34M100 88h16"/>',
  // 5. Trocar de mês.
  SpendleArt.swipe:
      '<rect x="56" y="14" width="48" height="92" rx="10" fill="#W" stroke="#M" stroke-width="4"/>'
      '<path fill="none" stroke="#M" stroke-width="5" stroke-linecap="round" stroke-linejoin="round" d="M34 60h-14l8-8M20 60l8 8M126 60h14l-8-8M140 60l-8 8"/>'
      '<rect x="64" y="30" width="32" height="10" rx="5" fill="#A"/>'
      '<path stroke="#M" stroke-width="3" stroke-linecap="round" d="M66 56h28M66 68h28M66 80h18"/>',
  // 6. Segurar uma linha para selecionar: o toque fica em cima da linha.
  SpendleArt.longPress:
      '<rect x="30" y="18" width="100" height="22" rx="11" fill="#W" stroke="#M" stroke-width="3"/>'
      '<rect x="30" y="48" width="100" height="22" rx="11" fill="#A" stroke="#M" stroke-width="3"/>'
      '<rect x="30" y="78" width="100" height="22" rx="11" fill="#W" stroke="#M" stroke-width="3"/>'
      '<circle cx="116" cy="59" r="7" fill="#M"/>'
      '<path fill="none" stroke="#W" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round" d="M112.5 59l2.5 2.5 4.5-5"/>'
      '<circle cx="58" cy="59" r="21" fill="none" stroke="#M" stroke-width="3" opacity=".22"/>'
      '<circle cx="58" cy="59" r="13" fill="none" stroke="#M" stroke-width="3" opacity=".45"/>'
      '<circle cx="58" cy="59" r="7" fill="#M" stroke="#W" stroke-width="2"/>',
  // 11. Nota fiscal com QR Code.
  SpendleArt.receipt:
      '<rect x="46" y="16" width="68" height="88" rx="6" fill="#W" stroke="#M" stroke-width="4"/>'
      '<path stroke="#M" stroke-width="4" stroke-linecap="round" d="M58 30h44M58 42h30"/>'
      '<rect x="61.5" y="57.5" width="9" height="9" rx="1.5" fill="none" stroke="#M" stroke-width="3"/><rect x="64" y="60" width="4" height="4" fill="#M"/><rect x="89.5" y="57.5" width="9" height="9" rx="1.5" fill="none" stroke="#M" stroke-width="3"/><rect x="92" y="60" width="4" height="4" fill="#M"/><rect x="61.5" y="85.5" width="9" height="9" rx="1.5" fill="none" stroke="#M" stroke-width="3"/><rect x="64" y="88" width="4" height="4" fill="#M"/>'
      '<path fill="#M" d="M76 56h4v4h-4zM80 56h4v4h-4zM76 60h4v4h-4zM84 60h4v4h-4zM80 64h4v4h-4zM60 72h4v4h-4zM68 72h4v4h-4zM76 72h4v4h-4zM80 72h4v4h-4zM88 72h4v4h-4zM96 72h4v4h-4zM64 76h4v4h-4zM72 76h4v4h-4zM84 76h4v4h-4zM92 76h4v4h-4zM76 80h4v4h-4zM80 80h4v4h-4zM88 80h4v4h-4zM96 80h4v4h-4zM76 84h4v4h-4zM84 84h4v4h-4zM92 84h4v4h-4zM80 88h4v4h-4zM88 88h4v4h-4zM96 88h4v4h-4zM76 92h4v4h-4zM84 92h4v4h-4zM92 92h4v4h-4zM96 92h4v4h-4z"/>',
  // 13. Prédio com maleta (empresas).
  SpendleArt.companies:
      '<rect x="30" y="22" width="58" height="82" rx="5" fill="#W" stroke="#M" stroke-width="4"/>'
      '<path fill="#A" d="M40 34h12v10H40zM66 34h12v10H66zM40 52h12v10H40zM66 52h12v10H66zM40 70h12v10H40z"/>'
      '<rect x="52" y="86" width="14" height="18" rx="2" fill="#M"/>'
      '<path fill="none" stroke="#M" stroke-width="4.5" stroke-linejoin="round" d="M100 62v-8a5 5 0 0 1 5-5h14a5 5 0 0 1 5 5v8"/>'
      '<rect x="84" y="62" width="56" height="40" rx="8" fill="#M"/>'
      '<path stroke="#W" stroke-width="4" stroke-linecap="round" d="M86 78h52"/>'
      '<rect x="106" y="73" width="12" height="10" rx="3" fill="#A" stroke="#W" stroke-width="2.5"/>',
  // 14. Pote de economias enchendo, com uma moeda caindo (metas).
  SpendleArt.goals:
      '<rect x="56" y="18" width="48" height="12" rx="4" fill="#M"/>'
      '<rect x="46" y="30" width="68" height="76" rx="16" fill="#W" stroke="#M" stroke-width="4"/>'
      '<path fill="#A" d="M50 66h60v24a12 12 0 0 1-12 12H62a12 12 0 0 1-12-12z"/>'
      '<path stroke="#M" stroke-width="3.5" stroke-linecap="round" d="M56 46h10M56 56h6"/>'
      '<path fill="none" stroke="#M" stroke-width="4" stroke-linecap="round" d="M50 66h60"/>'
      '<circle cx="132" cy="40" r="12" fill="#A" stroke="#M" stroke-width="4"/>'
      '<path stroke="#M" stroke-width="3.5" stroke-linecap="round" d="M132 34v12"/>'
      '<circle cx="30" cy="92" r="10" fill="#W" stroke="#M" stroke-width="4"/>'
      '<path stroke="#M" stroke-width="3" stroke-linecap="round" d="M30 87v10"/>',
  // 12. Atualização.
  SpendleArt.update:
      '<rect x="56" y="14" width="48" height="92" rx="10" fill="#W" stroke="#M" stroke-width="4"/>'
      '<circle cx="80" cy="52" r="17" fill="#M"/>'
      '<path fill="none" stroke="#W" stroke-width="4.5" stroke-linecap="round" stroke-linejoin="round" d="M80 43v16M73 53l7 7 7-7"/>'
      '<rect x="66" y="84" width="28" height="6" rx="3" fill="#A"/>'
      '<rect x="66" y="84" width="17" height="6" rx="3" fill="#M"/>',
};

String _svg(SpendleArt art, SpendleColors c) {
  String hex(Color color) =>
      '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
  final dark = c.brightness == Brightness.dark;
  final String body;
  if (dark) {
    // Tema escuro: o "papel" dos desenhos é um tom só um pouco mais claro
    // que o fundo, com um toque da cor do tema. Assim não vira um buraco
    // preto, e os traços fortes (o lima, o branco) aparecem bem sobre ele.
    final paper = Color.alphaBlend(c.strong.withValues(alpha: 0.10), c.area);
    body = _art[art]!
        .replaceAll('#M', hex(c.strong))
        .replaceAll('#A', hex(_darkAccent(c, paper)))
        .replaceAll('#W', hex(paper));
  } else {
    final raw = c.accentColor ?? c.mainButtonsHover;
    final accent = raw == c.strong ? c.mainButtonsHover : raw;
    var art0 = _art[art]!;
    // Um destaque claro (o lima) some no fundo claro: as peças sem traço
    // (barras, etiquetas) ganham um contorno fino num tom mais escuro dele.
    final edge = c.edgeFor(accent);
    if (edge != null) {
      art0 = art0.replaceAllMapped(
        RegExp(r'<(path|rect|circle)\b[^>]*fill="#A"[^>]*/>'),
        (m) => m[0]!.contains('stroke=')
            ? m[0]!
            : m[0]!.replaceFirst(
                'fill="#A"',
                'fill="#A" stroke="${hex(edge)}" stroke-width="1.6" '
                    'stroke-linejoin="round"',
              ),
      );
    }
    body = art0
        .replaceAll('#M', hex(c.strong))
        .replaceAll('#A', hex(accent))
        .replaceAll('#W', hex(Colors.white));
  }
  return '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 160 120">$body</svg>';
}

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

/// Cor de destaque dos desenhos no tema escuro: a primeira cor do tema
/// que se separa tanto do traço (para o que é desenhado por cima dela, como
/// o cifrão da moeda) quanto do papel. Senão, um meio-termo entre o traço e
/// o papel, que fica num tom médio entre os dois.
Color _darkAccent(SpendleColors c, Color paper) {
  for (final color in [c.accentColor, c.mainButtonsHover, c.mainButtons]) {
    if (color == null || color == c.strong) continue;
    if (_contrast(color, c.strong) >= 2.5 && _contrast(color, paper) >= 1.8) {
      return color;
    }
  }
  return Color.lerp(c.strong, paper, 0.55)!;
}

class SpendleIllustration extends StatelessWidget {
  const SpendleIllustration(this.art, {super.key, this.height = 110});

  final SpendleArt art;
  final double height;

  @override
  Widget build(BuildContext context) => SvgPicture.string(
    _svg(art, SpendleColors.of(context)),
    height: height,
    excludeFromSemantics: true,
  );
}

/// Lista vazia com desenho, título e uma dica do que fazer.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.art,
    required this.title,
    this.hint,
  });

  final SpendleArt art;
  final String title;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return LayoutBuilder(
      builder: (context, box) {
        // Em listas baixas o desenho diminui, ou some, para o texto caber.
        final artHeight = (box.maxHeight * 0.38).clamp(0.0, 120.0);
        return SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: box.maxHeight),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 12,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (artHeight >= 48) ...[
                      SpendleIllustration(art, height: artHeight),
                      const SizedBox(height: 12),
                    ],
                    Text(
                      tr(title),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: c.onField,
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                    if (hint != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        hint!,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: c.onField.withValues(alpha: 0.85),
                          fontSize: 12.5,
                          height: 1.45,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
