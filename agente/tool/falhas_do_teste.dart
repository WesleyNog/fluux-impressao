// Lê o JSON do `dart test --file-reporter json:<arquivo>` (ou do `flutter test`) e escreve cada teste que falhou como
// anotação do GitHub (`::error`). As anotações saem na API pública; o log do job, só para o administrador.
//
//   dart run tool/falhas_do_teste.dart <arquivo.json>...

import 'dart:convert';
import 'dart:io';

String _dado(String s) => s.replaceAll('%', '%25').replaceAll('\r', '%0D').replaceAll('\n', '%0A');
String _propriedade(String s) => _dado(s).replaceAll(':', '%3A').replaceAll(',', '%2C');

void main(List<String> arquivos) {
  for (final caminho in arquivos) {
    final f = File(caminho);
    if (!f.existsSync()) {
      stdout.writeln('::warning::sem o resultado dos testes em $caminho');
      continue;
    }
    final nomes = <int, String>{};
    final erros = <int, List<String>>{};
    final falharam = <int>[];
    for (final linha in f.readAsLinesSync()) {
      if (linha.trim().isEmpty) continue;
      final Object? e;
      try {
        e = jsonDecode(linha);
      } catch (_) {
        continue;
      }
      if (e is! Map) continue;
      switch (e['type']) {
        case 'testStart':
          final t = e['test'] as Map;
          nomes[t['id'] as int] = '${t['name']}';
        case 'error':
          (erros[e['testID'] as int] ??= []).add('${e['error']}\n${e['stackTrace']}');
        case 'testDone':
          if (e['result'] != 'success' && e['hidden'] != true) falharam.add(e['testID'] as int);
      }
    }
    for (final id in falharam) {
      final nome = nomes[id] ?? 'teste $id';
      var texto = (erros[id] ?? const ['sem mensagem']).join('\n---\n');
      if (texto.length > 3000) texto = '${texto.substring(0, 3000)}…';
      stdout.writeln('::error title=${_propriedade('Falhou: $nome')}::${_dado(texto)}');
    }
    stdout.writeln('$caminho: ${falharam.length} teste(s) com falha');
  }
}
