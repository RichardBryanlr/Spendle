import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../core/money.dart';

/// Formata enquanto o usuário digita, como o campo do protótipo:
/// cada dígito entra pela direita (1 -> R$ 0,01, 12 -> R$ 0,12 ...).
class MoneyInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final text = formatCents(parseCents(newValue.text).abs());
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}

/// Campo de valor em reais. Lê e devolve centavos.
class MoneyField extends StatefulWidget {
  const MoneyField({
    super.key,
    required this.initialCents,
    required this.onChanged,
    this.label = 'Valor',
    this.autofocus = false,
  });

  final int initialCents;
  final ValueChanged<int> onChanged;
  final String label;
  final bool autofocus;

  @override
  State<MoneyField> createState() => _MoneyFieldState();
}

class _MoneyFieldState extends State<MoneyField> {
  late final TextEditingController _controller =
      TextEditingController(text: formatCents(widget.initialCents));

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: _controller,
      autofocus: widget.autofocus,
      keyboardType: TextInputType.number,
      inputFormatters: [MoneyInputFormatter()],
      decoration: InputDecoration(labelText: widget.label),
      onChanged: (text) => widget.onChanged(parseCents(text)),
    );
  }
}
