import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'acks.dart';
import 'api.dart';
import 'config.dart';
import 'diario.dart';
import 'transportes/escolher.dart';
import 'transportes/transporte.dart';
import 'versao.dart';

/// Em que pé o agente está. A frase de cada uma é a que o ícone mostra (quem lê é o caixa).
enum Situacao {
  iniciando('Iniciando'),
  semConfig('Falta colar o token da impressora'),
  ok('Pronto para imprimir'),
  desligado('A impressão está desligada no Fluux'),
  tokenRecusado('O Fluux recusou o token: gere um novo em Configurações › Impressoras e cole aqui'),
  semConexao('Sem conexão com o Fluux: confira a internet deste computador'),
  falhaNaImpressora('O último cupom não saiu: confira se a impressora está ligada, com papel e com o cabo no lugar'),
  parado('Agente parado');

  const Situacao(this.frase);
  final String frase;
}

class EstadoDoAgente {
  const EstadoDoAgente({
    required this.situacao,
    this.detalhe,
    this.impressora,
    this.ultimoContato,
    this.ultimoCupom,
    this.impressos = 0,
    this.falhas = 0,
    this.acksGuardados = 0,
  });

  final Situacao situacao;

  /// O motivo técnico (o erro do Windows, o HTTP), para o log e para quem dá suporte.
  final String? detalhe;
  final ComoImprimir? impressora;
  final DateTime? ultimoContato;
  final DateTime? ultimoCupom;
  final int impressos;
  final int falhas;
  final int acksGuardados;

  EstadoDoAgente copiar({
    Situacao? situacao,
    String? detalhe,
    bool limparDetalhe = false,
    ComoImprimir? impressora,
    DateTime? ultimoContato,
    DateTime? ultimoCupom,
    int? impressos,
    int? falhas,
    int? acksGuardados,
  }) =>
      EstadoDoAgente(
        situacao: situacao ?? this.situacao,
        detalhe: limparDetalhe ? null : (detalhe ?? this.detalhe),
        impressora: impressora ?? this.impressora,
        ultimoContato: ultimoContato ?? this.ultimoContato,
        ultimoCupom: ultimoCupom ?? this.ultimoCupom,
        impressos: impressos ?? this.impressos,
        falhas: falhas ?? this.falhas,
        acksGuardados: acksGuardados ?? this.acksGuardados,
      );

  Map<String, Object?> paraJson(DateTime agora) => {
        'versao': versaoDoAgente,
        'situacao': situacao.name,
        'frase': situacao.frase,
        'detalhe': detalhe,
        'impressora': impressora?.paraJson(),
        'ultimo_contato': ultimoContato?.toUtc().toIso8601String(),
        'ultimo_cupom': ultimoCupom?.toUtc().toIso8601String(),
        'impressos': impressos,
        'falhas': falhas,
        'acks_guardados': acksGuardados,
        'gravado_em': agora.toUtc().toIso8601String(),
      };
}

/// Os tempos do laço. A busca é rápida com trabalho e devagar sem (spec, IM7); o ocioso entra no ensaio da F4.
class Intervalos {
  const Intervalos({
    this.ativo = const Duration(seconds: 1),
    this.ocioso = const Duration(seconds: 4),
    this.depoisDaFalha = const Duration(seconds: 10),
    this.semConfig = const Duration(seconds: 10),
    this.tokenRecusado = const Duration(seconds: 60),
    this.desligado = const Duration(seconds: 60),
    this.recuoInicial = const Duration(seconds: 5),
    this.recuoMaximo = const Duration(seconds: 60),
    this.entreConfirmacoes = const Duration(milliseconds: 1500),
    this.sinal = const Duration(seconds: 30),
  });

  final Duration ativo;
  final Duration ocioso;
  final Duration depoisDaFalha;
  final Duration semConfig;
  final Duration tokenRecusado;
  final Duration desligado;
  final Duration recuoInicial;
  final Duration recuoMaximo;
  final Duration entreConfirmacoes;
  final Duration sinal;
}

