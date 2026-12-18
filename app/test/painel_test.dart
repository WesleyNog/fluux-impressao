import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluux_impressao/fluux_impressao.dart';
import 'package:fluux_impressao_app/cores.dart';
import 'package:fluux_impressao_app/painel.dart';
import 'package:fluux_impressao_app/posicao_do_painel.dart';

void main() {
  final agora = DateTime(2026, 12, 18, 14, 30, 0);
  final atual = Versao.ler('0.3.0')!;
  final nova = Versao.ler('0.3.1')!;
  late StreamController<EstadoDoAgente> estados;
  late StreamController<EstadoDaAtualizacao> atualizacoes;
  late int janelas;
  late int saidas;
  late int fechamentos;
  late int pedidosDeAtualizar;

  setUp(() {
    estados = StreamController<EstadoDoAgente>.broadcast();
    atualizacoes = StreamController<EstadoDaAtualizacao>.broadcast();
    janelas = 0;
    saidas = 0;
    fechamentos = 0;
    pedidosDeAtualizar = 0;
  });
  tearDown(() async {
    await estados.close();
    await atualizacoes.close();
  });

  Future<void> montar(WidgetTester tester, {EstadoDoAgente? inicial, EstadoDaAtualizacao? atualizacao}) async {
    // O tamanho de verdade do painel: o que cabe aqui cabe na janela.
    tester.view.physicalSize = tamanhoDoPainel;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: temaDoFluux(),
        home: PainelDoAgente(
          estadoInicial: inicial ?? const EstadoDoAgente(situacao: Situacao.ok),
          estados: estados.stream,
          abrirJanela: () => janelas++,
          sair: () => saidas++,
          fechar: () => fechamentos++,
          atualizacaoInicial: atualizacao,
          atualizacoes: atualizacao == null ? null : atualizacoes.stream,
          atualizarAgora: () async => pedidosDeAtualizar++,
          agora: () => agora,
        ),
      ),
    );
  }

  final imprimindo = EstadoDoAgente(
    situacao: Situacao.ok,
    impressora: const ComoImprimir(nome: 'Boqueta', conexao: 'rede', endereco: '192.168.15.10'),
    ultimoCupom: agora.subtract(const Duration(minutes: 3)),
    impressos: 12,
  );

  testWidgets('o resumo: o estado, a impressora, o último cupom e os impressos', (tester) async {
    await montar(tester, inicial: imprimindo);
    expect(find.text(Situacao.ok.frase), findsOneWidget);
    expect(find.text('Boqueta'), findsOneWidget);
    expect(find.text('há 3 min'), findsOneWidget);
    expect(find.text('12 desde que abriu'), findsOneWidget);
    expect(find.text('Versão $versaoDoAgente'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('acompanha o agente: a falha muda a frase e conta nos impressos', (tester) async {
    await montar(tester, inicial: imprimindo);
    estados.add(imprimindo.copiar(situacao: Situacao.semConexao, falhas: 2));
    await tester.pump();
    expect(find.text(Situacao.semConexao.frase), findsOneWidget);
    expect(find.text('12 desde que abriu · 2 com falha'), findsOneWidget);
  });

  testWidgets('sem impressora e sem cupom ainda', (tester) async {
    await montar(tester, inicial: const EstadoDoAgente(situacao: Situacao.semConfig));
    expect(find.text('ainda não recebida do Fluux'), findsOneWidget);
    expect(find.text('nenhum desde que abriu'), findsOneWidget);
  });

  testWidgets('"Abrir o Fluux Impressão" abre a janela; "Sair do agente" sai; o Esc fecha', (tester) async {
    await montar(tester, inicial: imprimindo);
    await tester.tap(find.text('Abrir o Fluux Impressão'));
    expect(janelas, 1);
    await tester.tap(find.text('Sair do agente'));
    expect(saidas, 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(fechamentos, 1);
  });

  testWidgets('a versão nova: a linha com o "Atualizar agora", que some ao instalar; o rodapé à vista', (tester) async {
    await montar(
      tester,
      inicial: imprimindo.copiar(situacao: Situacao.semConexao, falhas: 3),
      atualizacao: EstadoDaAtualizacao(fase: FaseDaAtualizacao.pronta, atual: atual, nova: nova),
    );
    expect(find.text('Versão 0.3.1 disponível'), findsOneWidget);
    expect(find.text('Versão 0.3.0'), findsOneWidget);
    // A fonte do teste (cada letra um quadrado) incha o texto: aqui a linha pode cair abaixo da dobra. Na Segoe UI
    // cabe; o que precisa ficar sempre à vista é o rodapé, conferido no fim.
    await tester.ensureVisible(find.text('Atualizar agora'));
    await tester.tap(find.text('Atualizar agora'));
    expect(pedidosDeAtualizar, 1);
    atualizacoes.add(EstadoDaAtualizacao(fase: FaseDaAtualizacao.instalando, atual: atual, nova: nova));
    await tester.pump();
    expect(find.text('Atualizando para a 0.3.1…'), findsOneWidget);
    expect(find.text('Atualizar agora'), findsNothing);
    // O rodapé fica fora da rolagem: o "Abrir" e o "Sair" seguem à vista com qualquer conteúdo.
    expect(tester.getRect(find.text('Abrir o Fluux Impressão')).bottom, lessThanOrEqualTo(tamanhoDoPainel.height));
    expect(tester.getRect(find.text('Sair do agente')).bottom, lessThanOrEqualTo(tamanhoDoPainel.height));
    expect(tester.takeException(), isNull);
  });
}
