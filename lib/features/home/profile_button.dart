import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/i18n.dart';
import '../../data/models/models.dart';
import '../../state/providers.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/spendle_widgets.dart';
import '../companies/companies_screen.dart';

/// Botão redondo do canto superior esquerdo da tela inicial: mostra o perfil
/// aberto (Pessoal, uma empresa ou uma casa) e abre a lista para trocar de
/// perfil ou criar uma empresa nova.
class ProfileButton extends ConsumerWidget {
  const ProfileButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = SpendleColors.of(context);
    final phone = isPhoneLayout(context);
    final house = ref.watch(activeHouseholdProvider);
    final company = house == null ? ref.watch(activeCompanyProvider) : null;
    final side = phone ? phoneTapTarget : 36.0;
    final name = house?.name ?? company?.name ?? tr('Pessoal');
    return Tooltip(
      message: tr('Perfil: {0}', [name]),
      child: Semantics(
        button: true,
        label: tr('Trocar de perfil'),
        child: Material(
          color: c.mainButtons,
          shape: CircleBorder(side: c.edgeSide(c.mainButtons)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: const ValueKey('botao-perfil'),
            onTap: () => showProfilePicker(context, ref),
            hoverColor: c.mainButtonsHover,
            child: SizedBox(
              width: side,
              height: side,
              child: Center(
                child: _ProfileMark(
                  house: house,
                  company: company,
                  color: c.icons1,
                  size: phone ? 18 : 16,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Pessoa (Pessoal), casa (casa) ou a inicial do nome (empresa), para
/// diferenciar uma empresa da outra.
class _ProfileMark extends StatelessWidget {
  const _ProfileMark({
    required this.house,
    required this.company,
    required this.color,
    required this.size,
  });

  final Household? house;
  final Company? company;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (house != null) {
      return SpendleIcon(SpendleIcons.house, color: color, size: size);
    }
    if (company == null) {
      return SpendleIcon(SpendleIcons.user, color: color, size: size);
    }
    return Text(
      initialOf(company!.name),
      style: TextStyle(
        color: color,
        fontSize: size + 1,
        fontWeight: FontWeight.bold,
        height: 1,
      ),
    );
  }
}

/// Primeira letra do nome, em maiúscula ("minha loja" vira "M").
String initialOf(String name) {
  final t = name.trim();
  if (t.isEmpty) return '?';
  return String.fromCharCode(t.runes.first).toUpperCase();
}

/// Lista de perfis: Pessoal, as empresas e as casas, com o aberto marcado,
/// e o botão para criar uma empresa nova. Os nomes quebram em duas linhas
/// em vez de serem cortados.
Future<void> showProfilePicker(BuildContext context, WidgetRef ref) async {
  final action = await showSpendleDialog<_Action>(
    context,
    width: 400,
    builder: (ctx) => const _ProfilePicker(),
  );
  if (action == null || !context.mounted) return;
  // Sem a tabela de empresas, a tela Empresas explica o que falta.
  if (action == _Action.manage || ref.read(companiesUnavailableProvider)) {
    await pushScreen(context, const CompaniesScreen());
  } else {
    await createCompany(context, ref);
  }
}

enum _Action { create, manage }

class _ProfilePicker extends ConsumerWidget {
  const _ProfilePicker();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = SpendleColors.of(context);
    final data = ref.watch(spendleDataProvider).value;
    final active =
        ref.watch(activeHouseholdProvider)?.id ??
        ref.watch(activeCompanyProvider)?.id;
    final companies = data?.companies ?? const <Company>[];
    final houses = data == null
        ? const <Household>[]
        : data.households
              .where(
                (h) => data.membersOf(h.id).any((m) => m.userId == data.userId),
              )
              .toList();

    void select(String? id) {
      ref.read(selectedSpaceProvider.notifier).select(id);
      ref.read(selectedCardProvider.notifier).select(null);
      Navigator.of(context).pop();
    }

    Widget row(String label, String? id, Widget mark, {String? hint}) {
      final selected = active == id;
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Material(
          color: selected ? c.mainButtons : c.window.withValues(alpha: 0.55),
          shape: StadiumBorder(
            side: BorderSide(
              color: c.edgeFor(c.mainButtons) ?? c.mainButtons,
              width: selected && c.edgeFor(c.mainButtons) == null ? 0 : 1,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => select(id),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 14, 8),
              child: Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: selected ? c.icons1 : c.mainButtons,
                    ),
                    child: mark,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          label,
                          maxLines: 2,
                          softWrap: true,
                          style: TextStyle(
                            color: selected ? c.icons1 : c.text,
                            fontSize: 14,
                            fontWeight: selected
                                ? FontWeight.bold
                                : FontWeight.w600,
                          ),
                        ),
                        if (hint != null)
                          Text(
                            hint,
                            style: TextStyle(
                              color: selected ? c.icons1 : c.text,
                              fontSize: 11,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (selected) ...[
                    const SizedBox(width: 8),
                    SpendleIcon(SpendleIcons.check, color: c.icons1, size: 16),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
    }

    Color markColor(String? id) => active == id ? c.mainButtons : c.icons1;
    Widget icon(SpendleIcons i, String? id) =>
        SpendleIcon(i, color: markColor(id), size: 15);
    Widget letter(String name, String id) => Text(
      initialOf(name),
      style: TextStyle(
        color: markColor(id),
        fontWeight: FontWeight.bold,
        fontSize: 15,
        height: 1,
      ),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DialogLabel(tr('Perfis')),
        Flexible(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.55,
            ),
            child: ListView(
              shrinkWrap: true,
              children: [
                row(tr('Pessoal'), null, icon(SpendleIcons.user, null)),
                for (final co in companies)
                  row(
                    co.name,
                    co.id,
                    letter(co.name, co.id),
                    hint: tr('Empresa'),
                  ),
                for (final h in houses)
                  row(
                    h.name,
                    h.id,
                    icon(SpendleIcons.house, h.id),
                    hint: tr('Casa compartilhada'),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        PillButton(
          label: tr('Nova empresa'),
          icon: SpendleIcons.plus,
          onPressed: () => Navigator.of(context).pop(_Action.create),
        ),
        if (companies.isNotEmpty) ...[
          const SizedBox(height: 8),
          PillButton(
            label: tr('Gerenciar empresas'),
            icon: SpendleIcons.briefcase,
            primary: false,
            onPressed: () => Navigator.of(context).pop(_Action.manage),
          ),
        ],
      ],
    );
  }
}
