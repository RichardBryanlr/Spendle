/// Tutorial do Spendle, em três partes:
///
/// - a apresentação de cada aba ([TabIntro], em tab_intro.dart): na primeira
///   vez que a pessoa entra numa aba, um painel com uma animação curta do
///   gesto principal e uma frase. Uma de cada vez, só na aba aberta;
/// - dicas que aparecem uma vez em cada tela ([TipBubble]). As da tela
///   inicial vêm uma por vez, no máximo uma a cada abertura do app;
/// - o tour completo (o que é cada valor da tela, com contas de exemplo),
///   que fica em Ajustes, Ajuda, e não abre mais sozinho.
///
/// Tudo pode ser visto de novo em Ajustes. O que já foi visto fica guardado
/// só neste aparelho.
library;

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/spendle_widgets.dart';
import '../../core/i18n.dart';
import '../../core/money.dart';
import '../../ui/widgets/info_button.dart';
import 'tab_intro.dart' show showTabIntroIfNeeded;

/// Dicas que aparecem uma vez, na tela a que se referem.
enum SpendleTip {
  freeToSpend(
    SpendleArt.emptyOneOffs,
    'Livre para gastar',
    'O valor que você separou para o mês, menos os gastos avulsos. Toque no '
        '(i) para ver a conta.',
  ),
  // Nome novo de propósito: quem já viu a dica antiga (deslizar troca o
  // mês) vê esta uma vez, porque o gesto mudou.
  swipeTabs(
    SpendleArt.swipe,
    'Deslize para trocar de aba',
    'Deslize a lista para o lado para ir de despesas mensais para gastos '
        'avulsos. Para trocar de mês, deslize o mês no topo; tocar nele abre '
        'o calendário.',
  ),
  longPress(
    SpendleArt.longPress,
    'Segure para selecionar',
    'Segure uma linha para marcar várias de uma vez e renomear, marcar como '
        'pagas ou excluir todas juntas.',
  ),
  expenses(
    SpendleArt.emptyExpenses,
    'Despesas mensais e gastos avulsos',
    'Deslize a lista ou o botão de trilho para trocar. Despesas mensais se '
        'repetem todo mês; gastos avulsos acontecem uma vez só.',
  ),
  cards(
    SpendleArt.cards,
    'Seus cartões',
    'Escolha o banco para usar a cor dele. O dia de fechamento decide em qual '
        'fatura cada compra entra.',
  ),
  installments(
    SpendleArt.cards,
    'Compras parceladas',
    'Escolha o cartão e o número de parcelas. O Spendle lança cada parcela '
        'no mês certo da fatura.',
  ),
  financing(
    SpendleArt.emptyFinancing,
    'Financiamentos',
    'Cadastre o valor, os juros e o prazo. A parcela do mês entra sozinha nas '
        'despesas e você vê quanto falta pagar.',
  ),
  vouchers(
    SpendleArt.emptyVouchers,
    'Vales',
    'Cadastre seus vales e o saldo de cada um. Os gastos com vale saem do '
        'saldo dele, sem mexer no seu salário.',
  ),
  goals(
    SpendleArt.goals,
    'Metas',
    'Guarde para um objetivo, como uma viagem. Toque em Guardar sempre que '
        'separar dinheiro.',
  ),
  emergency(
    SpendleArt.goals,
    'Reserva de emergência',
    'Dinheiro só para imprevistos. O que você guarda aqui sai do Saldo do '
        'mês; o que usa volta para ele.',
  ),
  households(
    SpendleArt.houses,
    'Casas compartilhadas',
    'Divida as contas com quem mora com você. A sua parte sai do seu Saldo.',
  ),
  billImport(
    SpendleArt.receipt,
    'Importar fatura',
    'Escolha o arquivo da fatura do banco. O Spendle mostra as compras para '
        'você conferir antes de lançar.',
  ),
  shoppingList(
    SpendleArt.emptyCart,
    'Lista de compras',
    'Cadastre cada mercado onde você compra: cada um tem a sua lista, com '
        'preços e quantidades próprios. A lista só anota; no caixa, marque o '
        'que pegou e toque em Paguei para lançar no vale ou em Gastos Avulsos.',
  );

  const SpendleTip(this.art, this.title, this.text);

  final SpendleArt art;
  final String title;
  final String text;
}

