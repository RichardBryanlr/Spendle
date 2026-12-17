/// "Sobre você": o nome, o salário bruto e o líquido, perguntados uma vez
/// logo no início e depois em Ajustes. O app usa o líquido no saldo do mês,
/// o bruto nas férias e no 13º, e o nome nas casas e metas.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/i18n.dart';
import '../../core/money.dart';
import '../../data/models/models.dart';
import '../../state/providers.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/form_help.dart';
import '../../ui/widgets/spendle_widgets.dart';
import '../auth/auth.dart';
import '../tutorial/tab_intro.dart' show tabIntroOpen;
import '../tutorial/tutorial.dart';
import 'people_names.dart';

/// O que a pessoa respondeu.
typedef AboutYou = ({String? name, int grossCents, int netCents});

/// Os Ajustes da pessoa, lidos direto da tabela quando nenhuma tela está
/// mostrando o salário (o provider parado não chega a carregar).
Future<UserSettings> _currentSettings(WidgetRef ref) async {
  final loaded = ref.read(settingsProvider).value;
  if (loaded != null) return loaded;
  final userId = ref.read(userIdProvider);
  try {
    final rows = await ref
        .read(repositoryProvider)
        .settings
        .watchAll()
        .first
        .timeout(const Duration(seconds: 5));
    return rows.isEmpty ? UserSettings(id: userId) : rows.first;
  } catch (_) {
    return UserSettings(id: userId);
  }
}

/// Na primeira abertura (depois da apresentação do Início), pergunta o que
/// ainda falta. Abre uma vez só neste aparelho; depois fica em Ajustes.
Future<void> showAboutYouIfNeeded(BuildContext context, WidgetRef ref) async {
  final tutorial = Tutorial.instance;
  await tutorial.load();
  if (!tutorial.loaded || tutorial.aboutYouSeen || tabIntroOpen) return;
  if (!context.mounted) return;
  final settings = await _currentSettings(ref);
  final signedIn = ref.read(authServiceProvider) != null;
  final hasName = signedIn && (await myChosenName(ref)).isNotEmpty;
  final missing =
      (settings.grossSalaryCents ?? 0) <= 0 ||
      settings.salaryCents <= 0 ||
      (signedIn && !hasName);
  if (!missing) {
    await tutorial.markAboutYouSeen();
    return;
  }
  if (!context.mounted || tutorial.aboutYouSeen) return;
  // Marca antes de abrir: se o app fechar com o diálogo aberto, não insiste.
  // As dicas da tela inicial ficam para a próxima abertura.
  tutorial.noteIntroShown();
  await tutorial.markAboutYouSeen();
  if (!context.mounted) return;
  await showAboutYou(context, ref, firstTime: true);
}

/// Ajustes > Sobre você (e a pergunta do início).
Future<void> showAboutYou(
  BuildContext context,
  WidgetRef ref, {
  bool firstTime = false,
}) async {
  final settings = await _currentSettings(ref);
  final signedIn = ref.read(authServiceProvider) != null;
  final name = signedIn ? await myDefaultName(ref) : null;
  if (!context.mounted) return;
  final result = await showSpendleDialog<AboutYou>(
    context,
    width: 420,
    builder: (_) => AboutYouForm(
      name: name,
      grossCents: settings.grossSalaryCents ?? 0,
      netCents: settings.salaryCents,
      firstTime: firstTime,
    ),
  );
  if (result == null || !context.mounted) return;
  await runGuarded(context, () => saveAboutYou(ref, result));
}

/// Grava as respostas: o líquido e o bruto em Ajustes e o nome nas casas e
/// metas. O bruto vai numa gravação separada: sem a migração 0025 o servidor
/// recusa só ele, e o líquido fica salvo.
Future<void> saveAboutYou(WidgetRef ref, AboutYou answer) async {
  final repo = ref.read(repositoryProvider);
  final before = await _currentSettings(ref);
  var saved = before;
  if (before.salaryCents != answer.netCents) {
    saved = before.copyWith(salaryCents: answer.netCents);
    await repo.settings.upsert(saved);
  }
  if ((before.grossSalaryCents ?? 0) != answer.grossCents) {
    await repo.settings.upsert(
      saved.copyWith(grossSalaryCents: answer.grossCents),
    );
  }
  final name = answer.name?.trim() ?? '';
  if (name.isNotEmpty && name != await myDefaultName(ref)) {
    await saveMyName(ref, name);
  }
}

/// O formulário: nome (só com conta), salário bruto e salário líquido.
class AboutYouForm extends StatefulWidget {
  const AboutYouForm({
    super.key,
    required this.name,
    required this.grossCents,
    required this.netCents,
    this.firstTime = false,
  });

  /// Nulo sem conta: sem casas nem metas, o nome não aparece para ninguém.
  final String? name;
  final int grossCents;
  final int netCents;

  /// Na primeira abertura o botão de sair diz "Agora não".
  final bool firstTime;

  @override
  State<AboutYouForm> createState() => _AboutYouFormState();
}

class _AboutYouFormState extends State<AboutYouForm> {
  late final _name = TextEditingController(text: widget.name ?? '');
  late final _gross = TextEditingController(
    text: widget.grossCents > 0 ? formatCents(widget.grossCents) : '',
  );
  late final _net = TextEditingController(
    text: widget.netCents > 0 ? formatCents(widget.netCents) : '',
  );

  @override
  void dispose() {
    _name.dispose();
    _gross.dispose();
    _net.dispose();
    super.dispose();
  }

  int _cents(TextEditingController c) =>
      c.text.trim().isEmpty ? 0 : parseCents(c.text);

  void _save() => Navigator.of(context).pop<AboutYou>((
    name: widget.name == null ? null : _name.text.trim(),
    grossCents: _cents(_gross),
    netCents: _cents(_net),
  ));

  Widget _money(String label, TextEditingController c, String info) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      InfoLabel(label, info: info),
      PillTextField(
        controller: c,
        hint: formatCents(0),
        keyboardType: TextInputType.number,
        inputFormatters: [MoneyInputFormatter()],
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    const gap = SizedBox(height: 14);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DialogLabel(tr('Sobre você')),
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(
            tr(
              'O Spendle usa isso para preencher as contas por você. Dá para mudar depois em Ajustes.',
            ),
            textAlign: TextAlign.center,
            style: TextStyle(color: c.muted, fontSize: 12),
          ),
        ),
        if (widget.name != null) ...[
          InfoLabel(
            tr('Seu nome:'),
            info: tr(
              'É como você aparece para quem divide casas e metas com você.',
            ),
          ),
          PillTextField(controller: _name, hint: tr('Ex.: Gabriela')),
          gap,
        ],
        _money(
          tr('Salário bruto:'),
          _gross,
          tr(
            'O salário da carteira, antes dos descontos de INSS e Imposto de Renda. O app usa nas férias e no 13º.',
          ),
        ),
        gap,
        _money(
          tr('Salário líquido:'),
          _net,
          tr(
            'O que cai na sua conta num mês normal. O app usa na renda do mês.',
          ),
        ),
        DialogActions(
          okLabel: tr('Salvar'),
          cancelLabel: widget.firstTime ? tr('Agora não') : tr('Cancelar'),
          onOk: _save,
        ),
      ],
    );
  }
}