/// O agente: busca a fila, imprime cupom a cupom, confirma cada um e manda o sinal de vida (spec, IM7). As lições do
/// Fluux Labels que valem aqui:
///
/// - a 1ª falha para o lote: o resto volta à fila sem gastar tentativa (`devolver`), porque a impressora que não
///   imprimiu um não vai imprimir o seguinte;
/// - o "ok" que não chegou fica no disco e vai antes da próxima busca (senão o cupom sai em dobro);
/// - nada derruba o laço: um agente que sai não conta a ninguém por que saiu.
class Agente {
  Agente({
    required this.lerConfig,
    FonteDoFluux Function(Config)? fonte,
    this.escolher = escolherTransporte,
    Diario? diario,
    AcksGuardados? acks,
    this.arquivoDeEstado,
    this.intervalos = const Intervalos(),
    DateTime Function()? agora,
  })  : _criarFonte = fonte ?? ((c) => ClienteDoFluux(c)),
        diario = diario ?? DiarioNaMemoria(),
        acks = acks ?? AcksGuardados(null),
        _agora = agora ?? DateTime.now;

  /// Lida a cada volta: o token colado agora vale na volta seguinte, sem reiniciar.
  final Config? Function() lerConfig;
  final ({Transporte? transporte, String? erro}) Function(ComoImprimir) escolher;
  final Diario diario;
  final AcksGuardados acks;
  final File? arquivoDeEstado;
  final Intervalos intervalos;

  final FonteDoFluux Function(Config) _criarFonte;
  final DateTime Function() _agora;

  FonteDoFluux? _fonte;
  Config? _configDaFonte;
  var _estado = const EstadoDoAgente(situacao: Situacao.iniciando);
  final _estados = StreamController<EstadoDoAgente>.broadcast();
  var _falhasSeguidasDoFluux = 0;
  String? _ultimaAnotacao;
  var _parando = false;
  final _sinalDeParar = Completer<void>();
  var _sinalDeAcordar = Completer<void>();
  Future<void>? _rodando;

  EstadoDoAgente get estado => _estado;
  Stream<EstadoDoAgente> get estados => _estados.stream;

  /// Roda até `parar()`: o laço da fila e o do sinal de vida, lado a lado.
  Future<void> rodar() {
    return _rodando ??= () async {
      diario.anotar('agente $versaoDoAgente iniciado');
      await Future.wait([_lacoDaFila(), _lacoDoSinal()]);
      _mudar(_estado.copiar(situacao: Situacao.parado));
      _fonte?.fechar();
      diario.anotar('agente parado');
    }();
  }

  /// Interrompe a espera e roda a próxima volta já (o token acabou de ser colado).
  void acordar() {
    final atual = _sinalDeAcordar;
    _sinalDeAcordar = Completer<void>();
    if (!atual.isCompleted) atual.complete();
  }

  /// Termina o cupom que está saindo, confirma, devolve o resto do lote e para.
  Future<void> parar() async {
    if (_parando) return _rodando ?? Future.value();
    _parando = true;
    if (!_sinalDeParar.isCompleted) _sinalDeParar.complete();
    await (_rodando ?? Future.value());
    await _estados.close();
  }

  Future<void> _lacoDaFila() async {
    while (!_parando) {
      Duration espera;
      try {
        espera = await passo();
      } catch (e, pilha) {
        diario.anotar('[laço] $e\n$pilha');
        espera = const Duration(seconds: 20);
      }
      _gravarEstado();
      await _esperar(espera);
    }
  }

  Future<void> _lacoDoSinal() async {
    while (!_parando) {
      var espera = intervalos.sinal;
      try {
        espera = await mandarSinal() ?? intervalos.sinal;
      } catch (e) {
        diario.anotar('[sinal] $e');
      }
      await _esperar(espera);
    }
  }

