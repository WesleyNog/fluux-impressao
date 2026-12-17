import 'dart:async';

import 'package:flutter/material.dart';
import 'package:fluux_impressao/fluux_impressao.dart';

import 'cores.dart';

/// Os três jeitos do ícone: tudo certo, alguém precisa olhar, ou parado de propósito.
enum Grupo { pronto, atencao, parado }

Grupo grupoDe(Situacao s) => switch (s) {
      Situacao.ok || Situacao.iniciando => Grupo.pronto,
      Situacao.desligado || Situacao.parado => Grupo.parado,
      _ => Grupo.atencao,
    };

String _dois(int n) => n.toString().padLeft(2, '0');
String horaCurta(DateTime t) => '${t.hour}h${_dois(t.minute)}';

/// "agora há pouco", "há 40 s", "há 3 min", "às 14h05" ou "em 16/12 às 14h05".
String haQuanto(DateTime t, DateTime agora) {
  final passou = agora.difference(t);
  if (passou.inSeconds < 10) return 'agora há pouco';
  if (passou.inSeconds < 60) return 'há ${passou.inSeconds} s';
  if (passou.inMinutes < 60) return 'há ${passou.inMinutes} min';
  final mesmoDia = t.year == agora.year && t.month == agora.month && t.day == agora.day;
  return mesmoDia ? 'às ${horaCurta(t)}' : 'em ${_dois(t.day)}/${_dois(t.month)} às ${horaCurta(t)}';
}

String descreverConexao(ComoImprimir c) => switch (c.conexao) {
      'usb' => 'USB · ${c.filaWindows ?? 'sem a fila'}',
      'rede' => 'Rede · ${c.endereco ?? '?'}:${c.porta ?? 9100}',
      'arquivo' => 'Pasta de teste · ${c.pasta ?? '?'}',
      _ => c.conexao,
    };

class TelaDoAgente extends StatefulWidget {
  const TelaDoAgente({
    super.key,
    required this.estadoInicial,
    required this.estados,
    required this.finalDoToken,
    required this.salvarToken,
    required this.abreComOWindows,
    required this.mudarAbrirComOWindows,
    required this.abrirPasta,
    required this.sair,
    this.agora = DateTime.now,
  });

  final EstadoDoAgente estadoInicial;
  final Stream<EstadoDoAgente> estados;

  /// Os 4 últimos caracteres do token gravado, ou nulo sem token.
  final String? Function() finalDoToken;

  /// Grava o token colado. Nulo = gravou; senão, a frase do erro.
  final Future<String?> Function(String token) salvarToken;
  final Future<bool> Function() abreComOWindows;
  final Future<void> Function(bool ligar) mudarAbrirComOWindows;
  final VoidCallback abrirPasta;
  final Future<void> Function() sair;
  final DateTime Function() agora;

  @override
  State<TelaDoAgente> createState() => TelaDoAgenteState();
}

class TelaDoAgenteState extends State<TelaDoAgente> {
  late EstadoDoAgente _estado = widget.estadoInicial;
  StreamSubscription<EstadoDoAgente>? _assinatura;
  Timer? _relogio;
  bool? _abreComOWindows;

  @override
  void initState() {
    super.initState();
    _assinatura = widget.estados.listen((e) => setState(() => _estado = e));
    // O "há 12 s" anda sozinho.
    _relogio = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
    _lerAbreComOWindows();
  }

  Future<void> _lerAbreComOWindows() async {
    final ligado = await widget.abreComOWindows();
    if (mounted) setState(() => _abreComOWindows = ligado);
  }

  @override
  void dispose() {
    _assinatura?.cancel();
    _relogio?.cancel();
    super.dispose();
  }

