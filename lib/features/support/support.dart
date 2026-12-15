import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/i18n.dart';
import '../../core/money.dart';
import '../../core/pix.dart';
import '../../data/repositories/support_repository.dart';
import '../../state/providers.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/secondary_screen.dart';
import '../../ui/widgets/spendle_widgets.dart';

/// Dados do apoio (chave Pix, nome, cidade, link de cartão). Vazio quando
/// ninguém preencheu ou a migração 0012 ainda não foi rodada.
final supportInfoProvider = FutureProvider<SupportInfo>((ref) async {
  try {
    return await ref.watch(repositoryProvider).support.load();
  } catch (_) {
    return const SupportInfo();
  }
});

/// true só para a conta do dono do app (tabela app_admins).
final isAppAdminProvider = FutureProvider<bool>((ref) async {
  try {
    return await ref.watch(repositoryProvider).support.isAdmin();
  } catch (_) {
    return false;
  }
});

/// Valores prontos do painel de apoio, em centavos.
const supportAmounts = [500, 1000, 2500];

/// O Pix é sempre em reais, seja qual for a moeda escolhida no app.
/// "R$ 10" nos botões de valor (sem centavos quando é redondo).
String formatBrl(int cents) => _brl(cents, cents % 100 == 0 ? 0 : 2);

/// "R$ 10,00" na tela do Pix.
String formatBrlFull(int cents) => _brl(cents, 2);

String _brl(int cents, int decimals) => NumberFormat.currency(
  locale: 'pt_BR',
  symbol: r'R$',
  decimalDigits: decimals,
).format(cents / 100).replaceAll('\u00a0', ' ');

/// Abre o painel "Apoiar o Spendle": escolher o valor e o jeito de pagar.
/// Ao escolher o Pix, abre a tela com o QR Code.
Future<void> showSupportSheet(BuildContext context) async {
  final choice = await showSpendleDialog<(SupportInfo, int)>(
    context,
    builder: (_) => const SupportSheet(),
  );
  if (choice == null || !context.mounted) return;
  final (info, cents) = choice;
  await pushScreen(context, PixSupportScreen(info: info, cents: cents));
}

class SupportSheet extends ConsumerStatefulWidget {
  const SupportSheet({super.key});

  @override
  ConsumerState<SupportSheet> createState() => _SupportSheetState();
}

class _SupportSheetState extends ConsumerState<SupportSheet> {
  int? _amount = 1000;
  final _other = TextEditingController();

  @override
  void dispose() {
    _other.dispose();
    super.dispose();
  }

  int get _cents => _amount ?? parseCents(_other.text);

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final info = ref.watch(supportInfoProvider).value ?? const SupportInfo();
    final admin = ref.watch(isAppAdminProvider).value ?? false;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Container(
            width: 56,
            height: 56,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: c.mainButtons,
              shape: BoxShape.circle,
            ),
            child: SpendleIcon(SpendleIcons.heart, color: c.icons1, size: 26),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          tr('Apoiar o Spendle'),
          textAlign: TextAlign.center,
          style: TextStyle(
            color: c.text,
            fontSize: 20,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          tr(
            'O Spendle é e continua grátis. Se ele te ajuda, qualquer valor '
            'ajuda a manter.',
          ),
          textAlign: TextAlign.center,
          style: TextStyle(color: c.text, fontSize: 13.5, height: 1.35),
        ),
        const SizedBox(height: 18),
        if (info.isEmpty)
          _NotReady(admin: admin)
        else ...[
          Row(
            children: [
              for (final (i, value) in supportAmounts.indexed) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(
                  child: _AmountChip(
                    label: formatBrl(value),
                    selected: _amount == value,
                    onTap: () => setState(() => _amount = value),
                  ),
                ),
              ],
              const SizedBox(width: 8),
              Expanded(
                child: _AmountChip(
                  label: tr('Outro'),
                  selected: _amount == null,
                  onTap: () => setState(() => _amount = null),
                ),
              ),
            ],
          ),
          if (_amount == null) ...[
            const SizedBox(height: 12),
            PillTextField(
              controller: _other,
              autofocus: true,
              hint: tr('Valor em reais'),
              keyboardType: TextInputType.number,
              inputFormatters: [MoneyInputFormatter()],
              onChanged: (_) => setState(() {}),
            ),
          ],
          const SizedBox(height: 16),
          if (info.hasPix)
            PillButton(
              label: 'Apoiar com Pix',
              icon: SpendleIcons.pix,
              height: 46,
              fontSize: 16,
              bold: true,
              onPressed: _cents <= 0
                  ? null
                  : () => Navigator.of(context).pop((info, _cents)),
            ),
          if (info.hasPix && info.hasCard) const SizedBox(height: 10),
          if (info.hasCard)
            PillButton(
              label: 'Apoiar com cartão',
              icon: SpendleIcons.card,
              primary: false,
              height: 46,
              fontSize: 15,
              onPressed: () => launchUrl(
                Uri.parse(info.cardLink.trim()),
                mode: LaunchMode.externalApplication,
              ),
            ),
          const SizedBox(height: 14),
          Text(
            tr('Nada muda no app para quem não apoia.'),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: c.text.withValues(alpha: 0.8),
              fontSize: 12.5,
            ),
          ),
        ],
        const SizedBox(height: 4),
      ],
    );
  }
}

