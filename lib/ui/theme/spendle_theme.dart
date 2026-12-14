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

  /// Texto de meses passados (só leitura).
  Color get muted => const Color(0xFF858585);
  static const danger = Color(0xFFFF0048);
  static const warning = Color(0xFFFFBF00);
  static const ok = Color(0xFF33CD57);
  static const dangerBg = Color(0xFFFFE5E5);
  static const okButtonDisabled = Color(0xFF656565);

  static const all = <SpendleColors>[
    SpendleColors(
      id: 'default',
      label: 'Spendle',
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
      label: 'Dark Spendle',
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
  ];

  static SpendleColors byId(String? id) =>
      all.firstWhere((t) => t.id == id, orElse: () => all.first);

  static SpendleColors of(BuildContext context) =>
      Theme.of(context).extension<SpendleColors>() ?? all.first;

  ThemeData toThemeData() {
    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: ColorScheme.fromSeed(seedColor: mainButtons, brightness: brightness).copyWith(
        primary: mainButtons,
        onPrimary: icons1,
        surface: window,
        onSurface: text,
      ),
      scaffoldBackgroundColor: window,
      extensions: [this],
    );
    return base.copyWith(
      textTheme: GoogleFonts.comfortaaTextTheme(base.textTheme).apply(
        bodyColor: text,
        displayColor: text,
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: text,
        selectionColor: mainButtonsHover.withValues(alpha: 0.4),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(color: mainButtons, borderRadius: BorderRadius.circular(4)),
        textStyle: GoogleFonts.comfortaa(color: icons1, fontSize: 12),
      ),
    );
  }

  @override
  SpendleColors copyWith() => this;

  @override
  SpendleColors lerp(SpendleColors? other, double t) => t < 0.5 ? this : (other ?? this);
}