  /// Uma volta do laço. Devolve quanto esperar até a próxima.
  Future<Duration> passo() async {
    final fonte = _fonteAtual();
    if (fonte == null) return intervalos.semConfig;

    // 1. O que ficou para trás: o "ok" de cupom que já saiu.
    try {
      if (!await _reenviarConfirmacoes(fonte)) {
        return _falhaDoFluux('a confirmação de cupons já impressos não chegou ao Fluux');
      }
    } on TokenRecusado {
      return _tokenRecusado();
    }

    // 2. A fila.
    final RespostaDosCupons r;
    try {
      r = await fonte.buscarCupons();
    } on TokenRecusado {
      return _tokenRecusado();
    } on ErroDoFluux catch (e) {
      return _falhaDoFluux(e.motivo);
    }
    _falhasSeguidasDoFluux = 0;
    final agora = _agora();
    if (r.desligado) {
      _mudar(_estado.copiar(situacao: Situacao.desligado, ultimoContato: agora, limparDetalhe: true));
      _anotarSeMudou('o Fluux está com a impressão desligada');
      return intervalos.desligado;
    }
    _mudar(_estado.copiar(ultimoContato: agora, impressora: r.impressora));

    for (final ruim in r.ilegiveis) {
      diario.anotar('[cupom ${_curto(ruim.id)}] ${ruim.motivo}');
      await _confirmar(fonte, ruim.id, ok: false, erro: ruim.motivo);
    }

    if (r.cupons.isEmpty) {
      if (_estado.situacao != Situacao.falhaNaImpressora) {
        _mudar(_estado.copiar(situacao: Situacao.ok, limparDetalhe: true));
        _anotarSeMudou('pronto: ${_estado.impressora?.nome ?? 'impressora'}');
      }
      return intervalos.ocioso;
    }

    // 3. Os cupons, um a um.
    final escolha = r.impressora == null
        ? (transporte: null, erro: 'o Fluux não disse como imprimir')
        : escolher(r.impressora!);
    String? loteParado;
    for (final cupom in r.cupons) {
      if (loteParado != null || _parando) {
        await _confirmar(fonte, cupom.id,
            ok: false, erro: loteParado ?? 'o agente foi encerrado antes de imprimir', devolver: true);
        continue;
      }
      final transporte = escolha.transporte;
      final resultado = transporte == null
          ? ResultadoDaImpressao.falhou(escolha.erro ?? 'sem transporte')
          // O id inteiro: é o nome do trabalho na fila do Windows e do arquivo do teste (dois cupons no mesmo segundo
          // não podem dar o mesmo nome).
          : await transporte.imprimir(cupom.bytes, documento: 'Fluux cupom ${cupom.id}');
      if (resultado.ok) {
        _mudar(_estado.copiar(
          situacao: Situacao.ok,
          limparDetalhe: true,
          ultimoCupom: _agora(),
          impressos: _estado.impressos + 1,
        ));
        diario.anotar('[cupom ${_curto(cupom.id)}] impresso (tentativa ${cupom.tentativa}) · ${transporte!.descricao}');
        await _confirmar(fonte, cupom.id, ok: true);
      } else {
        final erro = resultado.erro ?? 'falha sem motivo';
        _mudar(_estado.copiar(situacao: Situacao.falhaNaImpressora, detalhe: erro, falhas: _estado.falhas + 1));
        diario.anotar('[cupom ${_curto(cupom.id)}] não saiu (tentativa ${cupom.tentativa}): $erro');
        await _confirmar(fonte, cupom.id, ok: false, erro: erro);
        loteParado = 'não tentado: o cupom anterior não saiu ($erro)';
      }
    }
    return loteParado != null ? intervalos.depoisDaFalha : intervalos.ativo;
  }

  /// O sinal de vida. Devolve quando mandar o próximo (o Fluux diz), ou nulo sem configuração.
  Future<Duration?> mandarSinal() async {
    final fonte = _fonteAtual();
    if (fonte == null) return null;
    try {
      final s = await fonte.sinal();
      if (s.desligado) {
        _mudar(_estado.copiar(situacao: Situacao.desligado, ultimoContato: _agora()));
      } else {
        _mudar(_estado.copiar(ultimoContato: _agora(), impressora: s.impressora));
      }
      return Duration(seconds: s.proximoSinalS);
    } on TokenRecusado {
      _tokenRecusado();
      return intervalos.tokenRecusado;
    } on ErroDoFluux catch (e) {
      _anotarSeMudou('[sinal] ${e.motivo}');
      return intervalos.sinal;
    }
  }

  FonteDoFluux? _fonteAtual() {
    final config = lerConfig();
    if (config == null) {
      _mudar(_estado.copiar(situacao: Situacao.semConfig));
      _anotarSeMudou('sem configuração: falta o token');
      return null;
    }
    final atual = _configDaFonte;
    if (_fonte == null || atual == null || atual.url != config.url || atual.token != config.token) {
      _fonte?.fechar();
      _fonte = _criarFonte(config);
      _configDaFonte = config;
      if (atual != null) diario.anotar('configuração nova: ${config.url}');
      if (_estado.situacao == Situacao.semConfig || _estado.situacao == Situacao.tokenRecusado) {
        _mudar(_estado.copiar(situacao: Situacao.iniciando, limparDetalhe: true));
      }
    }
    return _fonte;
  }

