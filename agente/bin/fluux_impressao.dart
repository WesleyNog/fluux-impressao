// O agente sem janela: para o diagnóstico (`--console`, o log na tela) e para rodar como serviço pelo WinSW, quando
// o computador não fica logado (spec, IM7). No dia a dia quem roda é o app de bandeja, com o mesmo núcleo.
//
//   fluux_impressao                       roda o agente (o log vai para o arquivo)
//   fluux_impressao --console             roda o agente e mostra o log na tela
//   fluux_impressao configurar [--url U]  lê o token da entrada (nunca da linha de comando) e grava a configuração
//   fluux_impressao estado                mostra o estado.json
//   fluux_impressao --versao
//
//   --dados <pasta>                       outra pasta de dados (o serviço roda como outro usuário)

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fluux_impressao/fluux_impressao.dart';

Future<void> main(List<String> args) async {
  final dados = _valorDe(args, '--dados');
  final arquivos = Arquivos(pastaDeDados(dados));

  if (args.contains('--versao')) {
    stdout.writeln('Fluux Impressão $versaoDoAgente');
    return;
  }
  if (args.contains('configurar')) {
    exitCode = _configurar(arquivos, _valorDe(args, '--url'));
    return;
  }
  if (args.contains('estado')) {
    final f = arquivos.estado;
    stdout.writeln(f.existsSync() ? f.readAsStringSync() : 'sem estado ainda em ${f.path}');
    return;
  }

  final trava = travarInstancia(arquivos.trava);
  if (trava == null) {
    stderr.writeln('Já há um agente rodando neste computador (${arquivos.trava.path}).');
    exitCode = 3;
    return;
  }

  final diario = DiarioEmArquivo(arquivos.diario, espelho: args.contains('--console') ? stdout : null);
  final config = ConfigEmArquivo(arquivos.config, aoErrar: (e) => diario.anotar(e));
  final agente = Agente(
    lerConfig: config.ler,
    diario: diario,
    acks: AcksGuardados(arquivos.acks),
    arquivoDeEstado: arquivos.estado,
  );
  diario.anotar('dados em ${arquivos.pasta.path}');

  final sinais = <StreamSubscription<ProcessSignal>>[];
  void aoSinal(ProcessSignal s) {
    diario.anotar('recebi $s: encerrando');
    unawaited(agente.parar());
  }

  sinais.add(ProcessSignal.sigint.watch().listen(aoSinal));
  if (!Platform.isWindows) sinais.add(ProcessSignal.sigterm.watch().listen(aoSinal));

  await agente.rodar();
  for (final s in sinais) {
    await s.cancel();
  }
  trava.closeSync();
}

int _configurar(Arquivos arquivos, String? url) {
  stdout.write('Cole o token da impressora (flx_print_…) e aperte Enter: ');
  final lido = stdin.readLineSync(encoding: utf8)?.trim() ?? '';
  if (!formatoDoToken.hasMatch(lido)) {
    stderr.writeln('Esse não é um token de impressora do Fluux. Copie de novo em Configurações › Impressoras.');
    return 2;
  }
  final endereco = semBarraNoFim(url ?? urlPadrao);
  final erro = conferirUrl(endereco);
  if (erro != null) {
    stderr.writeln(erro);
    return 2;
  }
  Config(url: endereco, token: lido).gravar(arquivos.config);
  stdout.writeln('Configuração gravada em ${arquivos.config.path}.');
  return 0;
}

String? _valorDe(List<String> args, String nome) {
  final i = args.indexOf(nome);
  return i >= 0 && i + 1 < args.length ? args[i + 1] : null;
}
