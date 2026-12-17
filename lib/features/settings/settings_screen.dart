import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/desktop_scope.dart';
import '../../ui/widgets/secondary_screen.dart';
import '../../ui/widgets/spendle_widgets.dart';
import '../auth/auth.dart';
import '../home/desktop_shell.dart';
import '../plan/plan_screen.dart';
import '../support/support.dart';
import '../update/update_checker.dart';
import '../tutorial/tutorial.dart';
import 'people_names.dart';
import 'settings_menu.dart';
import '../../core/i18n.dart';

/// Versão instalada, como "Versão 1.0.0 · build 19". O número do build é o
/// mesmo da publicação (o número da execução do "Publicar"), então dá para
/// conferir se o celular já está na versão mais nova. Null se não der para ler.
final appVersionProvider = FutureProvider<String?>((ref) async {
  try {
    final info = await PackageInfo.fromPlatform();
    return formatAppVersion(info.version, info.buildNumber);
  } catch (_) {
    return null;
  }
});

String formatAppVersion(String version, String build) => build.isEmpty
    ? tr('Versão {0}', [version])
    : tr('Versão {0} · build {1}', [version, build]);

/// Uma linha curta embaixo de cada item de Ajustes, para dizer o que tem lá.
const _settingsHints = <String, String>{
  'Sobre você': 'Seu nome e seu salário',
  'Financiamentos': 'Casa, carro e parcelas que faltam',
  'Resumo do mês': 'Para onde foi o dinheiro este mês',
  'Metas': 'Guarde dinheiro para um objetivo',
  'Alterar Tema': 'Cores do app, claras ou escuras',
  'Empresas': 'Contas de cada empresa, longe das suas',
  'Casas compartilhadas': 'Divida as contas com quem mora com você',
  'Compras pelas notificações':
      'Despesas montadas a partir dos avisos do banco',
  'Sugestões': 'Quantas ver, ou desligar',
  'Enviar sugestão ou bug': 'Conte um problema ou uma ideia',
  'Reserva de emergência': 'Dinheiro só para imprevistos',
  'Importar fatura do banco': 'Traga os gastos do arquivo do banco',
  'Apoiar o Spendle': 'Ajude a manter o app grátis',
  'Dados do apoio': 'Chave Pix e link de cartão',
  'Ajudar a melhorar o Spendle':
      'Estatísticas sem o seu nome, começa desligado',
  'Baixar meus dados': 'Um arquivo com tudo o que você lançou',
  'Política de privacidade': 'O que o Spendle guarda e por quê',
  'Termos de uso': 'As regras para usar o app',
  'Excluir a conta': 'Apaga a conta e os seus dados',
};

/// Grupos da aba Ajustes, na ordem da tela. Um item que não esteja em
/// nenhum grupo vai para "Mais", para nada sumir da tela. O grupo
/// Planejar só aparece na janela estreita do computador: no celular ele é
/// uma aba e no computador largo está no menu lateral. Os vales se
/// gerenciam na aba Vales (ou no carrinho do Início).
const settingsSections = <(String, List<String>)>[
  ('Apoio', ['Apoiar o Spendle']),
  (
    'Preferências',
    ['Sobre você', 'Alterar Tema', 'Idioma', 'Moeda', 'Sugestões'],
  ),
  (
    'Planejar',
    ['Metas', 'Reserva de emergência', 'Financiamentos', 'Resumo do mês'],
  ),
  ('Suas contas', ['Casas compartilhadas', 'Empresas']),
  ('Ferramentas', ['Compras pelas notificações', 'Importar fatura do banco']),
  ('Ajuda', ['Enviar sugestão ou bug']),
  (
    'Privacidade',
    [
      'Ajudar a melhorar o Spendle',
      'Baixar meus dados',
      'Política de privacidade',
      'Termos de uso',
      'Excluir a conta',
    ],
  ),
];