  /// O "Sair" (da tela ou da bandeja) pergunta antes: fechado, o agente não imprime.
  Future<void> confirmarSaida() async {
    final sair = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Cores.superficie,
        title: const Text('Sair do agente?', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
        content: const Text(
          'Enquanto ele estiver fechado, os cupons do Clube não saem nesta impressora. '
          'Eles esperam na fila por até 30 minutos e saem quando o agente abrir de novo.',
          style: TextStyle(color: Cores.tinta2, height: 1.4),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Continuar rodando')),
          OutlinedButton(
            style: OutlinedButton.styleFrom(foregroundColor: Cores.perigo),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Sair'),
          ),
        ],
      ),
    );
    if (sair == true) await widget.sair();
  }

  @override
  Widget build(BuildContext context) {
    final agora = widget.agora();
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Image.asset('assets/icones/bandeja-pronto.png', width: 32, height: 32),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Fluux Impressão', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                        Text('Imprime os cupons do Clube nesta impressora',
                            style: TextStyle(fontSize: 13, color: Cores.tinta3)),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _CartaoDoEstado(estado: _estado, agora: agora),
              const SizedBox(height: 12),
              _CartaoDoToken(finalDoToken: widget.finalDoToken, salvar: widget.salvarToken),
              const SizedBox(height: 12),
              _Cartao(
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Abrir com o Windows', style: TextStyle(fontWeight: FontWeight.w600)),
                            SizedBox(height: 2),
                            Text('Liga sozinho quando o computador do caixa entra.',
                                style: TextStyle(fontSize: 13, color: Cores.tinta3)),
                          ],
                        ),
                      ),
                      Switch(
                        value: _abreComOWindows ?? false,
                        onChanged: _abreComOWindows == null
                            ? null
                            : (v) async {
                                await widget.mudarAbrirComOWindows(v);
                                await _lerAbreComOWindows();
                              },
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: widget.abrirPasta,
                    icon: const Icon(Icons.folder_open_outlined, size: 18),
                    label: const Text('Abrir a pasta do agente (log)'),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              const Text(
                'Fechar esta janela não para o agente: ele segue no ícone perto do relógio.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: Cores.tinta4),
              ),
              const SizedBox(height: 4),
              Center(child: TextButton(onPressed: confirmarSaida, child: const Text('Sair do agente'))),
              Center(
                child: Text('Versão $versaoDoAgente', style: const TextStyle(fontSize: 12, color: Cores.tinta4)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Cartao extends StatelessWidget {
  const _Cartao({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Cores.superficie,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Cores.borda),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      );
}

class _CartaoDoEstado extends StatelessWidget {
  const _CartaoDoEstado({required this.estado, required this.agora});
  final EstadoDoAgente estado;
  final DateTime agora;

  @override
  Widget build(BuildContext context) {
    final (fundo, tinta, ponto) = switch (grupoDe(estado.situacao)) {
      Grupo.pronto => (Cores.sucessoSuave, Cores.sucessoTinta, Cores.sucesso),
      Grupo.atencao => (Cores.alertaSuave, Cores.alertaTinta, Cores.alerta),
      Grupo.parado => (Cores.afundado, Cores.tinta3, Cores.tinta4),
    };
    final contato = estado.ultimoContato;
    final cupom = estado.ultimoCupom;
    return _Cartao(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(color: fundo, borderRadius: BorderRadius.circular(10)),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 5),
                child: Container(width: 10, height: 10, decoration: BoxDecoration(color: ponto, shape: BoxShape.circle)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Semantics(
                  liveRegion: true,
                  child: Text(estado.situacao.frase,
                      style: TextStyle(color: tinta, fontWeight: FontWeight.w600, height: 1.35)),
                ),
              ),
            ],
          ),
        ),
        if (estado.detalhe != null && grupoDe(estado.situacao) == Grupo.atencao) ...[
          const SizedBox(height: 8),
          SelectableText(estado.detalhe!, style: const TextStyle(fontSize: 13, color: Cores.tinta3, height: 1.4)),
        ],
        const SizedBox(height: 12),
        _Linha('Impressora', estado.impressora?.nome ?? 'ainda não recebida do Fluux'),
        if (estado.impressora != null) _Linha('Conexão', descreverConexao(estado.impressora!)),
        _Linha('Contato com o Fluux', contato == null ? 'ainda não' : haQuanto(contato, agora)),
        _Linha('Último cupom', cupom == null ? 'nenhum desde que abriu' : haQuanto(cupom, agora)),
        _Linha('Impressos desde que abriu', '${estado.impressos}'),
        if (estado.falhas > 0) _Linha('Falhas desde que abriu', '${estado.falhas}'),
        if (estado.acksGuardados > 0) _Linha('Confirmações a enviar', '${estado.acksGuardados}'),
      ],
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
              width: 190,
              child: Text(rotulo, style: const TextStyle(fontSize: 13, color: Cores.tinta3)),
            ),
            Expanded(child: Text(valor, style: const TextStyle(fontSize: 13, color: Cores.tinta))),
          ],
        ),
      );
}

class _CartaoDoToken extends StatefulWidget {
  const _CartaoDoToken({required this.finalDoToken, required this.salvar});
  final String? Function() finalDoToken;
  final Future<String?> Function(String token) salvar;

  @override
  State<_CartaoDoToken> createState() => _CartaoDoTokenState();
}

class _CartaoDoTokenState extends State<_CartaoDoToken> {
  final _campo = TextEditingController();
  /// Clicou em "Trocar o token". Sem token gravado, o campo aparece de qualquer jeito.
  bool _trocando = false;
  bool _mostrar = false;
  bool _salvando = false;
  String? _erro;

  @override
  void dispose() {
    _campo.dispose();
    super.dispose();
  }

  Future<void> _salvar() async {
    setState(() {
      _salvando = true;
      _erro = null;
    });
    final erro = await widget.salvar(_campo.text.trim());
    if (!mounted) return;
    setState(() {
      _salvando = false;
      _erro = erro;
      if (erro == null) {
        _trocando = false;
        _campo.clear();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final fim = widget.finalDoToken();
    return _Cartao(
      children: [
        const Text('Token da impressora', style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 4),
        if (!_trocando && fim != null) ...[
          Text('flx_print_••••••••$fim', style: const TextStyle(fontSize: 13, color: Cores.tinta2, fontFamily: 'Consolas')),
          const SizedBox(height: 12),
          OutlinedButton(onPressed: () => setState(() => _trocando = true), child: const Text('Trocar o token')),
        ] else ...[
          const Text(
            'No Fluux, em Configurações › Impressoras, o token aparece uma vez, ao criar a impressora ou gerar um novo. '
            'Copie e cole aqui.',
            style: TextStyle(fontSize: 13, color: Cores.tinta3, height: 1.4),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _campo,
            obscureText: !_mostrar,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              hintText: 'flx_print_…',
              errorText: _erro,
              errorMaxLines: 3,
              suffixIcon: IconButton(
                tooltip: _mostrar ? 'Esconder' : 'Mostrar',
                icon: Icon(_mostrar ? Icons.visibility_off_outlined : Icons.visibility_outlined, size: 20),
                onPressed: () => setState(() => _mostrar = !_mostrar),
              ),
            ),
            onSubmitted: (_) => _salvando ? null : _salvar(),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  onPressed: _salvando ? null : _salvar,
                  child: Text(_salvando ? 'Salvando…' : 'Salvar o token'),
                ),
              ),
              if (fim != null) ...[
                const SizedBox(width: 8),
                TextButton(
                  onPressed: () => setState(() {
                    _trocando = false;
                    _erro = null;
                    _campo.clear();
                  }),
                  child: const Text('Cancelar'),
                ),
              ],
            ],
          ),
        ],
      ],
    );
  }
}
