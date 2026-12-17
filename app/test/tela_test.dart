import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluux_impressao/fluux_impressao.dart';
import 'package:fluux_impressao_app/cores.dart';
import 'package:fluux_impressao_app/tela.dart';

void main() {
  final agora = DateTime(2026, 12, 17, 14, 30, 0);
  late StreamController<EstadoDoAgente> estados;
  late String? token;
  late List<String> salvos;
  late bool abreComOWindows;
  late int saidas;

  setUp(() {
    estados = StreamController<EstadoDoAgente>.broadcast();
    token = null;
    salvos = [];
    abreComOWindows = false;
    saidas = 0;
  });
  tearDown(() => estados.close());

  Future<void> montar(WidgetTester tester, {EstadoDoAgente? inicial}) async {
    tester.view.physicalSize = const Size(480, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: temaDoFluux(),
      home: TelaDoAgente(
        estadoInicial: inicial ?? const EstadoDoAgente(situacao: Situacao.semConfig),
        estados: estados.stream,
        finalDoToken: () => token?.substring(token!.length - 4),
        salvarToken: (t) async {
          if (!formatoDoToken.hasMatch(t)) return 'Esse não é um token de impressora do Fluux.';
          salvos.add(t);
          token = t;
          return null;
        },
        abreComOWindows: () async => abreComOWindows,
        mudarAbrirComOWindows: (v) async => abreComOWindows = v,
        abrirPasta: () {},
        sair: () async => saidas++,
        agora: () => agora,
      ),
    ));
    await tester.pump();
  }

  testWidgets('sem token, pede o token; o torto mostra o erro no campo', (tester) async {
    await montar(tester);
    expect(find.text('Falta colar o token da impressora'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'flx_live_abc');
    await tester.tap(find.text('Salvar o token'));
    await tester.pump();
    expect(find.text('Esse não é um token de impressora do Fluux.'), findsOneWidget);
    expect(salvos, isEmpty);
  });

  testWidgets('o token certo é salvo e some da tela, ficando só o final', (tester) async {
    await montar(tester);
    final certo = 'flx_print_${'x' * 39}WXYZ';
    await tester.enterText(find.byType(TextField), certo);
    await tester.tap(find.text('Salvar o token'));
    await tester.pumpAndSettle();
    expect(salvos, [certo]);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('flx_print_••••••••WXYZ'), findsOneWidget);
    expect(find.textContaining('x' * 39), findsNothing, reason: 'o token inteiro nunca fica na tela');
    await tester.tap(find.text('Trocar o token'));
    await tester.pump();
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('Cancelar'), findsOneWidget);
  });

  testWidgets('o estado do agente aparece ao vivo, com a impressora e os tempos', (tester) async {
    await montar(tester);
    estados.add(EstadoDoAgente(
      situacao: Situacao.ok,
      impressora: const ComoImprimir(nome: 'Caixa', conexao: 'usb', filaWindows: 'EPSON TM-T20'),
      ultimoContato: agora.subtract(const Duration(seconds: 12)),
      ultimoCupom: DateTime(2026, 12, 17, 12, 5),
      impressos: 7,
    ));
    await tester.pump();
    expect(find.text('Pronto para imprimir'), findsOneWidget);
    expect(find.text('Caixa'), findsOneWidget);
    expect(find.text('USB · EPSON TM-T20'), findsOneWidget);
    expect(find.text('há 12 s'), findsOneWidget);
    expect(find.text('às 12h05'), findsOneWidget);
    expect(find.text('7'), findsOneWidget);
  });

  testWidgets('a falha mostra a frase para o caixa e o motivo técnico', (tester) async {
    await montar(tester, inicial: const EstadoDoAgente(situacao: Situacao.ok));
    estados.add(const EstadoDoAgente(
      situacao: Situacao.falhaNaImpressora,
      detalhe: 'a impressora não recebeu o cupom em 15 s (estado: impressora offline)',
      falhas: 1,
    ));
    await tester.pump();
    expect(find.textContaining('O último cupom não saiu'), findsOneWidget);
    expect(find.textContaining('impressora offline'), findsOneWidget);
    expect(find.text('Falhas desde que abriu'), findsOneWidget);
  });

  testWidgets('sair pergunta antes; "Continuar rodando" não sai', (tester) async {
    await montar(tester);
    await tester.ensureVisible(find.text('Sair do agente'));
    await tester.tap(find.text('Sair do agente'));
    await tester.pumpAndSettle();
    expect(find.text('Sair do agente?'), findsOneWidget);
    await tester.tap(find.text('Continuar rodando'));
    await tester.pumpAndSettle();
    expect(saidas, 0);
    await tester.tap(find.text('Sair do agente'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(OutlinedButton, 'Sair'));
    await tester.pumpAndSettle();
    expect(saidas, 1);
  });

  testWidgets('o interruptor de abrir com o Windows lê e grava', (tester) async {
    await montar(tester);
    await tester.pump();
    final interruptor = find.byType(Switch);
    expect(tester.widget<Switch>(interruptor).value, isFalse);
    await tester.ensureVisible(interruptor);
    await tester.tap(interruptor);
    await tester.pumpAndSettle();
    expect(abreComOWindows, isTrue);
    expect(tester.widget<Switch>(interruptor).value, isTrue);
  });

  test('haQuanto e o grupo do ícone', () {
    expect(haQuanto(agora.subtract(const Duration(seconds: 3)), agora), 'agora há pouco');
    expect(haQuanto(agora.subtract(const Duration(minutes: 3)), agora), 'há 3 min');
    expect(haQuanto(DateTime(2026, 12, 16, 9, 7), agora), 'em 16/12 às 9h07');
    expect(grupoDe(Situacao.ok), Grupo.pronto);
    expect(grupoDe(Situacao.semConexao), Grupo.atencao);
    expect(grupoDe(Situacao.tokenRecusado), Grupo.atencao);
    expect(grupoDe(Situacao.desligado), Grupo.parado);
  });
}
