// Um Fluux de mentira para abrir o app e o agente na mão, sem tocar em produção:
//
//   dart run tool/fluux_falso.dart <porta> <pasta-dos-cupons> [segundos-entre-cupons]
//
// Escreve na tela o token do teste. A cada N segundos põe um cupom na fila, com a conexão "arquivo" na pasta dada.

import 'dart:async';
import 'dart:io';

import '../test/fluux_falso.dart';

Future<void> main(List<String> args) async {
  final porta = int.parse(args[0]);
  final pasta = args[1];
  final intervalo = Duration(seconds: args.length > 2 ? int.parse(args[2]) : 20);
  final fluux = await FluuxFalso.subir(porta: porta);
  fluux.impressora = {...fluux.impressora, 'nome': 'Caixa (teste)', 'conexao': 'arquivo', 'pasta': pasta};
  stdout.writeln('Fluux falso em ${fluux.url}');
  stdout.writeln('token: ${FluuxFalso.tokenDoTeste}');
  var n = 0;
  Timer.periodic(intervalo, (_) {
    n++;
    fluux.enfileirar(idDoTeste(n), [0x1b, 0x40, ...'CUPOM DE TESTE $n\n\n\n'.codeUnits, 0x1d, 0x56, 0x42, 0x00]);
    stdout.writeln('cupom $n na fila');
  });
  Timer.periodic(const Duration(seconds: 5), (_) {
    final impressos = fluux.cupons.values.where((c) => c.estado == 'impresso').length;
    stdout.writeln('impressos: $impressos de ${fluux.cupons.length}');
  });
}
