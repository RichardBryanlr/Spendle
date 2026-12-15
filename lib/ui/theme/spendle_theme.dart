import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

/// Paleta de um tema, com os mesmos campos do dicionário `THEMES` do
/// protótipo (backlog "Spendle0/new backlog").
@immutable
class SpendleColors extends ThemeExtension<SpendleColors> {
  const SpendleColors({
    required this.id,
    required this.label,
    required this.mainButtons,
    required this.mainButtonsHover,
    required this.window,
    required this.monthArrowHover,
    required this.text,
    required this.icons1,
    required this.icons2,
    required this.salaryBg,
    required this.salaryText,
    required this.area,
    required this.reserveText,
    required this.text2,
    required this.secondaryButtonBg,
    required this.secondaryButtonText,
    required this.brightness,
    this.accentColor,
    this.onAccentColor,
    this.frameColor,
  });

  final String id;
  final String label;

  /// Botões redondos, pílulas de Fatura/Saldo, aba selecionada.
  final Color mainButtons;
  final Color mainButtonsHover;

  /// Fundo da janela e das linhas.
  final Color window;
  final Color monthArrowHover;

  /// Texto principal (nomes, valores, títulos).
  final Color text;

  /// Ícones sobre os botões principais.
  final Color icons1;

  /// Ícones sobre a janela (lixeira, engrenagem da linha, setas).
  final Color icons2;
  final Color salaryBg;
  final Color salaryText;

  /// Área cinza das listas, aba não selecionada, campos.
  final Color area;
  final Color reserveText;
  final Color text2;
  final Color secondaryButtonBg;
  final Color secondaryButtonText;
  final Brightness brightness;

  /// Cor de destaque (pílula de Saldo). Sem ela, usa a cor do salário.
  final Color? accentColor;
  final Color? onAccentColor;

  /// Fundo em volta da janela no desktop/web.
  final Color? frameColor;

  Color get accent => accentColor ?? salaryBg;
  Color get onAccent => onAccentColor ?? salaryText;
  Color get frame =>
      frameColor ??
      (brightness == Brightness.dark
          ? const Color(0xFF0A0A0A)
          : const Color(0xFFEDE7F6));

  /// Rótulos dos campos ("Nome", "Valor"): a cor principal do tema, que se
  /// destaca do texto. Nos temas escuros o cinza dos botões some no fundo,
  /// então vale a cor de destaque (ou o texto).
  Color get labelColor =>
      brightness == Brightness.dark ? (accentColor ?? text) : mainButtons;

  /// Cor forte do tema que aparece sobre o fundo claro da janela. Nos temas
  /// com botões claros (lima) é o texto escuro; nos escuros, o destaque.
  Color get strong {
    if (brightness == Brightness.dark) return accentColor ?? text;
    return mainButtons.computeLuminance() > 0.4 ? text : mainButtons;
  }

  /// Fundo das pílulas e campos secundários (Reserva Livre, No carrinho,
  /// Cancelar, campos de texto). Antes era o cinza da área, que some no
  /// vidro: agora leva um pouco da cor do tema, para se destacar do fundo.
  Color get fieldFill => Color.alphaBlend(
    strong.withValues(alpha: brightness == Brightness.dark ? 0.16 : 0.10),
    brightness == Brightness.dark ? Color.alphaBlend(area, window) : window,
  );

  /// Borda dessas pílulas: fina, na cor forte do tema.
  Color get fieldBorder =>
      strong.withValues(alpha: brightness == Brightness.dark ? 0.55 : 0.45);

  /// Contraste entre duas cores, de 1 (iguais) a 21 (preto e branco).
  static double contrastOf(Color a, Color b) {
    final la = a.computeLuminance();
    final lb = b.computeLuminance();
    return ((la > lb ? la : lb) + 0.05) / ((la > lb ? lb : la) + 0.05);
  }

  /// Um tom mais escuro de [fill], para a borda de algo pintado nela.
  static Color edgeTone(Color fill, {double by = 0.18}) {
    final hsl = HSLColor.fromColor(fill);
    return hsl.withLightness((hsl.lightness - by).clamp(0.0, 1.0)).toColor();
  }

