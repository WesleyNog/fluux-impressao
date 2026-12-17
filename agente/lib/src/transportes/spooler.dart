import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'spooler_ffi.dart';
import 'transporte.dart';

/// A térmica USB (spec, IM7): os bytes crus pela fila do Windows (`RAW`), com o "ok" só quando o trabalho sai da fila
/// e o cancelamento em 15 s. Só no Windows.
class TransporteSpooler implements Transporte {
  TransporteSpooler(this.fila, {this.esperaMs = 15000});

  final String fila;
  final int esperaMs;

  @override
  String get descricao => 'USB · $fila';

  @override
  Future<ResultadoDaImpressao> imprimir(Uint8List bytes, {required String documento}) async {
    if (!Platform.isWindows) {
      return const ResultadoDaImpressao.falhou('a conexão USB (fila do Windows) só funciona no Windows');
    }
    final fila = this.fila;
    final esperaMs = this.esperaMs;
    try {
      // Num isolate: o spooler bloqueia, e a espera de até 15 s pararia o sinal de vida.
      final saida = await Isolate.run(() => imprimirNoSpooler(fila, bytes, documento: documento, esperaMs: esperaMs));
      return saida.ok ? const ResultadoDaImpressao.ok() : ResultadoDaImpressao.falhou(saida.erro ?? 'falha no spooler');
    } catch (e) {
      return ResultadoDaImpressao.falhou('falha ao chamar o spooler do Windows ($e)');
    }
  }
}
