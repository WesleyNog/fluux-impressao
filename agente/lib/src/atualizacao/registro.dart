import 'dart:convert';
import 'dart:io';

import 'semver.dart';

/// A última tentativa de atualização (`atualizacao.json` na pasta de dados): diz, na volta, se a versão nova entrou, e
/// impede o agente de tentar sozinho a mesma versão em laço quando a instalação não termina.
class RegistroDaAtualizacao {
  RegistroDaAtualizacao(this.arquivo);

  final File? arquivo;
  ({Versao? tentou, Versao? de, DateTime? em})? _lido;

  ({Versao? tentou, Versao? de, DateTime? em}) ler() {
    final lido = _lido;
    if (lido != null) return lido;
    var r = (tentou: null as Versao?, de: null as Versao?, em: null as DateTime?);
    try {
      final f = arquivo;
      if (f != null && f.existsSync()) {
        final json = jsonDecode(f.readAsStringSync());
        if (json is Map) {
          r = (
            tentou: json['tentou'] is String ? Versao.ler(json['tentou'] as String) : null,
            de: json['de'] is String ? Versao.ler(json['de'] as String) : null,
            em: json['em'] is String ? DateTime.tryParse(json['em'] as String) : null,
          );
        }
      }
    } catch (_) {
      // Arquivo estragado vale como nenhuma tentativa: no pior caso, tenta de novo.
    }
    return _lido = r;
  }

  void anotar({required Versao tentou, required Versao de, required DateTime em}) {
    _lido = (tentou: tentou, de: de, em: em);
    final f = arquivo;
    if (f == null) return;
    try {
      f.parent.createSync(recursive: true);
      final tmp = File('${f.path}.tmp');
      tmp.writeAsStringSync(jsonEncode({'tentou': '$tentou', 'de': '$de', 'em': em.toUtc().toIso8601String()}),
          flush: true);
      tmp.renameSync(f.path);
    } on FileSystemException {
      // Sem disco, a trava contra o laço vale só nesta execução.
    }
  }

  /// Tentou esta versão há menos de [por]: sozinho, não tenta de novo (o botão tenta).
  bool bloqueada(Versao versao, DateTime agora, {Duration por = const Duration(hours: 6)}) {
    final r = ler();
    final em = r.em;
    return r.tentou == versao && em != null && agora.difference(em) < por;
  }
}
