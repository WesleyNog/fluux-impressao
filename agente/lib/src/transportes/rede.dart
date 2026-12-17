import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'transporte.dart';

/// A térmica de rede (spec, IM7): os bytes crus na porta 9100 (RAW). Só conexão de saída, dentro da rede da casa. A
/// impressora não responde nada: o `ok` é ela ter aceitado a conexão e os bytes.
class TransporteRede implements Transporte {
  TransporteRede(this.endereco, this.porta, {this.prazo = const Duration(seconds: 8)});

  final String endereco;
  final int porta;
  final Duration prazo;

  @override
  String get descricao => 'Rede · $endereco:$porta';

  @override
  Future<ResultadoDaImpressao> imprimir(Uint8List bytes, {required String documento}) async {
    Socket? socket;
    try {
      socket = await Socket.connect(endereco, porta, timeout: prazo);
      socket.add(bytes);
      await socket.flush().timeout(prazo);
      await socket.close().timeout(prazo);
      return const ResultadoDaImpressao.ok();
    } on TimeoutException {
      socket?.destroy();
      return ResultadoDaImpressao.falhou(
          'a impressora $endereco:$porta não respondeu em ${prazo.inSeconds} s: confira se ela está ligada e na rede');
    } on SocketException catch (e) {
      socket?.destroy();
      return ResultadoDaImpressao.falhou(
          'não consegui falar com a impressora $endereco:$porta (${e.osError?.message ?? e.message}): '
          'confira se ela está ligada e na rede');
    }
  }
}