  Future<bool> _reenviarConfirmacoes(FonteDoFluux fonte) async {
    for (final a in acks.todos) {
      try {
        final estado = await fonte.confirmar(a.id, ok: a.ok, erro: a.erro, devolver: a.devolver);
        diario.anotar('[cupom ${_curto(a.id)}] confirmação guardada entregue (${estado ?? 'não é desta impressora'})');
        acks.tirar(a.id);
      } on TokenRecusado {
        rethrow;
      } on ErroDoFluux catch (e) {
        if (e.repetir) {
          _mudar(_estado.copiar(acksGuardados: acks.todos.length));
          return false;
        }
        diario.anotar('[cupom ${_curto(a.id)}] confirmação guardada recusada (${e.motivo}): descartada');
        acks.tirar(a.id);
      }
    }
    _mudar(_estado.copiar(acksGuardados: acks.todos.length));
    return true;
  }

  /// Duas tentativas (uma, parando); não deu, fica guardada no disco.
  Future<void> _confirmar(FonteDoFluux fonte, String id, {required bool ok, String? erro, bool devolver = false}) async {
    final tentativas = _parando ? 1 : 2;
    for (var t = 1; t <= tentativas; t++) {
      try {
        final estado = await fonte.confirmar(id, ok: ok, erro: erro, devolver: devolver);
        if (estado == null) diario.anotar('[cupom ${_curto(id)}] o Fluux diz que o cupom não é desta impressora');
        return;
      } on TokenRecusado {
        break;
      } on ErroDoFluux catch (e) {
        if (!e.repetir) {
          diario.anotar('[cupom ${_curto(id)}] confirmação recusada: ${e.motivo}');
          return;
        }
        diario.anotar('[cupom ${_curto(id)}] confirmação não chegou: ${e.motivo}');
      }
      if (t < tentativas) await _esperar(intervalos.entreConfirmacoes, interrompivel: false);
    }
    acks.guardar(AckPendente(id: id, ok: ok, erro: erro, devolver: devolver));
    _mudar(_estado.copiar(acksGuardados: acks.todos.length));
    diario.anotar('[cupom ${_curto(id)}] confirmação guardada para reenviar (${ok ? 'ok' : 'falha'})');
  }

  Duration _falhaDoFluux(String motivo) {
    _falhasSeguidasDoFluux++;
    _mudar(_estado.copiar(situacao: Situacao.semConexao, detalhe: motivo));
    _anotarSeMudou('[fluux] $motivo');
    final fator = 1 << (_falhasSeguidasDoFluux - 1).clamp(0, 6);
    final recuo = intervalos.recuoInicial * fator;
    return recuo > intervalos.recuoMaximo ? intervalos.recuoMaximo : recuo;
  }

  Duration _tokenRecusado() {
    _mudar(_estado.copiar(situacao: Situacao.tokenRecusado, detalhe: 'HTTP 401'));
    _anotarSeMudou('o Fluux recusou o token (gerado de novo, ou a impressora foi excluída ou desativada)');
    return intervalos.tokenRecusado;
  }

  /// O mesmo erro a cada volta encheria o log: anota só quando muda.
  void _anotarSeMudou(String linha) {
    if (linha == _ultimaAnotacao) return;
    _ultimaAnotacao = linha;
    diario.anotar(linha);
  }

  void _mudar(EstadoDoAgente novo) {
    _estado = novo;
    if (!_estados.isClosed) _estados.add(novo);
  }

  void _gravarEstado() {
    final f = arquivoDeEstado;
    if (f == null) return;
    try {
      f.parent.createSync(recursive: true);
      final tmp = File('${f.path}.tmp');
      tmp.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(_estado.paraJson(_agora())), flush: true);
      tmp.renameSync(f.path);
    } on FileSystemException {
      // O estado em disco é só para o diagnóstico: sem ele, o agente segue.
    }
  }

  /// A espera do laço. Parar a interrompe e cancela o relógio: senão o processo ficaria vivo até o fim dela.
  Future<void> _esperar(Duration d, {bool interrompivel = true}) {
    if (interrompivel && _parando) return Future.value();
    final pronto = Completer<void>();
    final relogio = Timer(d, () {
      if (!pronto.isCompleted) pronto.complete();
    });
    if (interrompivel) {
      void soltar(void _) {
        relogio.cancel();
        if (!pronto.isCompleted) pronto.complete();
      }

      _sinalDeParar.future.then(soltar);
      _sinalDeAcordar.future.then(soltar);
    }
    return pronto.future;
  }

  static String _curto(String id) => id.length > 8 ? id.substring(0, 8) : id;
}
