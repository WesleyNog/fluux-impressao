import 'dart:io';

import '../api.dart';
import 'arquivo.dart';
import 'rede.dart';
import 'spooler.dart';
import 'transporte.dart';

/// O transporte que o cadastro pede (o servidor diz como imprimir em toda resposta, IM4), ou o motivo de não dar.
({Transporte? transporte, String? erro}) escolherTransporte(ComoImprimir c) {
  switch (c.conexao) {
    case 'usb':
      final fila = c.filaWindows?.trim() ?? '';
      if (fila.isEmpty) return (transporte: null, erro: 'a impressora USB está sem o nome da fila do Windows no cadastro');
      return (transporte: TransporteSpooler(fila), erro: null);
    case 'rede':
      final endereco = c.endereco?.trim() ?? '';
      if (endereco.isEmpty) return (transporte: null, erro: 'a impressora de rede está sem o IP no cadastro');
      final porta = c.porta ?? 9100;
      if (porta < 1 || porta > 65535) return (transporte: null, erro: 'a porta da impressora de rede não vale: $porta');
      return (transporte: TransporteRede(endereco, porta), erro: null);
    case 'arquivo':
      final pasta = c.pasta?.trim() ?? '';
      final erro = conferirPasta(pasta);
      if (erro != null) return (transporte: null, erro: erro);
      return (transporte: TransporteArquivo(pasta), erro: null);
    default:
      return (transporte: null, erro: 'conexão desconhecida: ${c.conexao}');
  }
}

/// A pasta vem do servidor: só caminho absoluto e sem `..`. O agente escolhe o nome do arquivo (sempre `.prn`).
String? conferirPasta(String pasta) {
  if (pasta.isEmpty) return 'a impressora de teste está sem a pasta no cadastro';
  final absoluta = Platform.isWindows
      ? RegExp(r'^([A-Za-z]:[\\/]|\\\\)').hasMatch(pasta)
      : pasta.startsWith('/');
  if (!absoluta) return 'a pasta do cupom de teste precisa ser um caminho completo, como C:\\FluuxTeste: $pasta';
  if (pasta.split(RegExp(r'[\\/]')).contains('..')) return 'a pasta do cupom de teste não pode ter "..": $pasta';
  return null;
}
