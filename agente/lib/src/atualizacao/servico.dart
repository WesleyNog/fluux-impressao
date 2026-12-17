import 'dart:async';
import 'dart:io';

import '../agente.dart';
import '../diario.dart';
import 'atualizador.dart';
import 'manifesto.dart';
import 'politica.dart';
import 'registro.dart';
import 'semver.dart';

enum FaseDaAtualizacao {
  /// Versão de desenvolvimento, ou fora do Windows: não procura.
  desativada,
  aguardando,
  procurando,
  emDia,
  baixando,

  /// Baixada e conferida: espera o momento seguro ou o botão.
  pronta,
  instalando,

  /// A procura ou o download falhou; tenta de novo sozinho mais tarde.
  falhou,
}

class EstadoDaAtualizacao {
  const EstadoDaAtualizacao({
    required this.fase,
    required this.atual,
    this.nova,
    this.conferidaEm,
    this.recebidos = 0,
    this.total = 0,
    this.erro,
    this.aviso,
  });

  final FaseDaAtualizacao fase;
  final Versao atual;
  final Versao? nova;
  final DateTime? conferidaEm;
  final int recebidos;
  final int total;

  /// O motivo da falha, para a tela e o log.
  final String? erro;

  /// O recado da volta de uma atualização ("Atualizado para 0.2.0").
  final String? aviso;

  double? get progresso => total > 0 ? (recebidos / total).clamp(0, 1).toDouble() : null;

  EstadoDaAtualizacao copiar({
    FaseDaAtualizacao? fase,
    Versao? nova,
    DateTime? conferidaEm,
    int? recebidos,
    int? total,
    String? erro,
    bool limparErro = false,
  }) =>
      EstadoDaAtualizacao(
        fase: fase ?? this.fase,
        atual: atual,
        nova: nova ?? this.nova,
        conferidaEm: conferidaEm ?? this.conferidaEm,
        recebidos: recebidos ?? this.recebidos,
        total: total ?? this.total,
        erro: limparErro ? null : (erro ?? this.erro),
        aviso: aviso,
      );
}

class IntervalosDaAtualizacao {
  const IntervalosDaAtualizacao({
    this.primeiraConsulta = const Duration(seconds: 20),
    this.entreConsultas = const Duration(hours: 6),
    this.depoisDoErro = const Duration(minutes: 30),
    this.conferirOcioso = const Duration(minutes: 1),
  });

  final Duration primeiraConsulta;
  final Duration entreConsultas;
  final Duration depoisDoErro;
  final Duration conferirOcioso;
}

/// Procura a versão nova, baixa, confere e instala: sozinho no momento seguro (`podeAtualizarSozinho`) ou pelo botão.
/// Instalar é do app (abre o instalador e fecha o agente); aqui só se decide quando.
class ServicoDeAtualizacao {
  ServicoDeAtualizacao({
    required this.atual,
    required Future<Manifesto?> Function() consultar,
    required Future<File> Function(Manifesto, void Function(int recebidos, int total)) baixar,
    required Future<void> Function(File instalador, Manifesto) instalar,
    required EstadoDoAgente Function() estadoDoAgente,
    required this.registro,
    required this.diario,
    required this.abertoEm,
    this.peloInicioDoWindows = false,
    bool depoisDaAtualizacao = false,
    bool suportaInstalar = true,
    DateTime Function()? agora,
    this.intervalos = const IntervalosDaAtualizacao(),
  })  : _consultar = consultar,
        _baixar = baixar,
        _instalar = instalar,
        _estadoDoAgente = estadoDoAgente,
        _agora = agora ?? DateTime.now {
    final aviso = depoisDaAtualizacao ? _avisoDaVolta() : null;
    final ativa = suportaInstalar && !atual.ehDeDesenvolvimento;
    _estado = EstadoDaAtualizacao(
      fase: ativa ? FaseDaAtualizacao.aguardando : FaseDaAtualizacao.desativada,
      atual: atual,
      aviso: aviso,
      erro: ativa
          ? null
          : (atual.ehDeDesenvolvimento ? 'versão de desenvolvimento' : 'a atualização só roda no Windows'),
    );
  }

  final Versao atual;
  final RegistroDaAtualizacao registro;
  final Diario diario;
  final DateTime abertoEm;
  final bool peloInicioDoWindows;
  final IntervalosDaAtualizacao intervalos;
  final Future<Manifesto?> Function() _consultar;
  final Future<File> Function(Manifesto, void Function(int, int)) _baixar;
  final Future<void> Function(File, Manifesto) _instalar;
  final EstadoDoAgente Function() _estadoDoAgente;
  final DateTime Function() _agora;

  late EstadoDaAtualizacao _estado;
  final _estados = StreamController<EstadoDaAtualizacao>.broadcast();
  Timer? _proximaConsulta;
  Timer? _conferirOcioso;
  ({Manifesto manifesto, File instalador})? _pronta;
  String? _ultimoErroAnotado;
  bool _parado = false;

  EstadoDaAtualizacao get estado => _estado;
  Stream<EstadoDaAtualizacao> get estados => _estados.stream;

  void iniciar() {
    if (_estado.fase == FaseDaAtualizacao.desativada) return;
    _agendarConsulta(intervalos.primeiraConsulta);
    _conferirOcioso = Timer.periodic(intervalos.conferirOcioso, (_) => _talvezSozinho());
  }