  /// Borda de algo pintado em [fill] quando essa cor quase some no fundo
  /// claro do tema (o lima, por exemplo): um tom mais escuro da própria
  /// cor. Nula quando a cor já se destaca do fundo.
  Color? edgeFor(Color fill) {
    if (brightness == Brightness.dark) return null;
    if (contrastOf(fill, window) >= 1.8) return null;
    return edgeTone(fill);
  }

  /// [edgeFor] pronta para um [Border] ou um [ShapeBorder].
  BorderSide edgeSide(Color fill, {double width = 1.2}) {
    final color = edgeFor(fill);
    return color == null
        ? BorderSide.none
        : BorderSide(color: color, width: width);
  }

  Border? edgeBorder(Color fill, {double width = 1.2}) {
    final color = edgeFor(fill);
    return color == null ? null : Border.all(color: color, width: width);
  }

  /// Texto sobre [fieldFill]: a cor de texto do tema, escurecida (ou
  /// clareada, nos temas escuros) só o necessário para ler bem, com
  /// contraste de pelo menos 4,5:1. No Sakura, por exemplo, o rosa vira um
  /// rosa mais fechado.
  Color get onField => readableOn(text, fieldFill);

  /// [fg] ajustado até ter contraste [min] sobre [bg], mantendo o tom.
  static Color readableOn(Color fg, Color bg, {double min = 4.5}) {
    double contrast(Color a) {
      final la = a.computeLuminance();
      final lb = bg.computeLuminance();
      return ((la > lb ? la : lb) + 0.05) / ((la > lb ? lb : la) + 0.05);
    }

    if (contrast(fg) >= min) return fg;
    final darken = bg.computeLuminance() > 0.4;
    var hsl = HSLColor.fromColor(fg);
    for (var i = 0; i < 25 && contrast(hsl.toColor()) < min; i++) {
      final l = (hsl.lightness + (darken ? -0.04 : 0.04)).clamp(0.0, 1.0);
      hsl = hsl.withLightness(l);
    }
    return hsl.toColor();
  }

  /// Texto de meses passados (só leitura).
  Color get muted => const Color(0xFF858585);
  static const danger = Color(0xFFFF0048);
  static const warning = Color(0xFFFFBF00);
  static const ok = Color(0xFF33CD57);

  /// Fundo da pílula de valor negativo: um rosa firme, que não some nos
  /// temas claros (o rosa quase branco de antes parecia apagado).
  static const dangerBg = Color(0xFFFFB3C2);

  /// Texto de valor negativo sobre [dangerBg]: vermelho escuro, com
  /// contraste de quase 6:1 (o vermelho puro dava 3:1 e cansava a vista).
  static const dangerText = Color(0xFF8A0022);
  static const okButtonDisabled = Color(0xFF656565);

