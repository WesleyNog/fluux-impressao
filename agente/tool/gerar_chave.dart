// Gera o par de chaves que assina as versões publicadas. Uma vez só: trocar a chave exige reinstalar à mão o agente em
// todas as casas (as instaladas só aceitam a chave pública embutida nelas).
//
//   dart run tool/gerar_chave.dart <arquivo-da-semente>
//
// Grava a semente (o segredo, em base64) no arquivo, só legível pelo dono, e escreve na tela SÓ a chave pública.

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:fluux_impressao/src/atualizacao/manifesto.dart';

Future<void> main(List<String> args) async {
  final destino = File(args.single);
  if (destino.existsSync()) {
    stderr.writeln('Já existe ${destino.path}: não sobrescrevo uma chave.');
    exitCode = 2;
    return;
  }
  final aleatorio = Random.secure();
  final semente = List<int>.generate(32, (_) => aleatorio.nextInt(256));
  destino.parent.createSync(recursive: true);
  destino.writeAsStringSync(base64Encode(semente), flush: true);
  if (!Platform.isWindows) await Process.run('chmod', ['600', destino.path]);
  stdout.writeln(await Manifesto.chavePublicaDa(semente));
}