/// Grupos que viram uma linha só, abrindo uma tela com os itens. Assim a
/// lista principal fica curta e o que se usa pouco continua a um toque.
const _collapsedSections = {'Privacidade'};

/// Itens que ficam no fim, fora dos grupos: só o dono do app vê.
const _ownerOnly = {'Dados do apoio'};

/// Explicação curta de cada item; idioma e moeda mostram a escolha atual.
String? _hintFor(String label, {String? myName}) => switch (label) {
  'Sobre você' when myName != null => tr('Os outros veem: {0}', [myName]),
  'Idioma' => I18n.instance.language.nativeName,
  'Moeda' =>
    '${I18n.instance.currency.symbol} · ${tr(I18n.instance.currency.name)}',
  _ => _settingsHints[label],
};

/// Aba "Ajustes" do celular: os itens do menu da engrenagem numa tela, em
/// linhas com ícone e uma explicação curta, mais o tutorial e a versão.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = SpendleColors.of(context);
    // Assistir os dois faz a tela mostrar o apoio assim que eles chegam.
    ref.watch(isAppAdminProvider);
    ref.watch(supportInfoProvider);
    // O que já tem lugar próprio não se repete aqui: no computador largo, o
    // menu lateral; no celular, a aba Planejar. Na janela estreita do
    // computador não há nenhum dos dois, então tudo fica aqui.
    final elsewhere = isDesktopWide(context)
        ? desktopSidebarLabels
        : isMobileApp(context)
        ? planLabels
        : const <String>{};
    final items = settingsItems(
      context,
      ref,
    ).where((i) => !elsewhere.contains(i.$1)).toList();
    final version = ref.watch(appVersionProvider).value;
    final myName = ref.watch(authServiceProvider) != null
        ? myShownName(ref)
        : null;
    final signOut = items.where((i) => i.$1 == 'Sair da conta').firstOrNull;
    final owner = items.where((i) => _ownerOnly.contains(i.$1)).toList();
    final grouped = {for (final (_, labels) in settingsSections) ...labels};
    final rest = items
        .where(
          (i) =>
              i.$1 != 'Sair da conta' &&
              !_ownerOnly.contains(i.$1) &&
              !grouped.contains(i.$1),
        )
        .toList();
    final groups = [
      for (final (title, labels) in settingsSections)
        (title, [for (final l in labels) ...items.where((i) => i.$1 == l)]),
      ('Mais', rest),
    ].where((g) => g.$2.isNotEmpty);

    List<Widget> rowsOf(List<(String, SpendleIcons?, VoidCallback)> rows) => [
      for (final (label, icon, action) in rows)
        SettingsRow(
          label: label,
          hint: _hintFor(label, myName: myName),
          icon: icon,
          onTap: action,
        ),
    ];

    // O tutorial e as dicas entram no mesmo grupo "Ajuda".
    final tutorialRows = [
      SettingsRow(
        label: 'Ver o tutorial',
        hint: 'A apresentação do começo, de novo',
        icon: SpendleIcons.book,
        onTap: () => showWelcomeTour(context),
      ),
      SettingsRow(
        label: 'Mostrar as dicas de novo',
        hint: 'As dicas voltam a aparecer em cada tela',
        icon: SpendleIcons.sparkle,
        onTap: () async {
          await Tutorial.instance.load();
          await Tutorial.instance.resetTips();
          if (context.mounted) {
            ScaffoldMessenger.maybeOf(context)?.showSnackBar(
              SnackBar(content: Text(tr('As dicas vão aparecer de novo.'))),
            );
          }
        },
      ),
    ];

    Widget group(
      String title,
      List<(String, SpendleIcons?, VoidCallback)> rows,
    ) {
      // Um grupo recolhido com mais de um item vira uma linha que abre os
      // itens numa tela própria.
      if (_collapsedSections.contains(title) && rows.length > 1) {
        final labels = {for (final r in rows) r.$1};
        return SettingsGroup(
          children: [
            SettingsRow(
              label: 'Seus dados e a conta',
              hint: labels.contains('Excluir a conta')
                  ? 'Baixar os dados, ajudar o app, as regras e excluir a conta'
                  : 'Baixar os dados, ajudar o app e as regras',
              icon: SpendleIcons.shield,
              onTap: () => pushScreen(
                context,
                SettingsSubScreen(title: title, children: rowsOf(rows)),
              ),
            ),
          ],
        );
      }
      return SettingsGroup(
        children: [...rowsOf(rows), if (title == 'Ajuda') ...tutorialRows],
      );
    }

    final hasHelp = groups.any((g) => g.$1 == 'Ajuda');
    return SecondaryScreen(
      title: 'Ajustes',
      center: Text('Spendle', style: TextStyle(color: c.text, fontSize: 14)),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          for (final (i, (title, rows)) in groups.indexed) ...[
            if (i > 0) const SizedBox(height: 14),
            SettingsSection(title),
            group(title, rows),
          ],
          if (!hasHelp) ...[
            const SizedBox(height: 14),
            const SettingsSection('Ajuda'),
            SettingsGroup(children: tutorialRows),
          ],
          if (owner.isNotEmpty) ...[
            const SizedBox(height: 14),
            const SettingsSection('Só para você'),
            group('Só para você', owner),
          ],
          const SizedBox(height: 14),
          UpdateSettingsCard(version: version),
          if (signOut != null) ...[
            const SizedBox(height: 14),
            PillButton(
              label: signOut.$1,
              icon: signOut.$2,
              primary: false,
              onPressed: signOut.$3,
            ),
          ],
        ],
      ),
    );
  }
}

