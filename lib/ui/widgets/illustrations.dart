import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/spendle_theme.dart';
import '../../core/i18n.dart';

/// Ilustrações do Spendle, desenhadas nas cores do tema escolhido.
///
/// Cada uma é um SVG simples com quatro cores trocadas na hora: `#M` (cor
/// forte do tema), `#S` (fundo suave), `#A` (destaque) e `#W` (claro).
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
}

const _blob =
    '<path fill="#S" d="M80 8c30 0 62 14 66 44s-14 58-50 62-74-6-82-34 '
    '12-62 32-68c12-3 22-4 34-4z"/>';

const _sparkles =
    '<path fill="#A" d="M136 20l3 8 8 3-8 3-3 8-3-8-8-3 8-3zM22 86l2 5 5 2-5 2-2 5-2-5-5-2 5-2z"/>';

const _art = <SpendleArt, String>{
  SpendleArt.emptyCart:
      '$_blob$_sparkles'
      '<path fill="none" stroke="#M" stroke-width="6" stroke-linecap="round" stroke-linejoin="round" d="M34 34h14l12 46h50l10-34H54"/>'
      '<rect x="62" y="22" width="16" height="22" rx="4" fill="#A"/>'
      '<rect x="82" y="28" width="16" height="16" rx="8" fill="#W" stroke="#M" stroke-width="3"/>'
      '<circle cx="66" cy="96" r="7" fill="#M"/><circle cx="104" cy="96" r="7" fill="#M"/>',
  SpendleArt.emptyExpenses:
      '$_blob$_sparkles'
      '<path fill="#W" stroke="#M" stroke-width="4" stroke-linejoin="round" d="M50 18h60v84l-8-6-8 6-8-6-8 6-8-6-8 6-8-6-6 6z"/>'
      '<path stroke="#M" stroke-width="4" stroke-linecap="round" d="M62 38h36M62 52h36M62 66h22"/>'
      '<circle cx="112" cy="84" r="18" fill="#A" stroke="#M" stroke-width="4"/>'
      '<path stroke="#M" stroke-width="4" stroke-linecap="round" d="M112 76v16M106 80h9a4 4 0 010 8h-6"/>',
  SpendleArt.emptyOneOffs:
      '$_blob$_sparkles'
      '<path fill="#W" stroke="#M" stroke-width="4" stroke-linejoin="round" d="M46 44h68l-6 56H52z"/>'
      '<path fill="none" stroke="#M" stroke-width="4" stroke-linecap="round" d="M64 50V38a16 16 0 0132 0v12"/>'
      '<path fill="#A" d="M66 68h28v10H66z"/>',
  SpendleArt.emptyVouchers:
      '$_blob$_sparkles'
      '<path fill="#W" stroke="#M" stroke-width="4" stroke-linejoin="round" d="M32 36h96v14a10 10 0 000 20v14H32V70a10 10 0 000-20z"/>'
      '<path stroke="#M" stroke-width="3" stroke-dasharray="5 5" d="M94 40v40"/>'
      '<circle cx="62" cy="60" r="12" fill="#A"/>'
      '<path stroke="#M" stroke-width="3" stroke-linecap="round" d="M106 52h12M106 62h8"/>',
  SpendleArt.emptyFinancing:
      '$_blob$_sparkles'
      '<path fill="#W" stroke="#M" stroke-width="4" stroke-linejoin="round" d="M40 60l40-34 40 34v42H40z"/>'
      '<rect x="70" y="72" width="20" height="30" rx="3" fill="#A" stroke="#M" stroke-width="3"/>'
      '<circle cx="118" cy="90" r="10" fill="none" stroke="#M" stroke-width="4"/>'
      '<path stroke="#M" stroke-width="4" stroke-linecap="round" d="M128 90h14M136 90v6M142 90v6"/>',
  SpendleArt.houses:
      '$_blob$_sparkles'
      '<path fill="#W" stroke="#M" stroke-width="4" stroke-linejoin="round" d="M28 66l26-22 26 22v34H28z"/>'
      '<path fill="#A" stroke="#M" stroke-width="4" stroke-linejoin="round" d="M80 62l26-22 26 22v38H80z"/>'
      '<path fill="#M" d="M106 66c-6-6-14 0-8 8l8 8 8-8c6-8-2-14-8-8z"/>',
  SpendleArt.welcome:
      '$_blob$_sparkles'
      '<rect x="40" y="30" width="72" height="46" rx="8" fill="#A" stroke="#M" stroke-width="4" transform="rotate(-10 76 53)"/>'
      '<path fill="#W" stroke="#M" stroke-width="4" stroke-linejoin="round" d="M30 56h92a8 8 0 018 8v34a8 8 0 01-8 8H30a8 8 0 01-8-8V64a8 8 0 018-8z"/>'
      '<rect x="98" y="72" width="32" height="18" rx="9" fill="#M"/>'
      '<circle cx="107" cy="81" r="4" fill="#W"/>',
  SpendleArt.cards:
      '$_blob$_sparkles'
      '<rect x="30" y="30" width="84" height="52" rx="9" fill="#A" stroke="#M" stroke-width="4" transform="rotate(-8 72 56)"/>'
      '<rect x="46" y="48" width="84" height="52" rx="9" fill="#M"/>'
      '<rect x="58" y="62" width="16" height="12" rx="3" fill="#A"/>'
      '<path stroke="#W" stroke-width="4" stroke-linecap="round" d="M58 88h34"/>',
  SpendleArt.swipe:
      '$_blob'
      '<rect x="56" y="14" width="48" height="92" rx="10" fill="#W" stroke="#M" stroke-width="4"/>'
      '<path fill="none" stroke="#M" stroke-width="5" stroke-linecap="round" stroke-linejoin="round" d="M34 60h-14l8-8M20 60l8 8M126 60h14l-8-8M140 60l-8 8"/>'
      '<rect x="64" y="30" width="32" height="10" rx="5" fill="#A"/>'
      '<path stroke="#M" stroke-width="3" stroke-linecap="round" d="M66 56h28M66 68h28M66 80h18"/>',
  SpendleArt.longPress:
      '$_blob'
      '<rect x="34" y="26" width="92" height="22" rx="11" fill="#W" stroke="#M" stroke-width="3"/>'
      '<rect x="34" y="56" width="92" height="22" rx="11" fill="#A" stroke="#M" stroke-width="3"/>'
      '<circle cx="112" cy="67" r="6" fill="#M"/>'
      '<circle cx="80" cy="90" r="14" fill="none" stroke="#M" stroke-width="3" opacity=".4"/>'
      '<circle cx="80" cy="90" r="22" fill="none" stroke="#M" stroke-width="3" opacity=".2"/>'
      '<circle cx="80" cy="90" r="7" fill="#M"/>',
  SpendleArt.receipt:
      '$_blob$_sparkles'
      '<rect x="46" y="16" width="68" height="88" rx="6" fill="#W" stroke="#M" stroke-width="4"/>'
      '<rect x="60" y="64" width="26" height="26" rx="3" fill="none" stroke="#M" stroke-width="4"/>'
      '<rect x="68" y="72" width="10" height="10" fill="#M"/>'
      '<path stroke="#M" stroke-width="4" stroke-linecap="round" d="M58 32h44M58 44h30"/>'
      '<path fill="#A" d="M96 66h8v8h-8zM96 80h8v8h-8z"/>',
  SpendleArt.update:
      '$_blob$_sparkles'
      '<rect x="56" y="14" width="48" height="92" rx="10" fill="#W" stroke="#M" stroke-width="4"/>'
      '<circle cx="80" cy="60" r="18" fill="#A"/>'
      '<path fill="none" stroke="#M" stroke-width="5" stroke-linecap="round" stroke-linejoin="round" d="M80 50v18M72 62l8 8 8-8"/>',
};

String _svg(SpendleArt art, SpendleColors c) {
  String hex(Color color) =>
      '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
  final dark = c.brightness == Brightness.dark;
  final soft = Color.alphaBlend(
    c.strong.withValues(alpha: dark ? 0.22 : 0.12),
    dark ? c.area : c.window,
  );
  final accent = c.accentColor ?? (dark ? c.mainButtons : c.mainButtonsHover);
  final body = _art[art]!
      .replaceAll('#M', hex(c.strong))
      .replaceAll('#S', hex(soft))
      .replaceAll('#A', hex(accent == c.strong ? c.mainButtonsHover : accent))
      .replaceAll('#W', hex(dark ? c.window : Colors.white));
  return '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 160 120">$body</svg>';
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
