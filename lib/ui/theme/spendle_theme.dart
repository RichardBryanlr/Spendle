import 'package:material_ui/material_ui.dart';

/// Temas do Spendle, com as mesmas cores do protótipo
/// (default, darkmode, darkspendle, sakura).
class SpendleTheme {
  const SpendleTheme({
    required this.id,
    required this.label,
    required this.primary,
    required this.surface,
    required this.card,
    required this.text,
    required this.brightness,
  });

  final String id;
  final String label;
  final Color primary;
  final Color surface;
  final Color card;
  final Color text;
  final Brightness brightness;

  static const all = <SpendleTheme>[
    SpendleTheme(
      id: 'default',
      label: 'Spendle',
      primary: Color(0xFF6200EE),
      surface: Color(0xFFFFFFFF),
      card: Color(0xFFDBDBDB),
      text: Color(0xFF6200EE),
      brightness: Brightness.light,
    ),
    SpendleTheme(
      id: 'darkmode',
      label: 'Escuro',
      primary: Color(0xFF454545),
      surface: Color(0xFF151515),
      card: Color(0xFF353535),
      text: Color(0xFFFFFFFF),
      brightness: Brightness.dark,
    ),
    SpendleTheme(
      id: 'darkspendle',
      label: 'Spendle escuro',
      primary: Color(0xFF6200EE),
      surface: Color(0xFF151515),
      card: Color(0xFF353535),
      text: Color(0xFFFFFFFF),
      brightness: Brightness.dark,
    ),
    SpendleTheme(
      id: 'sakura',
      label: 'Sakura',
      primary: Color(0xFFFF77AA),
      surface: Color(0xFFFFF6FB),
      card: Color(0xFFE9E9E9),
      text: Color(0xFFFF77AA),
      brightness: Brightness.light,
    ),
  ];

  static SpendleTheme byId(String? id) =>
      all.firstWhere((t) => t.id == id, orElse: () => all.first);

  ThemeData toThemeData() {
    final scheme = ColorScheme.fromSeed(
      seedColor: primary,
      brightness: brightness,
    ).copyWith(
      primary: primary,
      onPrimary: Colors.white,
      surface: surface,
      surfaceContainerHighest: card,
      onSurface: text,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: surface,
      cardTheme: CardThemeData(
        color: card,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: card,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }
}