/// Tela de um grupo recolhido dos Ajustes (por exemplo, Privacidade).
class SettingsSubScreen extends StatelessWidget {
  const SettingsSubScreen({
    super.key,
    required this.title,
    required this.children,
  });

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return SecondaryScreen(
      title: title,
      center: Text('Spendle', style: TextStyle(color: c.text, fontSize: 14)),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [SettingsGroup(children: children)],
      ),
    );
  }
}

class SettingsSection extends StatelessWidget {
  const SettingsSection(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 6, bottom: 6),
    child: Text(
      tr(title),
      style: TextStyle(
        color: SpendleColors.of(context).text,
        fontWeight: FontWeight.w700,
        fontSize: 13,
      ),
    ),
  );
}

/// Bloco arredondado com linhas separadas por um fio.
class SettingsGroup extends StatelessWidget {
  const SettingsGroup({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return Material(
      color: c.fieldFill,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: c.fieldBorder, width: 1.2),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (final (i, child) in children.indexed) ...[
            if (i > 0)
              Divider(
                height: 1,
                thickness: 1,
                indent: 60,
                color: c.fieldBorder.withValues(alpha: 0.5),
              ),
            child,
          ],
        ],
      ),
    );
  }
}

class SettingsRow extends StatelessWidget {
  const SettingsRow({
    super.key,
    required this.label,
    required this.onTap,
    this.hint,
    this.icon,
  });

  final String label;
  final String? hint;
  final SpendleIcons? icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: c.mainButtons,
                borderRadius: BorderRadius.circular(11),
                border: c.edgeBorder(c.mainButtons),
              ),
              child: icon == null
                  ? null
                  : SpendleIcon(icon!, color: c.icons1, size: 18),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr(label),
                    style: TextStyle(
                      color: c.onField,
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                    ),
                  ),
                  if (hint != null)
                    Text(
                      tr(hint!),
                      style: TextStyle(
                        color: c.onField.withValues(alpha: 0.85),
                        fontSize: 12,
                      ),
                    ),
                ],
              ),
            ),
            SpendleIcon(
              SpendleIcons.openRightArrow,
              color: c.onField.withValues(alpha: 0.5),
              size: 14,
            ),
          ],
        ),
      ),
    );
  }
}
