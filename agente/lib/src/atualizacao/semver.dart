/// Uma versão `X.Y.Z` com o pré-lançamento opcional (`0.2.0-teste.3`), comparada como o semver: os números primeiro, e
/// a versão com pré-lançamento vem ANTES da mesma sem ele (`0.2.0-teste.3 < 0.2.0`).
class Versao implements Comparable<Versao> {
  const Versao(this.maior, this.menor, this.correcao, [this.pre = const []]);

  final int maior;
  final int menor;
  final int correcao;
  final List<String> pre;

  static final _formato = RegExp(r'^(\d{1,6})\.(\d{1,6})\.(\d{1,6})(?:-([0-9A-Za-z.-]{1,30}))?$');

  static Versao? ler(String texto) {
    final m = _formato.firstMatch(texto.trim());
    if (m == null) return null;
    final pre = m.group(4);
    return Versao(int.parse(m.group(1)!), int.parse(m.group(2)!), int.parse(m.group(3)!),
        pre == null ? const [] : pre.split('.'));
  }

  bool get ehDeDesenvolvimento => pre.contains('dev');

  bool operator >(Versao outra) => compareTo(outra) > 0;

  @override
  int compareTo(Versao o) {
    for (final (a, b) in [(maior, o.maior), (menor, o.menor), (correcao, o.correcao)]) {
      if (a != b) return a.compareTo(b);
    }
    if (pre.isEmpty || o.pre.isEmpty) return (pre.isEmpty ? 1 : 0) - (o.pre.isEmpty ? 1 : 0);
    for (var i = 0; i < pre.length && i < o.pre.length; i++) {
      final (a, b) = (pre[i], o.pre[i]);
      final (na, nb) = (int.tryParse(a), int.tryParse(b));
      final c = na != null && nb != null
          ? na.compareTo(nb)
          : na != null
              ? -1
              : nb != null
                  ? 1
                  : a.compareTo(b);
      if (c != 0) return c;
    }
    return pre.length.compareTo(o.pre.length);
  }

  @override
  bool operator ==(Object other) => other is Versao && compareTo(other) == 0;

  @override
  int get hashCode => Object.hash(maior, menor, correcao, pre.join('.'));

  @override
  String toString() => '$maior.$menor.$correcao${pre.isEmpty ? '' : '-${pre.join('.')}'}';
}
