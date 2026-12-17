import 'dart:convert';
import 'dart:io';

/// Uma confirmação que não chegou ao Fluux (rede caída, 5xx). Fica no disco e vai ANTES da próxima busca: sem o "ok"
/// de um cupom que já saiu, o Fluux o entregaria de novo passados 120 s, e sairia em dobro.
class AckPendente {
  const AckPendente({required this.id, required this.ok, this.erro, this.devolver = false});

  final String id;
  final bool ok;
  final String? erro;
  final bool devolver;

  Map<String, Object?> paraJson() => {'id': id, 'ok': ok, 'erro': erro, 'devolver': devolver};

  static AckPendente? doJson(Object? j) {
    if (j is! Map || j['id'] is! String || j['ok'] is! bool) return null;
    return AckPendente(
      id: j['id'] as String,
      ok: j['ok'] as bool,
      erro: j['erro'] is String ? j['erro'] as String : null,
      devolver: j['devolver'] == true,
    );
  }
}

/// As confirmações guardadas, com teto: um disco cheio de pendências não ajuda ninguém (no pior caso, um cupom
/// repetido).
class AcksGuardados {
  AcksGuardados(this.arquivo, {this.teto = 500}) {
    _carregar();
  }

  final File? arquivo;
  final int teto;
  final _lista = <AckPendente>[];

  List<AckPendente> get todos => List.unmodifiable(_lista);
  bool get vazio => _lista.isEmpty;

  void guardar(AckPendente a) {
    _lista.removeWhere((x) => x.id == a.id);
    _lista.add(a);
    if (_lista.length > teto) _lista.removeRange(0, _lista.length - teto);
    _salvar();
  }

  void tirar(String id) {
    final antes = _lista.length;
    _lista.removeWhere((x) => x.id == id);
    if (_lista.length != antes) _salvar();
  }

  void _carregar() {
    final f = arquivo;
    if (f == null || !f.existsSync()) return;
    try {
      final j = jsonDecode(f.readAsStringSync());
      if (j is List) {
        for (final item in j) {
          final a = AckPendente.doJson(item);
          if (a != null) _lista.add(a);
        }
      }
    } catch (_) {
      // Arquivo estragado: começa vazio. O Fluux devolve o cupom à fila pelo prazo.
    }
  }

  void _salvar() {
    final f = arquivo;
    if (f == null) return;
    try {
      f.parent.createSync(recursive: true);
      final tmp = File('${f.path}.tmp');
      tmp.writeAsStringSync(jsonEncode(_lista.map((a) => a.paraJson()).toList()), flush: true);
      tmp.renameSync(f.path);
    } on FileSystemException {
      // Sem disco, a pendência fica só na memória.
    }
  }
}
