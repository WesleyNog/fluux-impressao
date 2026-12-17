import 'dart:io';
import 'dart:typed_data';

import 'transporte.dart';

/// O transporte do teste (spec, IM7, a lição do Labels): grava o cupom numa pasta, em vez de imprimir. Serve para
/// testar o caminho inteiro sem impressora. O arquivo `.prn` tem os bytes ESC/POS exatos que iriam ao papel.
class TransporteArquivo implements Transporte {
  TransporteArquivo(this.pasta, {DateTime Function()? agora}) : _agora = agora ?? DateTime.now;

  final String pasta;
  final DateTime Function() _agora;

  @override
  String get descricao => 'Arquivo · $pasta';

  @override
  Future<ResultadoDaImpressao> imprimir(Uint8List bytes, {required String documento}) async {
    try {
      final dir = Directory(pasta);
      await dir.create(recursive: true);
      final nome = '${_carimbo(_agora())}-${_seguro(documento)}.prn';
      final destino = File('${dir.path}${Platform.pathSeparator}$nome');
      final tmp = File('${destino.path}.tmp');
      await tmp.writeAsBytes(bytes, flush: true);
      await tmp.rename(destino.path);
      return const ResultadoDaImpressao.ok();
    } on FileSystemException catch (e) {
      return ResultadoDaImpressao.falhou('não consegui gravar o cupom em $pasta (${e.osError?.message ?? e.message})');
    }
  }

  static String _dois(int n) => n.toString().padLeft(2, '0');
  static String _carimbo(DateTime t) =>
      '${t.year}${_dois(t.month)}${_dois(t.day)}-${_dois(t.hour)}${_dois(t.minute)}${_dois(t.second)}';
  static String _seguro(String s) => s.replaceAll(RegExp(r'[^A-Za-z0-9-]'), '').padRight(1, 'x');
}