  void parar() {
    _parado = true;
    _proximaConsulta?.cancel();
    _conferirOcioso?.cancel();
    unawaited(_estados.close());
  }

  /// O "Procurar agora" da tela.
  Future<void> procurarAgora() async {
    if (_estado.fase == FaseDaAtualizacao.desativada) return;
    await _procurar();
  }

  /// O botão "Atualizar agora": não espera o momento seguro nem respeita a trava de 6 h.
  Future<void> atualizarAgora() async {
    final pronta = _pronta;
    if (pronta == null || _estado.fase == FaseDaAtualizacao.instalando) return;
    await _instalarAgora(pronta, peloBotao: true);
  }

  Future<void> _procurar() async {
    if (_parado) return;
    final fase = _estado.fase;
    if (fase == FaseDaAtualizacao.procurando ||
        fase == FaseDaAtualizacao.baixando ||
        fase == FaseDaAtualizacao.instalando) {
      return;
    }
    _proximaConsulta?.cancel();
    final jaPronta = _pronta;
    if (jaPronta == null) _mudar(_estado.copiar(fase: FaseDaAtualizacao.procurando));
    try {
      final m = await _consultar();
      if (_parado) return;
      final agora = _agora();
      if (m == null) {
        _pronta = null;
        _mudar(_estado.copiar(fase: FaseDaAtualizacao.emDia, conferidaEm: agora, limparErro: true));
      } else if (jaPronta != null && jaPronta.manifesto.versao == m.versao) {
        _mudar(_estado.copiar(conferidaEm: agora));
      } else {
        diario.anotar('atualização: a versão ${m.versao} foi publicada (esta é a $atual); baixando');
        _mudar(_estado.copiar(
            fase: FaseDaAtualizacao.baixando, nova: m.versao, conferidaEm: agora, recebidos: 0, total: m.tamanho,
            limparErro: true));
        final arquivo = await _baixar(m, (recebidos, total) {
          if (!_parado) _mudar(_estado.copiar(recebidos: recebidos, total: total));
        });
        if (_parado) return;
        _pronta = (manifesto: m, instalador: arquivo);
        diario.anotar('atualização: a versão ${m.versao} foi baixada e conferida (assinatura e SHA-256)');
        _mudar(_estado.copiar(fase: FaseDaAtualizacao.pronta, nova: m.versao));
        _ultimoErroAnotado = null;
        _talvezSozinho();
      }
      _agendarConsulta(intervalos.entreConsultas);
    } catch (e) {
      if (_parado) return;
      final motivo = e is ErroDaAtualizacao ? e.motivo : 'erro inesperado ($e)';
      if (motivo != _ultimoErroAnotado) {
        diario.anotar('atualização: $motivo');
        _ultimoErroAnotado = motivo;
      }
      // A versão já baixada continua valendo: a falha da procura seguinte não a tira da tela.
      _mudar(_estado.copiar(fase: _pronta != null ? FaseDaAtualizacao.pronta : FaseDaAtualizacao.falhou, erro: motivo));
      _agendarConsulta(intervalos.depoisDoErro);
    }
  }

  void _talvezSozinho() {
    final pronta = _pronta;
    if (_parado || pronta == null || _estado.fase != FaseDaAtualizacao.pronta) return;
    final agora = _agora();
    if (registro.bloqueada(pronta.manifesto.versao, agora)) return;
    final pode = podeAtualizarSozinho(
      agente: _estadoDoAgente(),
      abertoEm: abertoEm,
      agora: agora,
      peloInicioDoWindows: peloInicioDoWindows,
    );
    if (pode) unawaited(_instalarAgora(pronta, peloBotao: false));
  }

  Future<void> _instalarAgora(({Manifesto manifesto, File instalador}) pronta, {required bool peloBotao}) async {
    final v = pronta.manifesto.versao;
    diario.anotar('atualização: instalando a $v ${peloBotao ? 'pelo botão' : 'sozinho, com o agente parado'}');
    registro.anotar(tentou: v, de: atual, em: _agora());
    _mudar(_estado.copiar(fase: FaseDaAtualizacao.instalando, limparErro: true));
    try {
      await _instalar(pronta.instalador, pronta.manifesto);
    } catch (e) {
      final motivo = 'não consegui abrir o instalador (${e is ErroDaAtualizacao ? e.motivo : e})';
      diario.anotar('atualização: $motivo');
      if (!_parado) _mudar(_estado.copiar(fase: FaseDaAtualizacao.pronta, erro: motivo));
    }
  }

  String? _avisoDaVolta() {
    final r = registro.ler();
    final tentou = r.tentou;
    if (tentou == null) return null;
    if (atual.compareTo(tentou) >= 0) {
      diario.anotar('atualização: atualizado de ${r.de ?? '?'} para $atual');
      return 'Atualizado para a versão $atual';
    }
    diario.anotar('atualização: a instalação da $tentou não terminou; segue a $atual');
    return 'A atualização para a versão $tentou não terminou: o agente segue na $atual';
  }

  void _agendarConsulta(Duration depois) {
    _proximaConsulta?.cancel();
    if (!_parado) _proximaConsulta = Timer(depois, () => unawaited(_procurar()));
  }

  void _mudar(EstadoDaAtualizacao novo) {
    _estado = novo;
    if (!_estados.isClosed) _estados.add(novo);
  }
}
