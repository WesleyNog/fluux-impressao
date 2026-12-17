import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'config.dart';
import 'versao.dart';

/// Como a impressora imprime: vem do cadastro em toda resposta (`comoImprimir` do servidor, IM4).
class ComoImprimir {
  const ComoImprimir({
    required this.nome,
    required this.conexao,
    this.filaWindows,
    this.endereco,
    this.porta,
    this.pasta,
  });

  final String nome;

  /// `usb` (a fila do Windows), `rede` (IP e porta) ou `arquivo` (a pasta do teste).
  final String conexao;
  final String? filaWindows;
  final String? endereco;
  final int? porta;
  final String? pasta;

  static ComoImprimir? doJson(Object? json) {
    if (json is! Map) return null;
    final nome = json['nome'];
    final conexao = json['conexao'];
    if (nome is! String || conexao is! String) return null;
    if (!const ['usb', 'rede', 'arquivo'].contains(conexao)) return null;
    String? texto(String chave) => json[chave] is String ? json[chave] as String : null;
    final porta = json['porta'];
    return ComoImprimir(
      nome: nome,
      conexao: conexao,
      filaWindows: texto('fila_windows'),
      endereco: texto('endereco'),
      porta: porta is int ? porta : null,
      pasta: texto('pasta'),
    );
  }

  Map<String, Object?> paraJson() => {
        'nome': nome,
        'conexao': conexao,
        'fila_windows': filaWindows,
        'endereco': endereco,
        'porta': porta,
        'pasta': pasta,
      };
}

/// Um cupom da fila, já em bytes ESC/POS: o agente manda cru, sem olhar o conteúdo.
class CupomRecebido {
  const CupomRecebido({required this.id, required this.tentativa, required this.bytes});

  final String id;
  final int tentativa;
  final Uint8List bytes;
}

/// Um cupom que chegou fora do contrato (o id vem, os bytes não): o agente confirma a falha, e não o imprime.
class CupomIlegivel {
  const CupomIlegivel(this.id, this.motivo);
  final String id;
  final String motivo;
}

class RespostaDosCupons {
  const RespostaDosCupons({
    required this.cupons,
    required this.ilegiveis,
    required this.impressora,
    required this.desligado,
  });

  final List<CupomRecebido> cupons;
  final List<CupomIlegivel> ilegiveis;
  final ComoImprimir? impressora;

  /// A impressão desligada no Fluux (`FLUUX_IMPRESSAO_ENABLED=false`): o agente espera, sem erro.
  final bool desligado;
}

/// Falha ao falar com o Fluux. `repetir`: a rede ou o 5xx, que vale tentar de novo; o 4xx repetido dá o mesmo.
class ErroDoFluux implements Exception {
  const ErroDoFluux(this.motivo, {this.status, this.repetir = true});
  final String motivo;
  final int? status;
  final bool repetir;

  @override
  String toString() => motivo;
}

/// O token foi recusado (gerado de novo na tela, impressora excluída ou desativada): o agente fica de pé e avisa.
class TokenRecusado extends ErroDoFluux {
  const TokenRecusado() : super('o Fluux recusou o token desta impressora', status: 401, repetir: false);
}

final _uuid = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$', caseSensitive: false);

/// O que o agente sabe pedir ao Fluux. Os testes trocam por uma fonte falsa.
abstract interface class FonteDoFluux {
  Future<RespostaDosCupons> buscarCupons();
  Future<String?> confirmar(String id, {required bool ok, String? erro, bool devolver = false});
  Future<({ComoImprimir? impressora, int proximoSinalS, bool desligado})> sinal();
  void fechar();
}

/// As três rotas do Fluux (`/api/public/agent/{jobs,ack,ping}`): o agente não conhece outra coisa.
class ClienteDoFluux implements FonteDoFluux {
  ClienteDoFluux(this.config, {HttpClient? http, this.prazo = const Duration(seconds: 10)})
      : _http = http ?? (HttpClient()..connectionTimeout = const Duration(seconds: 10));

  final Config config;
  final Duration prazo;
  final HttpClient _http;

  @override
  Future<RespostaDosCupons> buscarCupons() async {
    final r = await _pedir('GET', '/api/public/agent/jobs');
    final json = r.json;
    if (json is! Map) throw const ErroDoFluux('resposta ilegível do Fluux');
    if (json['desligado'] == true) {
      return const RespostaDosCupons(cupons: [], ilegiveis: [], impressora: null, desligado: true);
    }
    final lista = json['cupons'];
    if (lista is! List) throw const ErroDoFluux('resposta sem a lista de cupons');
    final cupons = <CupomRecebido>[];
    final ilegiveis = <CupomIlegivel>[];
    for (final item in lista) {
      if (item is! Map || item['id'] is! String || !_uuid.hasMatch(item['id'] as String)) continue;
      final id = item['id'] as String;
      final tentativa = item['tentativa'] is int ? item['tentativa'] as int : 1;
      final bytes = item['bytes'];
      Uint8List? decodificado;
      if (bytes is String) {
        try {
          decodificado = base64Decode(bytes);
        } catch (_) {
          decodificado = null;
        }
      }
      if (decodificado == null || decodificado.isEmpty) {
        ilegiveis.add(CupomIlegivel(id, 'o agente recebeu o cupom sem bytes legíveis'));
      } else {
        cupons.add(CupomRecebido(id: id, tentativa: tentativa, bytes: decodificado));
      }
    }
    return RespostaDosCupons(
      cupons: cupons,
      ilegiveis: ilegiveis,
      impressora: ComoImprimir.doJson(json['impressora']),
      desligado: false,
    );
  }

