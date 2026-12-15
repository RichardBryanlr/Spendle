// Pix "copia e cola" (BR Code) estático, montado no próprio aparelho a
// partir da chave, do nome e da cidade de quem recebe e do valor.
//
// O formato segue o Manual de Padrões para Iniciação do Pix do Banco
// Central (EMV QRCPS-MPM): cada campo é "ID (2 dígitos) + tamanho (2
// dígitos) + valor", e o final é um CRC16-CCITT de tudo o que vem antes.

/// Limites do BR Code: nome com até 25 letras e cidade com até 15.
const pixNameMax = 25;
const pixCityMax = 15;

/// Chave aleatória do Pix (EVP): um UUID, como
/// "123e4567-e12b-12d1-a456-426655440000". É a única chave que não mostra o
/// CPF, o telefone ou o e-mail de quem recebe.
final _randomKey = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
);

bool isRandomPixKey(String key) =>
    _randomKey.hasMatch(key.trim().toLowerCase());

/// Tira acentos e caracteres que alguns bancos não leem no QR Code.
String pixText(String text, int max) {
  const from = 'ÁÀÂÃÄÉÈÊËÍÌÎÏÓÒÔÕÖÚÙÛÜÇÑáàâãäéèêëíìîïóòôõöúùûüçñ';
  const to = 'AAAAAEEEEIIIIOOOOOUUUUCNaaaaaeeeeiiiiooooouuuucn';
  final buffer = StringBuffer();
  for (final ch in text.trim().split('')) {
    final i = from.indexOf(ch);
    final plain = i >= 0 ? to[i] : ch;
    if (RegExp(r'[A-Za-z0-9 .\-]').hasMatch(plain)) buffer.write(plain);
  }
  final clean = buffer.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  return clean.length > max ? clean.substring(0, max).trimRight() : clean;
}

String _field(String id, String value) =>
    '$id${value.length.toString().padLeft(2, '0')}$value';

/// CRC16-CCITT (polinômio 0x1021, início 0xFFFF), em 4 dígitos hexadecimais.
String pixCrc16(String data) {
  var crc = 0xFFFF;
  for (final byte in data.codeUnits) {
    crc ^= byte << 8;
    for (var i = 0; i < 8; i++) {
      crc = (crc & 0x8000) != 0 ? ((crc << 1) ^ 0x1021) : (crc << 1);
      crc &= 0xFFFF;
    }
  }
  return crc.toRadixString(16).toUpperCase().padLeft(4, '0');
}

/// Código Pix copia e cola. [amountCents] null deixa quem paga digitar o
/// valor no banco.
String pixPayload({
  required String key,
  required String name,
  required String city,
  int? amountCents,
  String txid = '***',
}) {
  final account = _field('00', 'br.gov.bcb.pix') + _field('01', key.trim());
  final buffer = StringBuffer()
    ..write(_field('00', '01'))
    ..write(_field('26', account))
    ..write(_field('52', '0000'))
    ..write(_field('53', '986'));
  if (amountCents != null && amountCents > 0) {
    final reais = amountCents ~/ 100;
    final cents = (amountCents % 100).toString().padLeft(2, '0');
    buffer.write(_field('54', '$reais.$cents'));
  }
  buffer
    ..write(_field('58', 'BR'))
    ..write(_field('59', pixText(name, pixNameMax)))
    ..write(_field('60', pixText(city, pixCityMax)))
    ..write(_field('62', _field('05', txid)))
    ..write('6304');
  final body = buffer.toString();
  return '$body${pixCrc16(body)}';
}
