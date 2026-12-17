import 'dart:io';

/// Onde o agente guarda a configuração, o log, o estado e as confirmações pendentes. O app roda com o login do
/// Windows (IM7), então a pasta é a do usuário (`%LOCALAPPDATA%`): o token fica legível só por ele e pelos
/// administradores. `--dados` ou `FLUUX_IMPRESSAO_DADOS` trocam (o serviço do WinSW, que roda como outro usuário).
Directory pastaDeDados([String? escolhida]) {
  if (escolhida != null && escolhida.trim().isNotEmpty) return Directory(escolhida.trim());
  final doAmbiente = Platform.environment['FLUUX_IMPRESSAO_DADOS'];
  if (doAmbiente != null && doAmbiente.trim().isNotEmpty) return Directory(doAmbiente.trim());
  if (Platform.isWindows) {
    final local = Platform.environment['LOCALAPPDATA'];
    if (local != null && local.isNotEmpty) return Directory('$local\\FluuxImpressao');
  }
  return Directory('${Platform.environment['HOME'] ?? '.'}/.fluux-impressao');
}

class Arquivos {
  Arquivos(this.pasta);
  final Directory pasta;

  File _f(String nome) => File('${pasta.path}${Platform.pathSeparator}$nome');
  File get config => _f('config.json');
  File get estado => _f('estado.json');
  File get diario => _f('agente.log');
  File get acks => _f('confirmacoes-pendentes.json');
  File get trava => _f('agente.trava');
  File get atualizacao => _f('atualizacao.json');
  File get logDaInstalacao => _f('instalacao.log');
  Directory get atualizacoes => Directory('${pasta.path}${Platform.pathSeparator}atualizacoes');
}

/// Um agente por computador: dois puxariam a mesma fila e confundiriam o estado. Nulo = já há outro rodando. O
/// arquivo aberto segura a trava até o processo sair (o Windows a solta sozinho, mesmo num encerramento forçado).
RandomAccessFile? travarInstancia(File trava) {
  try {
    trava.parent.createSync(recursive: true);
    final f = trava.openSync(mode: FileMode.write);
    try {
      f.lockSync(FileLock.exclusive);
      return f;
    } on FileSystemException {
      f.closeSync();
      return null;
    }
  } on FileSystemException {
    return null;
  }
}
