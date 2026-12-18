import 'dart:ui';

/// O painel do clique no ícone (pedido do dono em 18/12/2026): pequeno e colado ao ícone, como os do Wi-Fi e do volume.
const tamanhoDoPainel = Size(340, 392);

/// Onde fica a barra de tarefas (ou a barra de menus, no Mac).
enum Borda { embaixo, emCima, esquerda, direita }

/// A barra fica do lado em que o ícone sai da área útil da tela. Com o ícone dentro dela (a barra que se esconde
/// sozinha, ou o ícone escondido na setinha ^ dos ocultos), não dá para saber: nulo.
Borda? bordaDaBarra(Rect icone, Rect areaUtil) {
  final c = icone.center;
  if (c.dy >= areaUtil.bottom) return Borda.embaixo;
  if (c.dy <= areaUtil.top) return Borda.emCima;
  if (c.dx <= areaUtil.left) return Borda.esquerda;
  if (c.dx >= areaUtil.right) return Borda.direita;
  return null;
}

/// O ícone que serve para posicionar: o retângulo de verdade. A bandeja devolve nulo sem ícone, e zeros quando o
/// Windows não acha o ícone.
Rect? iconeValido(Rect? icone) => icone == null || icone.width <= 0 || icone.height <= 0 ? null : icone;

double _entre(double v, double min, double max) => max < min ? min : v.clamp(min, max);

/// Onde o painel abre, em pontos lógicos (as mesmas unidades da bandeja, da tela e da janela).
///
/// - Barra embaixo ou em cima: o painel centraliza no ícone, colado à barra, sem passar das bordas da tela.
/// - Barra na lateral: colado à barra, na altura do ícone.
/// - Sem ícone, ou sem saber a borda: no canto de baixo à direita, perto do relógio.
Offset posicaoDoPainel({
  required Rect? icone,
  required Rect areaUtil,
  Size painel = tamanhoDoPainel,
  double margem = 8,
}) {
  final minX = areaUtil.left + margem;
  final maxX = areaUtil.right - painel.width - margem;
  final minY = areaUtil.top + margem;
  final maxY = areaUtil.bottom - painel.height - margem;
  // Na tela menor que o painel, o canto de cima à esquerda: nunca coordenada fora da tela.
  final direita = _entre(maxX, minX, maxX);
  final baixo = _entre(maxY, minY, maxY);
  final i = iconeValido(icone);
  final borda = i == null ? null : bordaDaBarra(i, areaUtil);
  return switch (borda) {
    Borda.embaixo => Offset(_entre(i!.center.dx - painel.width / 2, minX, maxX), baixo),
    Borda.emCima => Offset(_entre(i!.center.dx - painel.width / 2, minX, maxX), minY),
    Borda.esquerda => Offset(minX, _entre(i!.center.dy - painel.height / 2, minY, maxY)),
    Borda.direita => Offset(direita, _entre(i!.center.dy - painel.height / 2, minY, maxY)),
    null => Offset(direita, baixo),
  };
}

/// A tela do ícone: a área útil que o contém, com folga para a barra de tarefas (que fica fora dela). Sem ícone, ou
/// sem nenhuma que o contenha, a tela principal.
Rect escolherAreaUtil(List<Rect> areasUteis, Rect? icone, Rect principal, {double folga = 120}) {
  final i = iconeValido(icone);
  if (i == null) return principal;
  for (final a in areasUteis) {
    if (a.inflate(folga).contains(i.center)) return a;
  }
  return principal;
}
