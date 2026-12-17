import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Um Fluux de mentira, num HttpServer local, com as regras da fila da migration 437 (impressao_puxar_cupons e
/// impressao_confirmar_cupom): a tentativa conta na entrega, a 3ª falha vira erro, o "devolver" desconta a tentativa
/// e o ok atrasado não muda nada. Sem o prazo de 120 s e a expiração de 30 min (o relógio do teste não anda).
class FluuxFalso {
  FluuxFalso._(this._servidor, this.token);

  static Future<FluuxFalso> subir({String? token, int porta = 0}) async {
    final s = await HttpServer.bind(InternetAddress.loopbackIPv4, porta);
    final f = FluuxFalso._(s, token ?? tokenDoTeste);
    s.listen(f._atender);
    return f;
  }

  static final tokenDoTeste = 'flx_print_${'A' * 43}';

  final HttpServer _servidor;
  String token;
  String get url => 'http://127.0.0.1:${_servidor.port}';

  Map<String, Object?> impressora = {
    'nome': 'Caixa',
    'conexao': 'arquivo',
    'fila_windows': null,
    'endereco': null,
    'porta': null,
    'pasta': '/tmp/nada',
  };
  var desligado = false;

  /// Quantas respostas 500 o ack ainda dá (a rede que cai no meio).
  var acksQueFalham = 0;

  /// Resposta fixa para toda rota (o redirecionamento do apex, o 500 de deploy).
  int? statusFixo;

  final cupons = <String, CupomFalso>{};
  final pedidos = <({String metodo, String caminho, String? autorizacao, Object? corpo})>[];

  CupomFalso enfileirar(String id, List<int> bytes) =>
      cupons[id] = CupomFalso(id, Uint8List.fromList(bytes), cupons.length);

  Future<void> descer() => _servidor.close(force: true);

  Future<void> _atender(HttpRequest req) async {
    final texto = await utf8.decoder.bind(req).join();
    Object? corpo;
    if (texto.isNotEmpty) {
      try {
        corpo = jsonDecode(texto);
      } catch (_) {
        corpo = texto;
      }
    }
    pedidos.add((
      metodo: req.method,
      caminho: req.uri.path,
      autorizacao: req.headers.value(HttpHeaders.authorizationHeader),
      corpo: corpo,
    ));

    void responder(int status, Object corpo) {
      req.response
        ..statusCode = status
        ..headers.contentType = ContentType.json
        ..write(jsonEncode(corpo));
      req.response.close();
    }

    if (statusFixo != null) {
      req.response.statusCode = statusFixo!;
      if (statusFixo! >= 300 && statusFixo! < 400) req.response.headers.set('location', 'https://outro/');
      await req.response.close();
      return;
    }
    if (req.headers.value(HttpHeaders.authorizationHeader) != 'Bearer $token') {
      return responder(401, {'erro': 'token'});
    }

    switch ((req.method, req.uri.path)) {
      case ('GET', '/api/public/agent/jobs'):
        if (desligado) return responder(200, {'cupons': [], 'desligado': true});
        final proximos = cupons.values.where((c) => c.estado == 'pendente').toList()
          ..sort((a, b) => a.ordem.compareTo(b.ordem));
        final lote = proximos.take(5).toList();
        for (final c in lote) {
          c.estado = 'entregue';
          c.tentativas++;
        }
        return responder(200, {
          'cupons': [
            for (final c in lote) {'id': c.id, 'tentativa': c.tentativas, 'bytes': base64Encode(c.bytes)},
          ],
          'impressora': impressora,
        });
      case ('POST', '/api/public/agent/ack'):
        if (desligado) return responder(200, {'desligado': true});
        if (acksQueFalham > 0) {
          acksQueFalham--;
          return responder(500, {'erro': 'interno'});
        }
        if (corpo is! Map || corpo['id'] is! String || corpo['ok'] is! bool) return responder(400, {'erro': 'corpo'});
        final c = cupons[corpo['id']];
        if (c == null) return responder(404, {'erro': 'cupom'});
        if (c.estado != 'entregue') return responder(200, {'estado': c.estado});
        if (corpo['ok'] == true) {
          c.estado = 'impresso';
          c.erro = null;
        } else if (corpo['devolver'] == true) {
          c.estado = 'pendente';
          c.tentativas = c.tentativas > 0 ? c.tentativas - 1 : 0;
          c.devolvido++;
        } else {
          c.estado = c.tentativas >= 3 ? 'erro' : 'pendente';
          c.erro = corpo['erro'] as String?;
        }
        return responder(200, {'estado': c.estado});
      case ('POST', '/api/public/agent/ping'):
        if (desligado) return responder(200, {'desligado': true});
        return responder(200, {'ok': true, 'proximo_sinal_s': 30, 'impressora': impressora});
      default:
        return responder(405, {'erro': 'metodo'});
    }
  }
}

class CupomFalso {
  CupomFalso(this.id, this.bytes, this.ordem);
  final String id;
  final Uint8List bytes;
  final int ordem;
  var estado = 'pendente';
  var tentativas = 0;
  var devolvido = 0;
  String? erro;
}

String idDoTeste(int n) => '00000000-0000-4000-8000-${n.toString().padLeft(12, '0')}';
