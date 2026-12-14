import 'package:material_ui/material_ui.dart';

import 'money_field.dart';

/// Diálogo simples de nome + valor, reutilizado por avulsos e vales.
Future<(String, int)?> showNameValueDialog(
  BuildContext context, {
  required String title,
  required String name,
  required int cents,
}) {
  final nameController = TextEditingController(text: name);
  var value = cents;
  return showDialog<(String, int)>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 340,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameController,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Nome'),
            ),
            const SizedBox(height: 12),
            MoneyField(initialCents: cents, onChanged: (v) => value = v),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(
          onPressed: () => Navigator.pop(context, (nameController.text.trim(), value)),
          child: const Text('Salvar'),
        ),
      ],
    ),
  ).whenComplete(nameController.dispose);
}