class _NotReady extends StatelessWidget {
  const _NotReady({required this.admin});

  final bool admin;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: c.fieldFill,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: c.fieldBorder),
      ),
      child: Text(
        admin
            ? tr(
                'Preencha os Dados do apoio, em Ajustes, para abrir o apoio '
                'por Pix.',
              )
            : tr(
                'O apoio ainda não está aberto. Obrigado pela vontade de '
                'ajudar!',
              ),
        textAlign: TextAlign.center,
        style: TextStyle(color: c.onField, fontSize: 13.5, height: 1.35),
      ),
    );
  }
}

class _AmountChip extends StatelessWidget {
  const _AmountChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? c.mainButtons : Colors.transparent,
        shape: StadiumBorder(
          side: BorderSide(
            color: selected ? c.mainButtons : c.fieldBorder,
            width: 1.4,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: 44,
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Text(
                    label,
                    style: TextStyle(
                      color: selected ? c.icons1 : c.text,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Tela "Apoiar com Pix": QR Code e código copia e cola com o valor.
class PixSupportScreen extends StatefulWidget {
  const PixSupportScreen({super.key, required this.info, required this.cents});

  final SupportInfo info;
  final int cents;

  @override
  State<PixSupportScreen> createState() => _PixSupportScreenState();
}

class _PixSupportScreenState extends State<PixSupportScreen> {
  bool _copied = false;

  late final String _code = pixPayload(
    key: widget.info.pixKey,
    name: widget.info.pixName,
    city: widget.info.pixCity,
    amountCents: widget.cents,
  );

  Future<void> _copy(String text, String message) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(tr(message))));
  }

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return SecondaryScreen(
      title: 'Apoiar com Pix',
      center: Text('Spendle', style: TextStyle(color: c.text, fontSize: 14)),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          Text(
            formatBrlFull(widget.cents),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: c.text,
              fontSize: 30,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 16),
          Center(
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                // O QR Code fica sempre preto no branco, para qualquer banco ler.
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
              ),
              child: QrImageView(
                data: _code,
                size: 210,
                padding: EdgeInsets.zero,
                backgroundColor: Colors.white,
                eyeStyle: const QrEyeStyle(
                  eyeShape: QrEyeShape.square,
                  color: Color(0xFF1B2414),
                ),
                dataModuleStyle: const QrDataModuleStyle(
                  dataModuleShape: QrDataModuleShape.square,
                  color: Color(0xFF1B2414),
                ),
                semanticsLabel: tr('QR Code do Pix'),
              ),
            ),
          ),
          const SizedBox(height: 18),
          PillButton(
            label: _copied ? 'Código copiado' : 'Copiar código Pix',
            icon: _copied ? SpendleIcons.check : SpendleIcons.copy,
            primary: false,
            height: 44,
            fontSize: 15,
            onPressed: () async {
              await _copy(_code, 'Código Pix copiado.');
              if (mounted) setState(() => _copied = true);
            },
          ),
          const SizedBox(height: 8),
          Text(
            tr('Cole no app do seu banco para pagar.'),
            textAlign: TextAlign.center,
            style: TextStyle(color: c.text, fontSize: 13),
          ),
          TextButton(
            onPressed: () =>
                _copy(widget.info.pixKey.trim(), 'Chave Pix copiada.'),
            child: Text(
              tr('Prefere digitar o valor? Copiar só a chave'),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: c.text.withValues(alpha: 0.8),
                fontSize: 12.5,
                decoration: TextDecoration.underline,
              ),
            ),
          ),
          if (_copied) ...[const SizedBox(height: 10), _ThanksCard()],
          const SizedBox(height: 14),
          Center(
            child: TextButton(
              onPressed: () => Navigator.of(context).maybePop(),
              child: Text(
                tr('Voltar aos Ajustes'),
                style: TextStyle(
                  color: c.text,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ThanksCard extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      decoration: BoxDecoration(
        color: c.mainButtons,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        children: [
          Container(
            width: 46,
            height: 46,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: c.icons1, shape: BoxShape.circle),
            child: SpendleIcon(
              SpendleIcons.heart,
              color: c.mainButtons,
              size: 22,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            tr('Obrigado pelo apoio!'),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: c.icons1,
              fontSize: 20,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            tr('Isso ajuda o Spendle a continuar grátis.'),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: SpendleColors.readableOn(Colors.white, c.mainButtons),
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }
}

/// Tela "Dados do apoio": só o dono do app vê e altera.
class SupportAdminScreen extends ConsumerStatefulWidget {
  const SupportAdminScreen({super.key});

  @override
  ConsumerState<SupportAdminScreen> createState() => _SupportAdminState();
}

class _SupportAdminState extends ConsumerState<SupportAdminScreen> {
  final _key = TextEditingController();
  final _name = TextEditingController();
  final _city = TextEditingController();
  final _card = TextEditingController();
  bool _loaded = false;
  bool _tried = false;
  bool _saving = false;

  @override
  void dispose() {
    for (final c in [_key, _name, _city, _card]) {
      c.dispose();
    }
    super.dispose();
  }

  void _fill(SupportInfo info) {
    if (_loaded) return;
    _loaded = true;
    _key.text = info.pixKey;
    _name.text = info.pixName;
    _city.text = info.pixCity;
    _card.text = info.cardLink;
  }

  String? get _keyError {
    final key = _key.text.trim();
    if (key.isEmpty) return _tried ? 'Preencha a chave Pix.' : null;
    if (!isRandomPixKey(key)) {
      return 'Use a chave aleatória. CPF e telefone ficariam visíveis.';
    }
    return null;
  }

  String? get _cardError {
    final link = _card.text.trim();
    if (link.isEmpty || isSupportLink(link)) return null;
    return 'O link precisa começar com https://';
  }

  bool get _valid =>
      _key.text.trim().isNotEmpty &&
      isRandomPixKey(_key.text) &&
      _name.text.trim().isNotEmpty &&
      _city.text.trim().isNotEmpty &&
      _cardError == null;

  Future<void> _save() async {
    setState(() => _tried = true);
    if (!_valid) return;
    setState(() => _saving = true);
    final info = SupportInfo(
      pixKey: _key.text.trim().toLowerCase(),
      pixName: _name.text,
      pixCity: _city.text,
      cardLink: _card.text,
    );
    await runGuarded(context, () async {
      await ref.read(repositoryProvider).support.save(info);
      ref.invalidate(supportInfoProvider);
      if (mounted) {
        ScaffoldMessenger.maybeOf(
          context,
        )?.showSnackBar(SnackBar(content: Text(tr('Dados do apoio salvos.'))));
      }
    });
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final admin = ref.watch(isAppAdminProvider);
    final info = ref.watch(supportInfoProvider);
    final ready = admin.hasValue && info.hasValue;
    if (ready) _fill(info.requireValue);
    final Widget body;
    if (!ready) {
      body = const Center(child: CircularProgressIndicator());
    } else if (admin.requireValue != true) {
      body = Padding(
        padding: const EdgeInsets.only(top: 24),
        child: Text(
          tr('Só a conta do dono do app abre esta tela.'),
          textAlign: TextAlign.center,
          style: TextStyle(color: c.text, fontSize: 14),
        ),
      );
    } else {
      body = ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          Text(
            tr(
              'Ficam no seu Supabase, não no código do app. Só você vê e '
              'altera esta tela.',
            ),
            textAlign: TextAlign.center,
            style: TextStyle(color: c.text, fontSize: 13.5, height: 1.35),
          ),
          const SizedBox(height: 18),
          const FieldLabel('Chave Pix aleatória'),
          _Field(
            controller: _key,
            hint: 'Chave aleatória do seu banco',
            error: _keyError,
            onChanged: () => setState(() {}),
          ),
          const SizedBox(height: 14),
          const FieldLabel('Nome que aparece no Pix'),
          _Field(
            controller: _name,
            hint: 'Seu nome, até 25 letras',
            maxLength: pixNameMax,
            error: _tried && _name.text.trim().isEmpty
                ? 'Preencha o nome.'
                : null,
            onChanged: () => setState(() {}),
          ),
          const SizedBox(height: 14),
          const FieldLabel('Cidade'),
          _Field(
            controller: _city,
            hint: 'Sua cidade',
            maxLength: pixCityMax,
            error: _tried && _city.text.trim().isEmpty
                ? 'Preencha a cidade.'
                : null,
            onChanged: () => setState(() {}),
          ),
          const SizedBox(height: 14),
          const FieldLabel('Link para cartão (opcional)'),
          _Field(
            controller: _card,
            hint: 'Link de pagamento com cartão',
            keyboardType: TextInputType.url,
            error: _cardError,
            onChanged: () => setState(() {}),
          ),
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: c.fieldFill,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              children: [
                SpendleIcon(
                  SpendleIcons.shield,
                  color: c.mainButtons,
                  size: 20,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    tr(
                      'Quem apoia vê só o que todo Pix mostra: a chave, o '
                      'nome e a cidade.',
                    ),
                    style: TextStyle(color: c.onField, fontSize: 13),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          PillButton(
            label: _saving ? 'Salvando...' : 'Salvar',
            height: 46,
            fontSize: 16,
            bold: true,
            onPressed: _saving ? null : _save,
          ),
        ],
      );
    }
    return SecondaryScreen(
      title: 'Dados do apoio',
      center: Text('Spendle', style: TextStyle(color: c.text, fontSize: 14)),
      body: body,
    );
  }
}

class _Field extends StatelessWidget {
  const _Field({
    required this.controller,
    required this.hint,
    required this.onChanged,
    this.error,
    this.maxLength,
    this.keyboardType,
  });

  final TextEditingController controller;
  final String hint;
  final String? error;
  final int? maxLength;
  final TextInputType? keyboardType;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      PillTextField(
        controller: controller,
        hint: tr(hint),
        textAlign: TextAlign.start,
        keyboardType: keyboardType,
        error: error != null,
        inputFormatters: [
          if (maxLength != null) LengthLimitingTextInputFormatter(maxLength),
        ],
        onChanged: (_) => onChanged(),
      ),
      if (error != null)
        Padding(
          padding: const EdgeInsets.only(left: 10, top: 6),
          child: Text(
            tr(error!),
            style: TextStyle(
              color: SpendleColors.of(context).brightness == Brightness.dark
                  ? SpendleColors.dangerBg
                  : SpendleColors.dangerText,
              fontSize: 12.5,
            ),
          ),
        ),
    ],
  );
}
