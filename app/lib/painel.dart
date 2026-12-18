import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:fluux_impressao/fluux_impressao.dart';

import 'cores.dart';
import 'tela.dart';

/// O painel do clique no ícone (pedido do dono em 18/12/2026), no lugar da janela inteira: o estado, a impressora, o
/// último cupom e a atualização, com o "Abrir o Fluux Impressão" para a janela de sempre. Fecha com o clique fora
/// (quem cuida é o `main.dart`, pela perda de foco), com o Esc ou com outro clique no ícone.
class PainelDoAgente extends StatefulWidget {
  const PainelDoAgente({
    super.key,
    required this.estadoInicial,
    required this.estados,
    required this.abrirJanela,
    required this.sair,
    required this.fechar,
    this.atualizacaoInicial,
    this.atualizacoes,
    this.atualizarAgora,
    this.agora = DateTime.now,
  });

  final EstadoDoAgente estadoInicial;
  final Stream<EstadoDoAgente> estados;
  final VoidCallback abrirJanela;
  final VoidCallback sair;
  final VoidCallback fechar;
  final EstadoDaAtualizacao? atualizacaoInicial;
  final Stream<EstadoDaAtualizacao>? atualizacoes;
  final Future<void> Function()? atualizarAgora;
  final DateTime Function() agora;

  @override
  State<PainelDoAgente> createState() => _PainelDoAgenteState();
}

class _PainelDoAgenteState extends State<PainelDoAgente> {
  late EstadoDoAgente _estado = widget.estadoInicial;
  late EstadoDaAtualizacao? _atualizacao = widget.atualizacaoInicial;
  StreamSubscription<EstadoDoAgente>? _assinatura;
  StreamSubscription<EstadoDaAtualizacao>? _assinaturaDaAtualizacao;
  Timer? _relogio;

  @override
  void initState() {
    super.initState();
    _assinatura = widget.estados.listen((e) => setState(() => _estado = e));
    _assinaturaDaAtualizacao = widget.atualizacoes?.listen((e) => setState(() => _atualizacao = e));
    // O "há 12 s" anda sozinho.
    _relogio = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _assinatura?.cancel();
    _assinaturaDaAtualizacao?.cancel();
    _relogio?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final agora = widget.agora();
    final e = _estado;
    final a = _atualizacao;
    final cupom = e.ultimoCupom;
    final (fundo, tinta, ponto) = switch (grupoDe(e.situacao)) {
      Grupo.pronto => (Cores.sucessoSuave, Cores.sucessoTinta, Cores.sucesso),
      Grupo.atencao => (Cores.alertaSuave, Cores.alertaTinta, Cores.alerta),
      Grupo.parado => (Cores.afundado, Cores.tinta3, Cores.tinta4),
    };
    final temVersaoNova = a != null && (a.fase == FaseDaAtualizacao.pronta || a.fase == FaseDaAtualizacao.instalando);

    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): widget.fechar},
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: Cores.superficie,
          body: DecoratedBox(
            // A janela sem moldura: a borda desenha o painel.
            decoration: BoxDecoration(border: Border.all(color: Cores.borda)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Image.asset('assets/icones/bandeja-pronto.png', width: 22, height: 22),
                            const SizedBox(width: 10),
                            const Expanded(
                              child: Text(
                                'Fluux Impressão',
                                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                          decoration: BoxDecoration(color: fundo, borderRadius: BorderRadius.circular(10)),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(top: 5),
                                child: Container(
                                  width: 9,
                                  height: 9,
                                  decoration: BoxDecoration(color: ponto, shape: BoxShape.circle),
                                ),
                              ),
                              const SizedBox(width: 9),
                              Expanded(
                                child: Semantics(
                                  liveRegion: true,
                                  child: Text(
                                    e.situacao.frase,
                                    maxLines: 3,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: tinta,
                                      fontWeight: FontWeight.w600,
                                      fontSize: 13,
                                      height: 1.35,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),
                        _Linha('Impressora', e.impressora?.nome ?? 'ainda não recebida do Fluux'),
                        _Linha('Último cupom', cupom == null ? 'nenhum desde que abriu' : haQuanto(cupom, agora)),
                        _Linha(
                          'Impressos',
                          '${e.impressos} desde que abriu${e.falhas > 0 ? ' · ${e.falhas} com falha' : ''}',
                        ),
                        if (temVersaoNova) ...[
                          const SizedBox(height: 8),
                          _VersaoNova(atualizacao: a, atualizarAgora: widget.atualizarAgora),
                        ],
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                  child: OutlinedButton.icon(
                    onPressed: widget.abrirJanela,
                    icon: const Icon(Icons.open_in_new, size: 18),
                    label: const Text('Abrir o Fluux Impressão'),
                  ),
                ),
                const Divider(height: 9, color: Cores.borda),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 6, 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Versão ${a?.atual ?? versaoDoAgente}',
                          style: const TextStyle(fontSize: 12, color: Cores.tinta4),
                        ),
                      ),
                      TextButton(onPressed: widget.sair, child: const Text('Sair do agente')),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "Versão 0.3.1 disponível · Atualizar", numa linha: o cartão grande fica na janela.
class _VersaoNova extends StatelessWidget {
  const _VersaoNova({required this.atualizacao, required this.atualizarAgora});
  final EstadoDaAtualizacao atualizacao;
  final Future<void> Function()? atualizarAgora;

  @override
  Widget build(BuildContext context) {
    final instalando = atualizacao.fase == FaseDaAtualizacao.instalando;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
      decoration: BoxDecoration(color: Cores.estruturaSuave, borderRadius: BorderRadius.circular(10)),
      child: Row(
        children: [
          Expanded(
            child: Text(
              instalando ? 'Atualizando para a ${atualizacao.nova}…' : 'Versão ${atualizacao.nova} disponível',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Cores.estruturaSuaveTinta),
            ),
          ),
          if (!instalando)
            TextButton(
              style: TextButton.styleFrom(foregroundColor: Cores.estrutura),
              onPressed: atualizarAgora == null ? null : () => atualizarAgora!(),
              child: const Text('Atualizar agora'),
            ),
          if (instalando) const SizedBox(height: 40),
        ],
      ),
    );
  }
}

class _Linha extends StatelessWidget {
  const _Linha(this.rotulo, this.valor);
  final String rotulo;
  final String valor;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 96,
          child: Text(rotulo, style: const TextStyle(fontSize: 13, color: Cores.tinta3)),
        ),
        Expanded(
          child: Text(valor, style: const TextStyle(fontSize: 13, color: Cores.tinta)),
        ),
      ],
    ),
  );
}