/// As telas que ganham uma apresentação animada na primeira visita. As
/// quatro primeiras são as abas, na ordem da barra de baixo do celular.
enum TabIntro {
  home('Início', 'O que entra, o que sai e quanto sobra no mês.'),
  shopping('Compras', 'Uma lista para cada mercado, com os preços de lá.'),
  vouchers(
    'Vales',
    'Gastos pagos com vale saem do saldo do vale, não do salário.',
  ),
  settings('Ajustes', 'Tema, idioma, casas e o tour completo ficam aqui.'),
  // A aba Planejar, quando o app tem essa aba.
  plan('Planejar', 'Metas, financiamentos, férias e 13º num lugar só.'),
  // Daqui para baixo, telas que não são abas da barra de baixo.
  goals('Metas', 'Guarde aos poucos para um objetivo ou para imprevistos.'),
  households(
    'Casas compartilhadas',
    'Divida as contas da casa. A sua parte sai do seu Saldo.',
  ),
  financing(
    'Financiamentos',
    'A parcela de cada mês entra sozinha nas despesas.',
  ),
  cards('Seus cartões', 'Cada cartão com a cor do banco e a sua fatura.'),
  billImport(
    'Importar fatura',
    'Traga as compras da fatura do banco de uma vez.',
  );

  const TabIntro(this.title, this.text);

  /// As apresentações das abas da barra de baixo; as outras abrem sozinhas
  /// na primeira vez que a tela delas aparece.
  static const tabs = {home, shopping, vouchers, settings, plan};

  /// A apresentação da aba com este nome na barra de baixo (o nome, e não a
  /// posição, porque as abas podem mudar de lugar).
  static TabIntro? forTab(String label) =>
      tabs.where((i) => i.title == label).firstOrNull;

  /// A apresentação de uma tela (fora das abas) que ensina uma destas dicas.
  static TabIntro? forTips(Iterable<SpendleTip> tips) => values
      .where((i) => !tabs.contains(i) && i.covers.any(tips.contains))
      .firstOrNull;

  /// As dicas que a animação já ensina: não aparecem depois dela.
  List<SpendleTip> get covers => switch (this) {
    home => const [
      SpendleTip.expenses,
      SpendleTip.swipeTabs,
      SpendleTip.longPress,
    ],
    shopping => const [SpendleTip.shoppingList],
    vouchers => const [SpendleTip.vouchers],
    settings || plan => const [],
    goals => const [SpendleTip.goals],
    households => const [SpendleTip.households],
    financing => const [SpendleTip.financing],
    cards => const [SpendleTip.cards],
    billImport => const [SpendleTip.billImport],
  };

  final String title;
  final String text;
}

/// Guarda o que já foi visto. Se o armazenamento não estiver disponível
/// (testes, computador sem suporte), age como se tudo já tivesse sido visto,
/// para nunca atrapalhar.
class Tutorial extends ChangeNotifier {
  Tutorial._();

  static final Tutorial instance = Tutorial._();

  static const _welcomeKey = 'tutorial.welcome_seen';
  static const _tipsKey = 'tutorial.tips_seen';
  static const _introsKey = 'tutorial.intros_seen';
  static const _aboutYouKey = 'tutorial.about_you_seen';

  SharedPreferences? _prefs;
  Future<void>? _loading;
  bool _loaded = false;
  bool _welcomeSeen = true;
  bool _aboutYouSeen = true;
  Set<String> _tipsSeen = {};
  Set<String> _introsSeen = {};

  /// Nesta abertura do app a pessoa já viu uma apresentação ou fechou uma
  /// dica: as dicas da tela inicial esperam a próxima abertura, para não
  /// virem uma atrás da outra.
  bool _quiet = false;

  bool get loaded => _loaded;
  bool get welcomeSeen => _welcomeSeen;

  /// A pergunta "Sobre você" (nome e salários) já abriu neste aparelho.
  bool get aboutYouSeen => _aboutYouSeen;

  bool shouldShow(SpendleTip tip) => _loaded && !_tipsSeen.contains(tip.name);

  bool shouldShowIntro(TabIntro intro) =>
      _loaded && !_introsSeen.contains(intro.name);

