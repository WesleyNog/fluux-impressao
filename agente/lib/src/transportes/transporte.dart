import 'dart:typed_data';

/// O resultado de mandar um cupom à impressora. `ok` só quando os bytes saíram de fato: no USB, quando o trabalho
/// deixou a fila do Windows (a lição do Fluux Labels: o spooler aceita e guarda com a impressora desligada).
class ResultadoDaImpressao {
  const ResultadoDaImpressao.ok() : ok = true, erro = null;
  const ResultadoDaImpressao.falhou(String this.erro) : ok = false;

  final bool ok;
  final String? erro;
}

/// Um jeito de chegar à impressora: a fila do Windows (USB), a porta 9100 (rede) ou a pasta do teste (arquivo).
abstract interface class Transporte {
  /// Para o log e o ícone: "USB · EPSON TM-T20", "Rede · 192.168.0.50:9100".
  String get descricao;

  /// Manda os bytes crus. Nunca lança: a falha volta no resultado, com a frase para o log e o painel.
  Future<ResultadoDaImpressao> imprimir(Uint8List bytes, {required String documento});
}
