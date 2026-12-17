import '../agente.dart';

/// As situações em que nenhum cupom está saindo nem esperando: atualizar não atrapalha ninguém.
const situacoesSemServico = {Situacao.ok, Situacao.semConfig, Situacao.desligado, Situacao.tokenRecusado};

/// Se o agente pode se atualizar sozinho agora: nunca no meio do serviço. Vale logo depois de o Windows abrir o agente
/// (no login, antes do 1º cupom) ou com o agente há [ocioso] sem imprimir, sem confirmação guardada e sem falha na
/// impressora (quem está mexendo nela não quer o agente sumindo). O botão "Atualizar agora" não passa por aqui.
bool podeAtualizarSozinho({
  required EstadoDoAgente agente,
  required DateTime abertoEm,
  required DateTime agora,
  bool peloInicioDoWindows = false,
  Duration ocioso = const Duration(minutes: 30),
  Duration janelaDoInicio = const Duration(minutes: 5),
}) {
  if (agente.acksGuardados > 0 || agente.situacao == Situacao.parado) return false;
  if (peloInicioDoWindows &&
      agente.ultimoCupom == null &&
      agente.situacao != Situacao.falhaNaImpressora &&
      agora.difference(abertoEm) < janelaDoInicio) {
    return true;
  }
  if (!situacoesSemServico.contains(agente.situacao)) return false;
  return agora.difference(agente.ultimoCupom ?? abertoEm) >= ocioso;
}