  /// Uma dica da tela inicial pode aparecer agora: a apresentação do Início
  /// já foi vista (em outra abertura) e nenhuma dica foi fechada nesta.
  bool get pacedTipsAllowed =>
      _loaded && !_quiet && _introsSeen.contains(TabIntro.home.name);

  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _prefs = prefs;
      _welcomeSeen = prefs.getBool(_welcomeKey) ?? false;
      _aboutYouSeen = prefs.getBool(_aboutYouKey) ?? false;
      _tipsSeen = (prefs.getStringList(_tipsKey) ?? const []).toSet();
      _introsSeen = (prefs.getStringList(_introsKey) ?? const []).toSet();
      _loaded = true;
    } catch (_) {
      _prefs = null;
      _welcomeSeen = true;
      _aboutYouSeen = true;
      _loaded = false;
    }
    notifyListeners();
  }

  Future<void> markWelcomeSeen() async {
    _welcomeSeen = true;
    notifyListeners();
    await _prefs?.setBool(_welcomeKey, true);
  }

  Future<void> markAboutYouSeen() async {
    _aboutYouSeen = true;
    notifyListeners();
    await _prefs?.setBool(_aboutYouKey, true);
  }

  Future<void> markSeen(SpendleTip tip) async {
    _quiet = true;
    if (!_tipsSeen.add(tip.name)) return;
    notifyListeners();
    await _prefs?.setStringList(_tipsKey, _tipsSeen.toList());
  }

  /// A apresentação de uma aba abriu: as dicas da tela inicial ficam para a
  /// próxima abertura do app.
  void noteIntroShown() {
    if (_quiet) return;
    _quiet = true;
    notifyListeners();
  }

  /// Marca a apresentação como vista. A do Início já mostra o + , o deslizar
  /// entre as abas e o segurar para marcar: as dicas escritas sobre isso não
  /// precisam aparecer depois.
  Future<void> markIntroSeen(TabIntro intro) async {
    _quiet = true;
    final covered = intro.covers;
    final before = _tipsSeen.length;
    _tipsSeen.addAll(covered.map((t) => t.name));
    final changed = _introsSeen.add(intro.name) | (_tipsSeen.length != before);
    if (!changed) return;
    notifyListeners();
    await _prefs?.setStringList(_introsKey, _introsSeen.toList());
    await _prefs?.setStringList(_tipsKey, _tipsSeen.toList());
  }

  /// "Mostrar as dicas de novo" em Ajustes: as dicas e as apresentações das
  /// abas voltam.
  Future<void> resetTips() async {
    _tipsSeen = {};
    _introsSeen = {};
    _quiet = false;
    notifyListeners();
    await _prefs?.remove(_tipsKey);
    await _prefs?.remove(_introsKey);
  }

  /// Só para testes: volta ao estado de quem nunca abriu o app.
  @visibleForTesting
  void resetForTest() {
    _prefs = null;
    _loading = null;
    _loaded = false;
    _welcomeSeen = true;
    _aboutYouSeen = true;
    _tipsSeen = {};
    _introsSeen = {};
    _quiet = false;
  }
}

/// Uma dica dentro da tela. Some com "Entendi" e não volta mais (até que a
/// pessoa peça em Ajustes). Mostra a primeira de [tips] ainda não vista.
class TipBubble extends StatefulWidget {
  const TipBubble({
    super.key,
    required this.tips,
    this.padding,
    this.paced = false,
  });

  TipBubble.single(SpendleTip tip, {Key? key, EdgeInsets? padding})
    : this(key: key, tips: [tip], padding: padding);

  final List<SpendleTip> tips;
  final EdgeInsets? padding;

  /// Dicas da tela inicial: só depois da apresentação do Início e no máximo
  /// uma por abertura do app ([Tutorial.pacedTipsAllowed]).
  final bool paced;

  @override
  State<TipBubble> createState() => _TipBubbleState();
}

class _TipBubbleState extends State<TipBubble> {
  final _tutorial = Tutorial.instance;

  @override
  void initState() {
    super.initState();
    _tutorial.addListener(_changed);
    _tutorial.load();
    // Primeira vez nesta tela: a animação dela, que já ensina a dica.
    final intro = TabIntro.forTips(widget.tips);
    if (intro != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) showTabIntroIfNeeded(context, intro);
      });
    }
  }

  @override
  void dispose() {
    _tutorial.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final tip = !widget.paced || _tutorial.pacedTipsAllowed
        ? widget.tips.where(_tutorial.shouldShow).firstOrNull
        : null;
    return AnimatedSize(
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 220),
        child: tip == null
            ? const SizedBox(width: double.infinity, key: ValueKey('none'))
            : Padding(
                key: ValueKey(tip),
                padding: widget.padding ?? const EdgeInsets.only(bottom: 10),
                child: _TipCard(
                  tip: tip,
                  onDone: () => _tutorial.markSeen(tip),
                ),
              ),
      ),
    );
  }
}

class _TipCard extends StatelessWidget {
  const _TipCard({required this.tip, required this.onDone});