  /// A confirmação de um cupom. Devolve o estado que o Fluux gravou, ou nulo quando o cupom não é desta impressora
  /// (404: a confirmação repetida não adianta). Com a impressão desligada o Fluux não grava nada: vira erro que se
  /// repete, e o "ok" fica guardado (senão o cupom sairia de novo quando ela voltasse).
  @override
  Future<String?> confirmar(String id, {required bool ok, String? erro, bool devolver = false}) async {
    final corpo = <String, Object?>{'id': id, 'ok': ok};
    if (!ok && erro != null) corpo['erro'] = erro.length > 500 ? erro.substring(0, 500) : erro;
    if (!ok && devolver) corpo['devolver'] = true;
    final r = await _pedir('POST', '/api/public/agent/ack', corpo: corpo, aceitar404: true);
    if (r.status == 404) return null;
    final json = r.json;
    if (json is Map && json['desligado'] == true) {
      throw const ErroDoFluux('a impressão está desligada no Fluux: a confirmação fica guardada');
    }
    return json is Map && json['estado'] is String ? json['estado'] as String : null;
  }

  /// O sinal de vida (a cada 30 s): devolve como imprimir, ou nulo com a impressão desligada.
  @override
  Future<({ComoImprimir? impressora, int proximoSinalS, bool desligado})> sinal() async {
    final r = await _pedir('POST', '/api/public/agent/ping', corpo: {'versao': versaoDoAgente});
    final json = r.json;
    if (json is! Map) throw const ErroDoFluux('resposta ilegível do Fluux');
    final proximo = json['proximo_sinal_s'];
    return (
      impressora: ComoImprimir.doJson(json['impressora']),
      proximoSinalS: proximo is int && proximo >= 5 && proximo <= 300 ? proximo : 30,
      desligado: json['desligado'] == true,
    );
  }

  /// Sem forçar: o pedido que está no meio termina.
  @override
  void fechar() => _http.close();

  Future<({int status, Object? json})> _pedir(
    String metodo,
    String caminho, {
    Map<String, Object?>? corpo,
    bool aceitar404 = false,
  }) async {
    final uri = Uri.parse('${config.url}$caminho');
    try {
      final pedido = await _http.openUrl(metodo, uri).timeout(prazo);
      pedido.followRedirects = false;
      pedido.headers.set(HttpHeaders.authorizationHeader, 'Bearer ${config.token}');
      pedido.headers.set(HttpHeaders.userAgentHeader, 'FluuxImpressao/$versaoDoAgente');
      if (corpo != null) {
        pedido.headers.contentType = ContentType.json;
        pedido.write(jsonEncode(corpo));
      }
      final resposta = await pedido.close().timeout(prazo);
      final texto = await resposta.transform(utf8.decoder).join().timeout(prazo);
      final status = resposta.statusCode;
      if (status == 401 || status == 403) throw const TokenRecusado();
      if (status == 404 && aceitar404) return (status: status, json: null);
      if (status >= 300 && status < 400) {
        throw ErroDoFluux('o Fluux redirecionou ($status): confira o endereço (com www)', status: status, repetir: false);
      }
      if (status != 200) {
        throw ErroDoFluux('o Fluux respondeu HTTP $status', status: status, repetir: status >= 500 || status == 429);
      }
      Object? json;
      try {
        json = texto.isEmpty ? null : jsonDecode(texto);
      } catch (_) {
        throw const ErroDoFluux('resposta ilegível do Fluux');
      }
      return (status: status, json: json);
    } on ErroDoFluux {
      rethrow;
    } on TimeoutException {
      throw ErroDoFluux('o Fluux não respondeu em ${prazo.inSeconds} s');
    } on SocketException catch (e) {
      throw ErroDoFluux('sem conexão com o Fluux (${e.osError?.message ?? e.message})');
    } on HandshakeException {
      throw const ErroDoFluux('falha no certificado da conexão com o Fluux (confira a data e a hora do computador)');
    } on HttpException catch (e) {
      throw ErroDoFluux('falha na conexão com o Fluux (${e.message})');
    }
  }
}
