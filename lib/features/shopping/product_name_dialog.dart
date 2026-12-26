import 'package:material_ui/material_ui.dart';

import '../../core/i18n.dart';
import '../../ui/theme/spendle_theme.dart';
import '../../ui/widgets/spendle_widgets.dart';
import 'price_tag.dart';

/// Janela do produto lido: abre assim que a câmera lê o código, com o campo
/// do nome já pronto para digitar. A busca do nome nas bases abertas roda
/// por trás ([lookup]) e preenche o campo quando chega, se a pessoa ainda
/// não digitou nada. Antes o app esperava a busca toda (até 8 segundos)
/// para só então abrir a janela.
Future<String?> showProductNameDialog(
  BuildContext context, {
  required String code,
  required Future<String?> lookup,
}) async => (await showProductNameDialogWithTag(
  context,
  code: code,
  lookup: lookup,
))?.name;

/// O nome escolhido e, quando veio da etiqueta, o que mais ela trouxe
/// (preço e preços por quantidade).
typedef ProductNameResult = ({String name, PriceTag? tag});

/// Igual a [showProductNameDialog], mas, quando as bases não acham o nome e
/// a pessoa não digitou nada, abre sozinha a câmera da etiqueta ([readTag])
/// e põe no campo o nome que ela leu, para conferir.
Future<ProductNameResult?> showProductNameDialogWithTag(
  BuildContext context, {
  required String code,
  required Future<String?> lookup,
  Future<PriceTag?> Function(BuildContext context)? readTag,
}) => showSpendleDialog<ProductNameResult>(
  context,
  builder: (ctx) =>
      ProductNameDialog(code: code, lookup: lookup, readTag: readTag),
);

class ProductNameDialog extends StatefulWidget {
  const ProductNameDialog({
    super.key,
    required this.code,
    required this.lookup,
    this.readTag,
  });

  final String code;
  final Future<String?> lookup;

  /// Lê a etiqueta da prateleira pela câmera. null = o aparelho não lê.
  final Future<PriceTag?> Function(BuildContext context)? readTag;

  @override
  State<ProductNameDialog> createState() => _ProductNameDialogState();
}

enum _Search { running, found, notFound }

class _ProductNameDialogState extends State<ProductNameDialog> {
  final _controller = TextEditingController();
  var _search = _Search.running;
  PriceTag? _tag;
  var _fromTag = false;

  @override
  void initState() {
    super.initState();
    widget.lookup.then(
      (name) {
        if (!mounted) return;
        final found = name != null && name.trim().isNotEmpty;
        setState(() {
          _search = found ? _Search.found : _Search.notFound;
          // O que a pessoa já digitou vale mais que o nome da base.
          if (found && _controller.text.trim().isEmpty) {
            _controller.text = name.trim();
          }
        });
        if (!found) _readTagIfEmpty();
      },
      onError: (Object _) {
        if (!mounted) return;
        setState(() => _search = _Search.notFound);
        _readTagIfEmpty();
      },
    );
  }

  // Sem nome nas bases e nada digitado: a etiqueta da prateleira tem o nome.
  void _readTagIfEmpty() {
    if (widget.readTag != null && _controller.text.trim().isEmpty) _readTag();
  }

  Future<void> _readTag() async {
    final read = widget.readTag;
    if (read == null) return;
    final tag = await read(context);
    if (!mounted || tag == null) return;
    setState(() {
      _tag = tag;
      final name = tag.name;
      if (name != null && name.trim().isNotEmpty) {
        _controller.text = name.trim();
        _fromTag = true;
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _ok() =>
      Navigator.of(context).pop((name: _controller.text.trim(), tag: _tag));

  @override
  Widget build(BuildContext context) {
    final c = SpendleColors.of(context);
    final details = switch (_search) {
      _Search.running => tr(
        'Procurando o nome do código {0}. Se souber, já pode digitar.',
        [widget.code],
      ),
      _Search.found => tr(
        'Achei o nome nas bases abertas de produtos. Confira e toque em Adicionar.',
      ),
      _Search.notFound when _fromTag => tr(
        'Peguei o nome da etiqueta, que costuma vir abreviado. Ajuste se quiser e toque em Adicionar.',
      ),
      _Search.notFound => tr(
        'Não achei o código {0} nas bases abertas de produtos. Da próxima vez que você ler esse código, o Spendle já sabe o nome.',
        [widget.code],
      ),
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DialogLabel(
          _search == _Search.notFound
              ? tr('Produto novo! Qual o nome?')
              : tr('Produto lido'),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (_search == _Search.running) ...[
                SizedBox.square(
                  dimension: 12,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: c.labelColor,
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Flexible(
                child: Text(
                  details,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: c.muted, fontSize: 12),
                ),
              ),
            ],
          ),
        ),
        PillTextField(
          controller: _controller,
          hint: tr('Ex.: Café Pilão 500g'),
          autofocus: true,
          onSubmitted: (_) => _ok(),
        ),
        if (_search == _Search.notFound && widget.readTag != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: OutlinedButton.icon(
              key: const ValueKey('nome-pela-etiqueta'),
              style: OutlinedButton.styleFrom(
                foregroundColor: c.text,
                side: BorderSide(color: c.fieldBorder),
                shape: const StadiumBorder(),
                padding: const EdgeInsets.symmetric(vertical: 12),
              ),
              icon: const Icon(Icons.photo_camera_outlined, size: 18),
              label: Text(tr('Ler o nome da etiqueta')),
              onPressed: _readTag,
            ),
          ),
        DialogActions(okLabel: tr('Adicionar'), onOk: _ok),
      ],
    );
  }
}
