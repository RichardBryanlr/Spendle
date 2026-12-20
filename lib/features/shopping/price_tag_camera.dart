/// Câmera da etiqueta de preço: tira a foto, lê o texto no próprio celular
/// (sem internet) e entrega o que achou para [readPriceTag].
library;

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/i18n.dart';
import '../../data/friendly_error.dart';
import 'price_tag.dart';

/// Tira a foto da etiqueta e lê. null = a pessoa cancelou ou não deu para
/// ler (o aviso já aparece na tela).
Future<PriceTag?> scanPriceTag(BuildContext context) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final photo = await ImagePicker().pickImage(
    source: ImageSource.camera,
    maxWidth: 2000,
    imageQuality: 85,
  );
  if (photo == null) return null;
  final recognizer = TextRecognizer();
  try {
    final text = await recognizer.processImage(
      InputImage.fromFilePath(photo.path),
    );
    final tag = readPriceTag([
      for (final block in text.blocks)
        for (final line in block.lines)
          TagLine(
            line.text,
            height: line.boundingBox.height,
            top: line.boundingBox.top,
          ),
    ]);
    if (tag.priceCents == null) {
      messenger?.showSnackBar(
        SnackBar(
          content: Text(
            tr('Não achei o preço na foto. Chegue mais perto da etiqueta.'),
          ),
        ),
      );
    }
    return tag.isEmpty ? null : tag;
  } catch (e) {
    messenger?.showSnackBar(SnackBar(content: Text(friendlyError(e))));
    return null;
  } finally {
    await recognizer.close();
  }
}
