@TestOn('!windows')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fluux_impressao/fluux_impressao.dart';
import 'package:test/test.dart';

import 'fluux_falso.dart';

/// O executável de verdade (o mesmo do serviço), com a configuração em disco, contra o Fluux falso: o cupom sai
/// como `.prn` na pasta que o servidor mandou, o Fluux recebe o ok e o Ctrl+C encerra limpo. Fora do Windows, porque
/// o teste manda o SIGINT.
void main() {
  test('o agente de console imprime na pasta, confirma e sai limpo no Ctrl+C', () async {
    final fluux = await FluuxFalso.subir();
    final dados = Directory.systemTemp.createTempSync('fluux_impressao_dados_');
    final saida = Directory.systemTemp.createTempSync('fluux_impressao_saida_');
    addTearDown(() async {
      await fluux.descer();
      dados.deleteSync(recursive: true);
      saida.deleteSync(recursive: true);
    });
    fluux.impressora = {...fluux.impressora, 'conexao': 'arquivo', 'pasta': saida.path};
    Config(url: fluux.url, token: FluuxFalso.tokenDoTeste).gravar(Arquivos(dados).config);

    final cupom = [0x1b, 0x40, ...latin1.encode('CLUBE DO FLUUX\n'), 0x1d, 0x56, 0x42, 0x00];
    fluux.enfileirar(idDoTeste(1), cupom);

    final processo = await Process.start(
      Platform.resolvedExecutable,
      ['run', 'bin/fluux_impressao.dart', '--dados', dados.path, '--console'],
    );
    final log = StringBuffer();
    processo.stdout.transform(utf8.decoder).listen(log.write);
    processo.stderr.transform(utf8.decoder).listen(log.write);

    final limite = DateTime.now().add(const Duration(seconds: 60));
    while (fluux.cupons[idDoTeste(1)]!.estado != 'impresso') {
      if (DateTime.now().isAfter(limite)) fail('o cupom não saiu em 60 s:\n$log');
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }

    final prn = saida.listSync().whereType<File>().where((f) => f.path.endsWith('.prn')).toList();
    expect(prn, hasLength(1));
    expect(prn.single.readAsBytesSync(), cupom);

    processo.kill(ProcessSignal.sigint);
    expect(await processo.exitCode.timeout(const Duration(seconds: 15)), 0, reason: '$log');
    expect(log.toString(), contains('impresso (tentativa 1)'));
    expect(log.toString(), contains('agente parado'));
    expect(fluux.pedidos.any((p) => p.caminho.endsWith('/ping')), isTrue);

    final estado = jsonDecode(Arquivos(dados).estado.readAsStringSync()) as Map;
    expect(estado['impressos'], 1);
    expect(estado['impressora'], containsPair('conexao', 'arquivo'));
    expect(Arquivos(dados).config.readAsStringSync(), contains(FluuxFalso.tokenDoTeste));
    expect(log.toString(), isNot(contains(FluuxFalso.tokenDoTeste)), reason: 'o token nunca vai para o log');
  }, timeout: const Timeout(Duration(minutes: 2)));
}