  static const all = <SpendleColors>[
    SpendleColors(
      id: 'musgo_lima',
      label: 'Musgo e lima',
      mainButtons: Color(0xFF4A6B32),
      mainButtonsHover: Color(0xFF5C8040),
      window: Color(0xFFF3F6EC),
      monthArrowHover: Color(0xFFE2EAD5),
      text: Color(0xFF2E4420),
      icons1: Color(0xFFC6F432),
      icons2: Color(0xFF4A6B32),
      salaryBg: Color(0xFF4A6B32),
      salaryText: Color(0xFFC6F432),
      area: Color(0xFFE2EAD5),
      reserveText: Color(0xFF2E4420),
      text2: Color(0xFF2E4420),
      secondaryButtonBg: Color(0xFFE2EAD5),
      secondaryButtonText: Color(0xFF2E4420),
      brightness: Brightness.light,
      accentColor: Color(0xFFC6F432),
      onAccentColor: Color(0xFF2E4420),
      frameColor: Color(0xFFD9E3C9),
    ),
    SpendleColors(
      id: 'default',
      label: 'Roxo',
      mainButtons: Color(0xFF6200EE),
      mainButtonsHover: Color(0xFF9147FF),
      window: Color(0xFFFFFFFF),
      monthArrowHover: Color(0xFFE9E9E9),
      text: Color(0xFF6200EE),
      icons1: Color(0xFFFFFFFF),
      icons2: Color(0xFF6200EE),
      salaryBg: Color(0xFF6200EE),
      salaryText: Color(0xFFFFFFFF),
      area: Color(0xFFDBDBDB),
      reserveText: Color(0xFF6200EE),
      text2: Color(0xFF6200EE),
      secondaryButtonBg: Color(0xFF6200EE),
      secondaryButtonText: Color(0xFFFFFFFF),
      brightness: Brightness.light,
    ),
    SpendleColors(
      id: 'darkmode',
      label: 'Dark mode',
      mainButtons: Color(0xFF454545),
      mainButtonsHover: Color(0xFF353535),
      window: Color(0xFF151515),
      monthArrowHover: Color(0xFF3E3D32),
      text: Color(0xFFFFFFFF),
      icons1: Color(0xFFFFFFFF),
      icons2: Color(0xFFFFFFFF),
      salaryBg: Color(0xFF454545),
      salaryText: Color(0xFFFFFFFF),
      area: Color(0xFF353535),
      reserveText: Color(0xFFFFFFFF),
      text2: Color(0xFFFFFFFF),
      secondaryButtonBg: Color(0xFF454545),
      secondaryButtonText: Color(0xFFFFFFFF),
      brightness: Brightness.dark,
    ),
    SpendleColors(
      id: 'darkspendle',
      label: 'Roxo escuro',
      mainButtons: Color(0xFF6200EE),
      mainButtonsHover: Color(0xFF9147FF),
      window: Color(0xFF151515),
      monthArrowHover: Color(0xFF3E3D32),
      text: Color(0xFFFFFFFF),
      icons1: Color(0xFFFFFFFF),
      icons2: Color(0xFFFFFFFF),
      salaryBg: Color(0xFF6200EE),
      salaryText: Color(0xFFFFFFFF),
      area: Color(0xFF353535),
      reserveText: Color(0xFFFFFFFF),
      text2: Color(0xFFFFFFFF),
      secondaryButtonBg: Color(0xFF6200EE),
      secondaryButtonText: Color(0xFFFFFFFF),
      brightness: Brightness.dark,
    ),
    SpendleColors(
      id: 'sakura',
      label: 'Sakura',
      mainButtons: Color(0xFFFF77AA),
      mainButtonsHover: Color(0xFFFFB6D5),
      window: Color(0xFFFFF6FB),
      monthArrowHover: Color(0xFFE9E9E9),
      text: Color(0xFFFF77AA),
      icons1: Color(0xFFFFFFFF),
      icons2: Color(0xFFFF77AA),
      salaryBg: Color(0xFFFF77AA),
      salaryText: Color(0xFFFFFFFF),
      area: Color(0xFFE9E9E9),
      reserveText: Color(0xFFFF77AA),
      text2: Color(0xFFFF77AA),
      secondaryButtonBg: Color(0xFFE9E9E9),
      secondaryButtonText: Color(0xFFFF77AA),
      brightness: Brightness.light,
    ),
    SpendleColors(
      id: 'floresta',
      label: 'Floresta',
      mainButtons: Color(0xFF2F5D50),
      mainButtonsHover: Color(0xFF3F7566),
      window: Color(0xFFFBF8F1),
      monthArrowHover: Color(0xFFEDE7D9),
      text: Color(0xFF1F3A32),
      icons1: Color(0xFFFFFFFF),
      icons2: Color(0xFF2F5D50),
      salaryBg: Color(0xFF2F5D50),
      salaryText: Color(0xFFFFFFFF),
      area: Color(0xFFEDE7D9),
      reserveText: Color(0xFF1F3A32),
      text2: Color(0xFF1F3A32),
      secondaryButtonBg: Color(0xFFEDE7D9),
      secondaryButtonText: Color(0xFF1F3A32),
      brightness: Brightness.light,
      accentColor: Color(0xFFE9B949),
      onAccentColor: Color(0xFF3A2E05),
      frameColor: Color(0xFFE3E9E1),
    ),
    SpendleColors(
      id: 'terracota',
      label: 'Terracota',
      mainButtons: Color(0xFFB5523B),
      mainButtonsHover: Color(0xFFC96A52),
      window: Color(0xFFFBF6EF),
      monthArrowHover: Color(0xFFF0E4D6),
      text: Color(0xFF4A2C20),
      icons1: Color(0xFFFFFFFF),
      icons2: Color(0xFFB5523B),
      salaryBg: Color(0xFFB5523B),
      salaryText: Color(0xFFFFFFFF),
      area: Color(0xFFF0E4D6),
      reserveText: Color(0xFF4A2C20),
      text2: Color(0xFF4A2C20),
      secondaryButtonBg: Color(0xFFF0E4D6),
      secondaryButtonText: Color(0xFF4A2C20),
      brightness: Brightness.light,
      accentColor: Color(0xFF6B7A3A),
      onAccentColor: Color(0xFFFFFFFF),
      frameColor: Color(0xFFF3E6DC),
    ),
    SpendleColors(
      id: 'oceano',
      label: 'Oceano',
      mainButtons: Color(0xFF1E4E79),
      mainButtonsHover: Color(0xFF2C6496),
      window: Color(0xFFF7F9FB),
      monthArrowHover: Color(0xFFE3EAF1),
      text: Color(0xFF163A5A),
      icons1: Color(0xFFFFFFFF),
      icons2: Color(0xFF1E4E79),
      salaryBg: Color(0xFF1E4E79),
      salaryText: Color(0xFFFFFFFF),
      area: Color(0xFFE3EAF1),
      reserveText: Color(0xFF163A5A),
      text2: Color(0xFF163A5A),
      secondaryButtonBg: Color(0xFFE3EAF1),
      secondaryButtonText: Color(0xFF163A5A),
      brightness: Brightness.light,
      accentColor: Color(0xFFFF8A65),
      onAccentColor: Color(0xFF4A1A0C),
      frameColor: Color(0xFFDDE6EF),
    ),
    SpendleColors(
      id: 'menta',
      label: 'Menta e grafite',
      mainButtons: Color(0xFF2B2D31),
      mainButtonsHover: Color(0xFF42454B),
      window: Color(0xFFF4F7F5),
      monthArrowHover: Color(0xFFE1EBE6),
      text: Color(0xFF2B2D31),
      icons1: Color(0xFFFFFFFF),
      icons2: Color(0xFF2B2D31),
      salaryBg: Color(0xFF2B2D31),
      salaryText: Color(0xFFFFFFFF),
      area: Color(0xFFE1EBE6),
      reserveText: Color(0xFF2B2D31),
      text2: Color(0xFF2B2D31),
      secondaryButtonBg: Color(0xFFE1EBE6),
      secondaryButtonText: Color(0xFF2B2D31),
      brightness: Brightness.light,
      accentColor: Color(0xFF3FBF9F),
      onAccentColor: Color(0xFF0B3328),
      frameColor: Color(0xFFDCE7E1),
    ),
    SpendleColors(
      id: 'lima_claro',
      label: 'Lima claro',
      mainButtons: Color(0xFFC6F432),
      mainButtonsHover: Color(0xFFD6FA66),
      window: Color(0xFFFAFCF3),
      monthArrowHover: Color(0xFFECF2DA),
      text: Color(0xFF2D3A06),
      icons1: Color(0xFF1F2A05),
      icons2: Color(0xFF4D6B00),
      salaryBg: Color(0xFFC6F432),
      salaryText: Color(0xFF1F2A05),
      area: Color(0xFFECF2DA),
      reserveText: Color(0xFF2D3A06),
      text2: Color(0xFF2D3A06),
      secondaryButtonBg: Color(0xFFECF2DA),
      secondaryButtonText: Color(0xFF2D3A06),
      brightness: Brightness.light,
      accentColor: Color(0xFF2D3A06),
      onAccentColor: Color(0xFFC6F432),
      frameColor: Color(0xFFE7EEDA),
    ),
    SpendleColors(
      id: 'noturno_lima',
      label: 'Noturno lima',
      mainButtons: Color(0xFFC6F432),
      mainButtonsHover: Color(0xFFD6FA66),
      window: Color(0xFF17191C),
      monthArrowHover: Color(0xFF2E3238),
      text: Color(0xFFE8EAED),
      icons1: Color(0xFF17191C),
      icons2: Color(0xFFC6F432),
      salaryBg: Color(0xFFC6F432),
      salaryText: Color(0xFF17191C),
      area: Color(0xFF23262B),
      reserveText: Color(0xFFE8EAED),
      text2: Color(0xFFE8EAED),
      secondaryButtonBg: Color(0xFF23262B),
      secondaryButtonText: Color(0xFFE8EAED),
      brightness: Brightness.dark,
      accentColor: Color(0xFFC6F432),
      onAccentColor: Color(0xFF17191C),
      frameColor: Color(0xFF0B0C0E),
    ),
    SpendleColors(
      id: 'musgo_noturno',
      label: 'Musgo noturno',
      mainButtons: Color(0xFF4A6B32),
      mainButtonsHover: Color(0xFF5C8040),
      window: Color(0xFF1A2414),
      monthArrowHover: Color(0xFF2C3A24),
      text: Color(0xFFE4EDD6),
      icons1: Color(0xFFC6F432),
      icons2: Color(0xFFC6F432),
      salaryBg: Color(0xFF4A6B32),
      salaryText: Color(0xFFC6F432),
      area: Color(0xFF243020),
      reserveText: Color(0xFFE4EDD6),
      text2: Color(0xFFE4EDD6),
      secondaryButtonBg: Color(0xFF243020),
      secondaryButtonText: Color(0xFFE4EDD6),
      brightness: Brightness.dark,
      accentColor: Color(0xFFC6F432),
      onAccentColor: Color(0xFF1A2414),
      frameColor: Color(0xFF10170C),
    ),
  ];

