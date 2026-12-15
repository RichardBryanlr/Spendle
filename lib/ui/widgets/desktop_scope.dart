import 'package:material_ui/material_ui.dart';

/// Tela larga do computador (janela maximizada ou navegador largo): o
/// Spendle mostra o menu lateral e as telas abrem na área à direita dele.
///
/// Fica em volta do menu e da área das telas. As telas que estão dentro
/// dela não desenham a própria moldura (o vidro e o fundo já estão em volta)
/// e as telas novas abrem na área da direita, com o menu ainda à mostra.
class DesktopScope extends InheritedWidget {
  const DesktopScope({
    super.key,
    required this.navigator,
    required super.child,
  });

  /// Navegação da área das telas, à direita do menu.
  final GlobalKey<NavigatorState> navigator;

  static DesktopScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DesktopScope>();

  @override
  bool updateShouldNotify(DesktopScope old) => old.navigator != navigator;
}

/// A tela está na versão larga do computador, ao lado do menu lateral.
bool isDesktopWide(BuildContext context) =>
    DesktopScope.maybeOf(context) != null;
