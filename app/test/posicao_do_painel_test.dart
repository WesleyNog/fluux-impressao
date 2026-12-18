import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:fluux_impressao_app/posicao_do_painel.dart';

void main() {
  // Uma tela 1920×1080 com a barra de 48 embaixo: a área útil vai até 1032.
  const areaComBarraEmbaixo = Rect.fromLTWH(0, 0, 1920, 1032);
  const p = tamanhoDoPainel;

  group('posicaoDoPainel', () {
    test('barra embaixo: centraliza no ícone, colado à barra', () {
      const icone = Rect.fromLTWH(1700, 1040, 24, 32);
      final o = posicaoDoPainel(icone: icone, areaUtil: areaComBarraEmbaixo);
      expect(o.dx, 1712 - p.width / 2);
      expect(o.dy, 1032 - p.height - 8);
    });

    test('o ícone perto do canto não leva o painel para fora da tela', () {
      const icone = Rect.fromLTWH(1890, 1040, 24, 32);
      expect(posicaoDoPainel(icone: icone, areaUtil: areaComBarraEmbaixo).dx, 1920 - p.width - 8);
      const naEsquerda = Rect.fromLTWH(4, 1040, 24, 32);
      expect(posicaoDoPainel(icone: naEsquerda, areaUtil: areaComBarraEmbaixo).dx, 8);
    });

    test('barra em cima (e a barra de menus do Mac): colado ao topo da área útil', () {
      const area = Rect.fromLTWH(0, 25, 1512, 957);
      const icone = Rect.fromLTWH(1200, 0, 24, 24);
      final o = posicaoDoPainel(icone: icone, areaUtil: area);
      expect(o, Offset(1212 - p.width / 2, 25 + 8));
    });

    test('barras laterais: colado à barra, na altura do ícone', () {
      const areaEsq = Rect.fromLTWH(62, 0, 1858, 1080);
      final esq = posicaoDoPainel(icone: const Rect.fromLTWH(20, 600, 24, 24), areaUtil: areaEsq);
      expect(esq, Offset(70, 612 - p.height / 2));
      const areaDir = Rect.fromLTWH(0, 0, 1858, 1080);
      final dir = posicaoDoPainel(icone: const Rect.fromLTWH(1880, 1060, 24, 24), areaUtil: areaDir);
      expect(dir, Offset(1858 - p.width - 8, 1080 - p.height - 8));
    });

    test('sem ícone, com zeros, ou com o ícone dentro da área útil: o canto de baixo à direita', () {
      const canto = Offset(1920 - 340 - 8, 1032 - 392 - 8);
      expect(posicaoDoPainel(icone: null, areaUtil: areaComBarraEmbaixo), canto);
      expect(posicaoDoPainel(icone: Rect.zero, areaUtil: areaComBarraEmbaixo), canto);
      // A barra que se esconde sozinha, ou o ícone na setinha dos ocultos.
      expect(posicaoDoPainel(icone: const Rect.fromLTWH(1700, 980, 24, 24), areaUtil: areaComBarraEmbaixo), canto);
    });

    test('tela menor que o painel: fica no canto de cima à esquerda, sem coordenada negativa', () {
      const pequena = Rect.fromLTWH(0, 0, 300, 300);
      expect(posicaoDoPainel(icone: const Rect.fromLTWH(280, 310, 16, 16), areaUtil: pequena), const Offset(8, 8));
    });
  });

  group('escolherAreaUtil', () {
    const principal = Rect.fromLTWH(0, 0, 1920, 1032);
    const segunda = Rect.fromLTWH(1920, 0, 1280, 984);

    test('a tela que contém o ícone, contando a barra fora da área útil', () {
      expect(escolherAreaUtil([principal, segunda], const Rect.fromLTWH(3100, 1000, 24, 24), principal), segunda);
      expect(escolherAreaUtil([segunda, principal], const Rect.fromLTWH(1700, 1040, 24, 32), principal), principal);
    });

    test('sem ícone ou fora de todas: a principal', () {
      expect(escolherAreaUtil([segunda], null, principal), principal);
      expect(escolherAreaUtil([segunda], const Rect.fromLTWH(-900, -900, 24, 24), principal), principal);
    });
  });
}