  /// Tema padrão do Spendle.
  static const defaultId = 'musgo_lima';

  static SpendleColors byId(String? id) =>
      all.firstWhere((t) => t.id == id, orElse: () => all.first);

  static SpendleColors of(BuildContext context) =>
      Theme.of(context).extension<SpendleColors>() ?? all.first;

  ThemeData toThemeData() {
    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme:
          ColorScheme.fromSeed(
            seedColor: mainButtons,
            brightness: brightness,
          ).copyWith(
            primary: mainButtons,
            onPrimary: icons1,
            surface: window,
            onSurface: text,
          ),
      scaffoldBackgroundColor: window,
      extensions: [this],
    );
    return base.copyWith(
      textTheme: GoogleFonts.comfortaaTextTheme(base.textTheme)
          .apply(bodyColor: text, displayColor: text),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: text,
        selectionColor: mainButtonsHover.withValues(alpha: 0.4),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: mainButtons,
          borderRadius: BorderRadius.circular(4),
        ),
        textStyle: GoogleFonts.comfortaa(color: icons1, fontSize: 12),
      ),
    );
  }

  @override
  SpendleColors copyWith() => this;

  SpendleColors _with({
    required Color mainButtons,
    required Color mainButtonsHover,
    required Color window,
    required Color monthArrowHover,
    required Color text,
    required Color icons1,
    required Color icons2,
    required Color salaryBg,
    required Color salaryText,
    required Color area,
    required Color reserveText,
    required Color text2,
    required Color secondaryButtonBg,
    required Color secondaryButtonText,
    required Brightness brightness,
    Color? accentColor,
    Color? onAccentColor,
  }) => SpendleColors(
    id: id,
    label: label,
    mainButtons: mainButtons,
    mainButtonsHover: mainButtonsHover,
    window: window,
    monthArrowHover: monthArrowHover,
    text: text,
    icons1: icons1,
    icons2: icons2,
    salaryBg: salaryBg,
    salaryText: salaryText,
    area: area,
    reserveText: reserveText,
    text2: text2,
    secondaryButtonBg: secondaryButtonBg,
    secondaryButtonText: secondaryButtonText,
    brightness: brightness,
    accentColor: accentColor,
    onAccentColor: onAccentColor,
    frameColor: frameColor,
  );

  /// Temas claros que já têm um irmão escuro feito à mão.
  static const _darkTwin = {
    'musgo_lima': 'musgo_noturno',
    'default': 'darkspendle',
    'lima_claro': 'noturno_lima',
  };

  /// Cores da aba Gastos Avulsos: fundo escuro, como no protótipo. Nos temas
  /// claros vale o irmão escuro do tema (Musgo e lima vira Musgo noturno),
  /// com o fundo sempre no tom do tema, ou, sem irmão, um escuro feito com o
  /// tom do tema; nos escuros, a área fica mais fechada que a das despesas
  /// mensais.
  SpendleColors get oneOffColors {
    if (brightness == Brightness.dark) {
      final deeper = Color.lerp(area, const Color(0xFF000000), 0.35)!;
      return _with(
        mainButtons: mainButtons,
        mainButtonsHover: mainButtonsHover,
        window: window,
        monthArrowHover: monthArrowHover,
        text: text,
        icons1: icons1,
        icons2: icons2,
        salaryBg: salaryBg,
        salaryText: salaryText,
        area: deeper,
        reserveText: reserveText,
        text2: text2,
        secondaryButtonBg: secondaryButtonBg,
        secondaryButtonText: secondaryButtonText,
        brightness: brightness,
        accentColor: accentColor,
        onAccentColor: onAccentColor,
      );
    }
    final twin = _darkTwin[id];
    if (twin != null) return _panelInThemeHue(byId(twin));
    return _darkFromHue();
  }

  /// Um cinza tem saturação quase zero; um fundo já tingido (o verde do
  /// Musgo noturno, o bege do Floresta) passa disso e fica como está.
  static bool _isGray(Color c) => HSLColor.fromColor(c).saturation < 0.12;

  /// [c] no tom deste tema, com a mesma claridade: um cinza escuro vira um
  /// roxo escuro no tema Roxo, um cinza claro vira um lilás claro. Temas de
  /// botões sem cor (Menta e grafite, Dark mode) não têm tom para dar.
  Color? _inThemeHue(Color c) {
    final own = HSLColor.fromColor(mainButtons);
    if (own.saturation < 0.2 || !_isGray(c)) return null;
    final light = HSLColor.fromColor(c).lightness;
    // No escuro o tom precisa de mais cor para não parecer cinza.
    final sat = own.saturation * (light < 0.5 ? 0.6 : 0.5);
    return own
        .withSaturation(sat.clamp(0.0, 1.0))
        .withLightness(light)
        .toColor();
  }

  /// [colors] com o fundo do quadro (área e janela das linhas) no tom deste
  /// tema quando ele é cinza. O Roxo pegava o cinza do Roxo escuro nos
  /// avulsos e o cinza claro dele mesmo nas despesas mensais, e o quadro
  /// destoava da tela toda tingida de roxo. Botões ficam como estão; o texto
  /// só muda se precisar para ler bem no fundo novo.
  SpendleColors _panelInThemeHue(SpendleColors colors) {
    final ar = _inThemeHue(colors.area);
    if (ar == null) return colors;
    final win = colors.brightness == Brightness.dark
        ? (_inThemeHue(colors.window) ?? colors.window)
        : colors.window;
    Color onPanel(Color c, {double min = 4.5}) =>
        readableOn(readableOn(c, ar, min: min), win, min: min);
    return colors._with(
      mainButtons: colors.mainButtons,
      mainButtonsHover: colors.mainButtonsHover,
      window: win,
      monthArrowHover:
          _inThemeHue(colors.monthArrowHover) ?? colors.monthArrowHover,
      text: onPanel(colors.text),
      icons1: colors.icons1,
      icons2: onPanel(colors.icons2, min: 3),
      salaryBg: colors.salaryBg,
      salaryText: colors.salaryText,
      area: ar,
      reserveText: onPanel(colors.reserveText),
      text2: onPanel(colors.text2),
      secondaryButtonBg: colors.secondaryButtonBg == colors.area
          ? ar
          : colors.secondaryButtonBg,
      secondaryButtonText: colors.secondaryButtonBg == colors.area
          ? readableOn(colors.secondaryButtonText, ar)
          : colors.secondaryButtonText,
      brightness: colors.brightness,
      accentColor: colors.accentColor,
      onAccentColor: colors.onAccentColor,
    );
  }

  /// Cores da aba Despesas mensais: um tom mais claro que o de Gastos
  /// Avulsos. Os temas claros ficam como são, só com a área cinza no tom do
  /// tema (Roxo, Sakura); nos escuros a área clareia um passo a partir do
  /// próprio tom escuro do tema, sem virar um tema claro.
  SpendleColors get monthlyColors {
    if (brightness == Brightness.light) return _panelInThemeHue(this);
    final lighter = Color.lerp(area, const Color(0xFFFFFFFF), 0.14)!;
    return _with(
      mainButtons: mainButtons,
      mainButtonsHover: mainButtonsHover,
      window: window,
      monthArrowHover: monthArrowHover,
      text: readableOn(text, lighter),
      icons1: icons1,
      icons2: readableOn(icons2, lighter, min: 3),
      salaryBg: salaryBg,
      salaryText: salaryText,
      area: lighter,
      reserveText: reserveText,
      text2: readableOn(text2, lighter),
      secondaryButtonBg: secondaryButtonBg,
      secondaryButtonText: secondaryButtonText,
      brightness: brightness,
      accentColor: accentColor,
      onAccentColor: onAccentColor,
    );
  }

  /// Paleta escura com o tom do tema: janela quase preta, área um pouco
  /// mais clara, texto quase branco. O botão principal e o destaque ficam se
  /// ainda lerem bem; senão, clareiam até ler.
  SpendleColors _darkFromHue() {
    final hsl = HSLColor.fromColor(mainButtons);
    Color tone(double sat, double light) => hsl
        .withSaturation((hsl.saturation * sat).clamp(0.0, 1.0))
        .withLightness(light)
        .toColor();
    final win = tone(0.35, 0.11);
    final ar = tone(0.3, 0.19);
    final txt = tone(0.25, 0.93);
    // Contra a área, a mais clara das duas: lê também na janela.
    Color bright(Color c) => readableOn(c, ar, min: 3);
    // Texto sobre um botão de cor média: se clarear ou escurecer a cor do
    // tema não bastar, fica branco ou quase preto, o que ler melhor.
    Color onFill(Color fg, Color bg) {
      final tuned = readableOn(fg, bg);
      if (contrastOf(tuned, bg) >= 4.5) return tuned;
      const white = Color(0xFFFFFFFF), ink = Color(0xFF141414);
      return contrastOf(white, bg) >= contrastOf(ink, bg) ? white : ink;
    }

    // Um botão de claridade média não deixa nem branco nem preto ler bem:
    // clareia mais um pouco até o texto dele ler.
    var main = bright(mainButtons);
    for (
      var i = 0;
      i < 12 && contrastOf(onFill(icons1, main), main) < 4.5;
      i++
    ) {
      final h = HSLColor.fromColor(main);
      main = h.withLightness((h.lightness + 0.03).clamp(0.0, 1.0)).toColor();
    }
    final onMain = onFill(icons1, main);
    final acc = bright(accent);
    return _with(
      mainButtons: main,
      mainButtonsHover: Color.lerp(main, txt, 0.15)!,
      window: win,
      monthArrowHover: tone(0.3, 0.24),
      text: txt,
      icons1: onMain,
      icons2: readableOn(icons2 == text ? txt : icons2, ar),
      salaryBg: main,
      salaryText: onMain,
      area: ar,
      reserveText: txt,
      text2: txt,
      secondaryButtonBg: ar,
      secondaryButtonText: txt,
      brightness: Brightness.dark,
      accentColor: acc,
      onAccentColor: onFill(onAccent, acc),
    );
  }

  @override
  SpendleColors lerp(SpendleColors? other, double t) =>
      t < 0.5 ? this : (other ?? this);
}
