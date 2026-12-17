import 'dart:io';

import 'atualizador.dart';

/// Os argumentos do instalador (Inno Setup) na atualização: em silêncio, fechando o agente se ele ainda estiver
/// aberto, e com `/REABRIR=1`, que faz o instalador abrir o agente no fim, com ou sem sucesso (ver o [Code] do
/// FluuxImpressao.iss). Assim a casa nunca fica sem o agente: o novo, ou o antigo se a instalação não terminou.
List<String> argumentosDoInstalador(String log) =>
    ['/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/CLOSEAPPLICATIONS', '/REABRIR=1', '/LOG=$log'];

/// Abre o instalador solto do agente: quem chama fecha o agente logo depois (o instalador força, se precisar). Sem a
/// janela do navegador no caminho, o Windows não marca o arquivo como baixado da internet, e o aviso do SmartScreen
/// não aparece.
Future<void> abrirOInstalador(File instalador, {required File log}) async {
  if (!Platform.isWindows) throw const ErroDaAtualizacao('a atualização só roda no Windows');
  await Process.start(instalador.path, argumentosDoInstalador(log.path), mode: ProcessStartMode.detached);
}
