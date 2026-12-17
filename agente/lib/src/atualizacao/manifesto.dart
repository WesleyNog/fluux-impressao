import 'dart:convert';

import 'package:cryptography/cryptography.dart';

import 'semver.dart';

/// O `versao.json` de cada versão publicada: qual é, o instalador, o tamanho, o SHA-256 e a assinatura Ed25519 de tudo
/// isso. O agente só aceita o que a chave do build assinou: nem quem trocar o arquivo no GitHub, nem quem invadir o
/// Fluux, consegue fazer o caixa rodar outro programa.
class Manifesto {
  const Manifesto({
    required this.versao,
    required this.arquivo,
    required this.tamanho,
    required this.sha256,
    required this.assinatura,
  });

  final Versao versao;
  final String arquivo;
  final int tamanho;

  /// Em hexadecimal minúsculo.
  final String sha256;

  /// Em base64.
  final String assinatura;

  static const produto = 'fluux-impressao';
  static final nomeDoArquivo = RegExp(r'^FluuxImpressao-instalador-[0-9A-Za-z.+-]{5,40}\.exe$');
  static final _hex = RegExp(r'^[0-9a-f]{64}$');

  /// O que a assinatura cobre, numa ordem fixa.
  static String mensagem({required Versao versao, required String arquivo, required int tamanho, required String sha256}) =>
      '$produto\n$versao\n$arquivo\n$tamanho\n$sha256\n';

  String get mensagemAssinada => mensagem(versao: versao, arquivo: arquivo, tamanho: tamanho, sha256: sha256);

  /// Nulo com o motivo quando o JSON não serve. A assinatura é conferida à parte (`assinaturaConfere`).
  static ({Manifesto? manifesto, String? erro}) ler(Object? json) {
    if (json is! Map) return (manifesto: null, erro: 'o versao.json não é um objeto');
    if (json['produto'] != produto) return (manifesto: null, erro: 'o versao.json não é do Fluux Impressão');
    final versao = json['versao'] is String ? Versao.ler(json['versao'] as String) : null;
    if (versao == null) return (manifesto: null, erro: 'a versão do versao.json não vale');
    final arquivo = json['arquivo'];
    if (arquivo is! String || !nomeDoArquivo.hasMatch(arquivo)) {
      return (manifesto: null, erro: 'o nome do instalador do versao.json não vale');
    }
    final tamanho = json['tamanho'];
    if (tamanho is! int || tamanho < 1024 || tamanho > 300 * 1024 * 1024) {
      return (manifesto: null, erro: 'o tamanho do instalador do versao.json não vale');
    }
    final sha = json['sha256'];
    if (sha is! String || !_hex.hasMatch(sha)) return (manifesto: null, erro: 'o SHA-256 do versao.json não vale');
    final assinatura = json['assinatura'];
    if (assinatura is! String || assinatura.isEmpty) return (manifesto: null, erro: 'o versao.json não tem assinatura');
    return (
      manifesto: Manifesto(versao: versao, arquivo: arquivo, tamanho: tamanho, sha256: sha, assinatura: assinatura),
      erro: null,
    );
  }

  Map<String, Object?> paraJson() => {
        'produto': produto,
        'versao': '$versao',
        'arquivo': arquivo,
        'tamanho': tamanho,
        'sha256': sha256,
        'assinatura': assinatura,
      };

  /// Confere a assinatura com a chave pública (base64, 32 bytes). Qualquer defeito é "não confere".
  Future<bool> assinaturaConfere(String chavePublica) async {
    try {
      final chave = base64Decode(chavePublica);
      final sinal = base64Decode(assinatura);
      if (chave.length != 32 || sinal.length != 64) return false;
      return await Ed25519().verify(
        utf8.encode(mensagemAssinada),
        signature: Signature(sinal, publicKey: SimplePublicKey(chave, type: KeyPairType.ed25519)),
      );
    } catch (_) {
      return false;
    }
  }

  /// Monta e assina (só o build usa: a semente é o segredo do GitHub).
  static Future<Manifesto> assinar({
    required List<int> semente,
    required Versao versao,
    required String arquivo,
    required int tamanho,
    required String sha256,
  }) async {
    final par = await Ed25519().newKeyPairFromSeed(semente);
    final texto = mensagem(versao: versao, arquivo: arquivo, tamanho: tamanho, sha256: sha256);
    final sinal = await Ed25519().sign(utf8.encode(texto), keyPair: par);
    return Manifesto(
      versao: versao,
      arquivo: arquivo,
      tamanho: tamanho,
      sha256: sha256,
      assinatura: base64Encode(sinal.bytes),
    );
  }

  static Future<String> chavePublicaDa(List<int> semente) async {
    final par = await Ed25519().newKeyPairFromSeed(semente);
    return base64Encode((await par.extractPublicKey()).bytes);
  }
}
