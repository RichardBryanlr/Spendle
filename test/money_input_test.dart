import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendle/ui/widgets/spendle_widgets.dart';

String _norm(String s) => s.replaceAll(' ', ' ');

void main() {
  final f = MoneyInputFormatter();

  TextEditingValue type(TextEditingValue v, String ch, int cursor) {
    final text = v.text.substring(0, cursor) + ch + v.text.substring(cursor);
    return f.formatEditUpdate(
      v.copyWith(selection: TextSelection.collapsed(offset: cursor)),
      TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: cursor + ch.length),
      ),
    );
  }

  test('dígitos entram pela direita mesmo com cursor no meio', () {
    var v = const TextEditingValue(text: 'R\$ 0,00');
    for (final d in ['8', '5', '5', '0']) {
      v = type(v, d, 3); // cursor logo depois de "R$ "
    }
    expect(_norm(v.text), 'R\$ 85,50');
  });

  test('backspace remove o último dígito', () {
    const old = TextEditingValue(
      text: 'R\$ 85,50',
      selection: TextSelection.collapsed(offset: 8),
    );
    final v = f.formatEditUpdate(old, const TextEditingValue(text: 'R\$ 85,5'));
    expect(_norm(v.text), 'R\$ 8,55');
  });

  test('selecionar tudo e digitar substitui', () {
    const old = TextEditingValue(
      text: 'R\$ 85,50',
      selection: TextSelection(baseOffset: 0, extentOffset: 8),
    );
    final v = f.formatEditUpdate(
      old,
      const TextEditingValue(
        text: '7',
        selection: TextSelection.collapsed(offset: 1),
      ),
    );
    expect(_norm(v.text), 'R\$ 0,07');
  });
}
