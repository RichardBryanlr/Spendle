import 'package:supabase_flutter/supabase_flutter.dart';

/// Dados que aparecem para quem quer apoiar o Spendle: a chave Pix, o nome
/// e a cidade que todo Pix mostra, e o link do Ko-fi para quem apoia de
/// fora do Brasil (cartão ou PayPal).
///
/// Ficam no Supabase (tabela `support_settings`, migração 0012), nunca no
/// código: só a conta do dono do app (tabela `app_admins`) consegue alterar.
class SupportInfo {
  const SupportInfo({
    this.pixKey = '',
    this.pixName = '',
    this.pixCity = '',
    this.cardLink = '',
  });

  factory SupportInfo.fromMap(Map<String, dynamic> map) => SupportInfo(
    pixKey: (map['pix_key'] as String?) ?? '',
    pixName: (map['pix_name'] as String?) ?? '',
    pixCity: (map['pix_city'] as String?) ?? '',
    cardLink: (map['card_link'] as String?) ?? '',
  );

  final String pixKey;
  final String pixName;
  final String pixCity;
  final String cardLink;

  Map<String, dynamic> toMap() => {
    'id': 1,
    'pix_key': pixKey.trim(),
    'pix_name': pixName.trim(),
    'pix_city': pixCity.trim(),
    'card_link': kofiLink(cardLink).isEmpty
        ? cardLink.trim()
        : kofiLink(cardLink),
  };

  /// Tem o que o Pix precisa: chave, nome e cidade.
  bool get hasPix =>
      pixKey.trim().isNotEmpty &&
      pixName.trim().isNotEmpty &&
      pixCity.trim().isNotEmpty;

  /// Link do Ko-fi para o apoio de fora do Brasil. A coluna no banco
  /// continua `card_link`; só um link https do ko-fi.com vale.
  bool get hasKofi => isKofiLink(cardLink);

  bool get isEmpty => !hasPix && !hasKofi;
}

/// Link de uma página do Ko-fi: https, no ko-fi.com, com o nome da página.
bool isKofiLink(String link) => kofiLink(link).isNotEmpty;

/// [link] do jeito que fica salvo: o começo ("https://ko-fi.com") em letras
/// minúsculas. O teclado do celular costuma escrever "HTTPS://" com a
/// primeira letra maiúscula, e o banco só aceita "https://". Vazio quando
/// não é um link de página do Ko-fi.
String kofiLink(String link) {
  final uri = Uri.tryParse(link.trim());
  // O Uri já deixa o esquema e o site em minúsculas.
  if (uri == null || uri.scheme != 'https') return '';
  if (uri.userInfo.isNotEmpty || uri.hasPort) return '';
  if (uri.host != 'ko-fi.com' && uri.host != 'www.ko-fi.com') return '';
  final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
  return segments.isEmpty ? '' : uri.toString();
}

/// Leitura e gravação dos dados do apoio.
abstract class SupportRepository {
  /// Dados atuais, ou vazio quando ninguém preencheu ainda (ou a migração
  /// 0012 não foi rodada).
  Future<SupportInfo> load();

  /// true só para a conta do dono do app.
  Future<bool> isAdmin();

  Future<void> save(SupportInfo info);
}

class MemorySupportRepository implements SupportRepository {
  MemorySupportRepository({
    this.info = const SupportInfo(),
    this.admin = false,
  });

  SupportInfo info;
  bool admin;

  @override
  Future<SupportInfo> load() async => info;

  @override
  Future<bool> isAdmin() async => admin;

  @override
  Future<void> save(SupportInfo info) async {
    if (!admin) throw StateError('Só o dono do app altera os dados do apoio.');
    this.info = info;
  }
}

class SupabaseSupportRepository implements SupportRepository {
  SupabaseSupportRepository(this.client);

  final SupabaseClient client;

  @override
  Future<SupportInfo> load() async {
    final row = await client
        .from('support_settings')
        .select()
        .eq('id', 1)
        .maybeSingle();
    return row == null ? const SupportInfo() : SupportInfo.fromMap(row);
  }

  @override
  Future<bool> isAdmin() async {
    final result = await client.rpc('is_app_admin');
    return result == true;
  }

  @override
  Future<void> save(SupportInfo info) async {
    await client.from('support_settings').upsert(info.toMap());
  }
}
