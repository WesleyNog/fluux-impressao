import 'dart:io';

/// O log do agente: uma linha por acontecimento, com a hora local. Gira em 1 MB, guardando 5 arquivos (o molde do
/// Labels): um agente que roda meses não enche o disco.
abstract interface class Diario {
  void anotar(String linha);
}

class DiarioEmArquivo implements Diario {
  DiarioEmArquivo(this.arquivo, {this.maxBytes = 1024 * 1024, this.arquivos = 5, this.espelho});

  final File arquivo;
  final int maxBytes;
  final int arquivos;

  /// O console, no modo `--console`: o mesmo texto na tela.
  final IOSink? espelho;

  @override
  void anotar(String linha) {
    final texto = '${_carimbo(DateTime.now())} $linha';
    espelho?.writeln(texto);
    try {
      arquivo.parent.createSync(recursive: true);
      if (arquivo.existsSync() && arquivo.lengthSync() > maxBytes) _girar();
      arquivo.writeAsStringSync('$texto\n', mode: FileMode.append, flush: true);
    } on FileSystemException {
      // O log nunca derruba o agente: sem disco, ele segue imprimindo.
    }
  }

  void _girar() {
    for (var i = arquivos - 1; i >= 1; i--) {
      final de = File(i == 1 ? arquivo.path : '${arquivo.path}.${i - 1}');
      if (de.existsSync()) de.renameSync('${arquivo.path}.$i');
    }
  }

  static String _dois(int n) => n.toString().padLeft(2, '0');
  static String _carimbo(DateTime t) =>
      '${t.year}-${_dois(t.month)}-${_dois(t.day)} ${_dois(t.hour)}:${_dois(t.minute)}:${_dois(t.second)}';
}

/// Para os testes: guarda as linhas.
class DiarioNaMemoria implements Diario {
  final linhas = <String>[];

  @override
  void anotar(String linha) => linhas.add(linha);
}
