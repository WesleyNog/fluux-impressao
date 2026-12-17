// O build (workflow do Windows) chama depois do Inno Setup: monta o versao.json do instalador e o assina com a semente
// do segredo FLUUX_IMPRESSAO_CHAVE_DE_ASSINATURA. Confere a assinatura com a chave pública embutida no agente antes de
// gravar: um segredo trocado publicaria uma versão que nenhum agente aceita.
//
//   dart run tool/assinar.dart <versao> <instalador.exe> <versao.json>

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:fluux_impressao/src/atualizacao/chave.dart';
import 'package:fluux_impressao/src/atualizacao/manifesto.dart';
import 'package:fluux_impressao/src/atualizacao/semver.dart';

Future<void> main(List<String> args) async {
  final versao = Versao.ler(args[0]);
  if (versao == null) return _falhar('versão que não vale: ${args[0]}');
  final instalador = File(args[1]);
  final nome = instalador.uri.pathSegments.last;
  if (!Manifesto.nomeDoArquivo.hasMatch(nome)) return _falhar('nome de instalador que não vale: $nome');
  final segredo = Platform.environment['FLUUX_IMPRESSAO_CHAVE_DE_ASSINATURA']?.trim() ?? '';
  if (segredo.isEmpty) return _falhar('falta o segredo FLUUX_IMPRESSAO_CHAVE_DE_ASSINATURA');
  final semente = base64Decode(segredo);
  if (semente.length != 32) return _falhar('o segredo não é uma semente Ed25519 (32 bytes em base64)');

  final bytes = instalador.readAsBytesSync();
  final manifesto = await Manifesto.assinar(
    semente: semente,
    versao: versao,
    arquivo: nome,
    tamanho: bytes.length,
    sha256: sha256.convert(bytes).toString(),
  );
  if (!await manifesto.assinaturaConfere(chavePublicaDasVersoes)) {
    return _falhar('a assinatura não confere com a chave pública do agente (lib/src/atualizacao/chave.dart): '
        'o segredo do GitHub não é o par dela');
  }
  File(args[2]).writeAsStringSync(const JsonEncoder.withIndent('  ').convert(manifesto.paraJson()));
  stdout.writeln('versao.json de $versao assinado (${bytes.length} bytes, sha256 ${manifesto.sha256})');
}

void _falhar(String motivo) {
  stderr.writeln(motivo);
  exitCode = 1;
}