  final SpendleTip tip;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return Semantics(
      container: true,
      label: tr('Dica: {0}', [tr(tip.title)]),
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 10, 8, 4),
        decoration: BoxDecoration(
          color: c.fieldFill,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: c.fieldBorder, width: 1.2),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            SpendleIllustration(tip.art, height: 56),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    tr(tip.title),
                    style: TextStyle(
                      color: c.onField,
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    tr(tip.text),
                    style: TextStyle(
                      color: c.onField.withValues(alpha: 0.88),
                      fontSize: 11.5,
                      height: 1.35,
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: onDone,
                      style: TextButton.styleFrom(
                        foregroundColor: c.strong,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        minimumSize: const Size(48, 36),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: Text(
                        tr('Entendi'),
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Uma página da apresentação: um desenho (ou uma conta de exemplo), um
/// título e uma ou duas frases curtas.
class TourPage {
  const TourPage(this.title, this.text, {this.art, this.visual});

  final String title;
  final String text;
  final SpendleArt? art;

  /// Desenho próprio da página (uma conta, a lista de recursos). Recebe a
  /// altura que sobra para ele.
  final Widget Function(BuildContext context, double height)? visual;
}

/// Páginas da apresentação de boas-vindas. Os valores das contas são de
/// exemplo.
final welcomePages = <TourPage>[
  const TourPage(
    'Boas-vindas ao Spendle',
    'Veja quanto entra, quanto sai e quanto sobra no mês. Leva um minuto.',
    art: SpendleArt.welcome,
  ),
  TourPage(
    'Mensais e avulsos',
    'Toque no + para lançar. Deslize a lista para trocar de aba.',
    visual: (context, _) => const _KindsVisual(),
  ),
  TourPage(
    'Livre para gastar',
    'Separe um valor para o dia a dia. Cada gasto avulso desconta dele.',
    visual: (context, _) => InfoMath(
      lines: [
        InfoLine(tr('Separado para o mês'), 60000),
        InfoLine(tr('Gastos avulsos'), 15000, minus: true),
      ],
      resultLabel: tr('Livre para gastar'),
      result: 45000,
    ),
  ),
  TourPage(
    'Saldo',
    'O que sobra do mês. Toque no (i) ao lado dos valores para ver a sua '
        'conta.',
    visual: (context, _) => InfoMath(
      lines: [
        InfoLine(tr('Renda do mês'), 400000),
        InfoLine(tr('Despesas mensais'), 230000, minus: true),
        InfoLine(tr('Gastos avulsos'), 15000, minus: true),
        InfoLine(tr('Guardado na reserva de emergência'), 30000, minus: true),
      ],
      resultLabel: tr('Saldo'),
      result: 125000,
    ),
  ),
  TourPage(
    'Reserva de emergência',
    'Guarde para imprevistos, numa tela só dela, ao lado de Metas. O que '
        'você guarda sai do Saldo do mês.',
    visual: (context, _) => const _EmergencyVisual(),
  ),
  TourPage(
    'E tem mais',
    'Encontre tudo na tela inicial e em Ajustes. Este tour fica em Ajustes, '
        'Ajuda.',
    visual: (context, height) => _FeaturesVisual(height: height),
  ),
];

/// Página "Mensais e avulsos": um exemplo de cada.
class _KindsVisual extends StatelessWidget {
  const _KindsVisual();

  @override
  Widget build(BuildContext context) {
    Widget kind(SpendleArt art, String title, String example) {
      final c = SpendleColors.of(context);
      return Expanded(
        child: Container(
          padding: const EdgeInsets.fromLTRB(10, 12, 10, 12),
          decoration: BoxDecoration(
            color: c.fieldFill,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: c.fieldBorder, width: 1.2),
          ),
          child: Column(
            children: [
              SpendleIllustration(art, height: 64),
              const SizedBox(height: 8),
              Text(
                tr(title),
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: c.onField,
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                tr(example),
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: c.onField.withValues(alpha: 0.8),
                  fontSize: 12.5,
                  height: 1.3,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        kind(
          SpendleArt.emptyExpenses,
          'Despesas mensais',
          'Aluguel, internet. Repetem todo mês.',
        ),
        const SizedBox(width: 10),
        kind(
          SpendleArt.emptyOneOffs,
          'Gastos avulsos',
          'Lanche, farmácia. Acontecem uma vez.',
        ),
      ],
    );
  }
}

/// Página da reserva de emergência: um cofrinho de exemplo pela metade.
class _EmergencyVisual extends StatelessWidget {
  const _EmergencyVisual();

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      decoration: BoxDecoration(
        color: c.fieldFill,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: c.fieldBorder, width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              SpendleIcon(SpendleIcons.shield, color: c.strong, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  tr('Reserva de emergência'),
                  style: TextStyle(
                    color: c.onField,
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                  ),
                ),
              ),
              Text(
                '50%',
                style: TextStyle(color: c.onField, fontWeight: FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            height: 10,
            alignment: Alignment.centerLeft,
            decoration: BoxDecoration(
              color: c.onField.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(5),
            ),
            child: FractionallySizedBox(
              widthFactor: 0.5,
              heightFactor: 1,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: c.strong,
                  borderRadius: BorderRadius.circular(5),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            tr('{0} de {1}', [formatCents(690000), formatCents(1380000)]),
            style: TextStyle(color: c.onField, fontSize: 13),
          ),
        ],
      ),
    );
  }
}

/// Recursos que ficam em Ajustes, cada um com ícone e nome.
const _features = <(SpendleIcons, String)>[
  (SpendleIcons.card, 'Cartões e parcelas'),
  (SpendleIcons.receipt, 'Importar fatura'),
  (SpendleIcons.shopcart, 'Lista de compras'),
  (SpendleIcons.shoppingBasket, 'Vales'),
  (SpendleIcons.people, 'Casas'),
  (SpendleIcons.wishList, 'Metas'),
  (SpendleIcons.shield, 'Reserva de emergência'),
  (SpendleIcons.key, 'Financiamentos'),
  (SpendleIcons.addMoney, 'Férias e 13º'),
  (SpendleIcons.globe, 'Funciona sem internet'),
];

class _FeaturesVisual extends StatelessWidget {
  const _FeaturesVisual({required this.height});

  final double height;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final (icon, label) in _features)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: c.fieldFill,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: c.fieldBorder, width: 1.2),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SpendleIcon(icon, size: 16, color: c.strong),
                const SizedBox(width: 6),
                Text(
                  tr(label),
                  style: TextStyle(color: c.onField, fontSize: 13),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Abre o tour completo, pelo botão "Ver o tutorial" em Ajustes. Ele não
/// abre mais sozinho: na primeira vez, cada aba se apresenta quando a
/// pessoa entra nela ([TabIntro]).
Future<void> showWelcomeTour(BuildContext context) async {
  await Navigator.of(context, rootNavigator: true).push(
    PageRouteBuilder<void>(
      opaque: false,
      barrierDismissible: false,
      transitionDuration: const Duration(milliseconds: 280),
      pageBuilder: (_, _, _) => const WelcomeTour(),
      transitionsBuilder: (_, animation, _, child) => FadeTransition(
        opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
        child: child,
      ),
    ),
  );
  await Tutorial.instance.markWelcomeSeen();
}

class WelcomeTour extends StatefulWidget {
  const WelcomeTour({super.key});

  @override
  State<WelcomeTour> createState() => _WelcomeTourState();
}

class _WelcomeTourState extends State<WelcomeTour> {
  final _pages = PageController();
  int _page = 0;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _next() {
    if (_page == welcomePages.length - 1) {
      Navigator.of(context).pop();
      return;
    }
    _pages.nextPage(
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final last = _page == welcomePages.length - 1;
    return Material(
      color: c.window,
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
              child: Column(
                children: [
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      style: TextButton.styleFrom(foregroundColor: c.text),
                      child: Text(tr('Pular')),
                    ),
                  ),
                  Expanded(
                    child: PageView(
                      controller: _pages,
                      onPageChanged: (p) => setState(() => _page = p),
                      children: [
                        for (final page in welcomePages)
                          _WelcomePage(page: page),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (var i = 0; i < welcomePages.length; i++)
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 220),
                          margin: const EdgeInsets.symmetric(horizontal: 3),
                          width: i == _page ? 22 : 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: i == _page ? c.strong : c.fieldBorder,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    child: PillButton(
                      label: last ? tr('Começar') : tr('Próximo'),
                      onPressed: _next,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _WelcomePage extends StatelessWidget {
  const _WelcomePage({required this.page});

  final TourPage page;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return LayoutBuilder(
      builder: (context, box) {
        final visualHeight = (box.maxHeight * 0.42).clamp(110.0, 220.0);
        return SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: box.maxHeight),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (page.visual != null)
                  page.visual!(context, visualHeight)
                else if (page.art != null)
                  SpendleIllustration(page.art!, height: visualHeight),
                const SizedBox(height: 28),
                Text(
                  tr(page.title),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: c.text,
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  tr(page.text),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: c.text.withValues(alpha: 0.8),
                    fontSize: 15,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Corpo de tela com uma dica em cima, enquanto ela não foi vista.
class WithTip extends StatelessWidget {
  const WithTip({super.key, required this.tip, required this.child});

  final SpendleTip tip;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      TipBubble.single(tip),
      Expanded(child: child),
    ],
  );
}
