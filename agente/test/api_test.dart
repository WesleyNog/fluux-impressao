import 'package:fluux_impressao/fluux_impressao.dart';
import 'package:test/test.dart';

import 'fluux_falso.dart';

void main() {
  late FluuxFalso fluux;
  late ClienteDoFluux cliente;

  setUp(() async {
    fluux = await FluuxFalso.subir();
    cliente = ClienteDoFluux(Config(url: fluux.url, token: FluuxFalso.tokenDoTeste));
  });
  tearDown(() async {
    cliente.fechar();
    await fluux.descer();
  });

  test('busca os cupons com o token no cabeçalho e devolve os bytes decodificados', () async {
    fluux.enfileirar(idDoTeste(1), [0x1b, 0x40, 0x41, 0x0a]);
    final r = await cliente.buscarCupons();
    expect(r.desligado, isFalse);
    expect(r.cupons, hasLength(1));
    expect(r.cupons.single.id, idDoTeste(1));
    expect(r.cupons.single.tentativa, 1);
    expect(r.cupons.single.bytes, [0x1b, 0x40, 0x41, 0x0a]);
    expect(r.impressora?.nome, 'Caixa');
    expect(r.impressora?.conexao, 'arquivo');
    expect(fluux.pedidos.single.autorizacao, 'Bearer ${FluuxFalso.tokenDoTeste}');
  });

  test('o cupom sem bytes legíveis vem à parte, para ser confirmado como falha', () async {
    fluux.enfileirar(idDoTeste(1), []);
    final r = await cliente.buscarCupons();
    expect(r.cupons, isEmpty);
    expect(r.ilegiveis.single.id, idDoTeste(1));
  });

  test('com a impressão desligada, a busca vem vazia e marcada', () async {
    fluux.desligado = true;
    final r = await cliente.buscarCupons();
    expect(r.desligado, isTrue);
    expect(r.cupons, isEmpty);
  });

  test('o token recusado vira TokenRecusado, que não se repete', () async {
    fluux.token = 'flx_print_${'B' * 43}';
    await expectLater(cliente.buscarCupons(), throwsA(isA<TokenRecusado>()));
  });

  test('o 5xx se repete; o redirecionamento não é seguido e não se repete', () async {
    fluux.statusFixo = 503;
    await expectLater(
      cliente.buscarCupons(),
      throwsA(isA<ErroDoFluux>().having((e) => e.repetir, 'repetir', isTrue).having((e) => e.status, 'status', 503)),
    );
    fluux.statusFixo = 307;
    await expectLater(
      cliente.buscarCupons(),
      throwsA(isA<ErroDoFluux>().having((e) => e.repetir, 'repetir', isFalse).having((e) => e.motivo, 'motivo', contains('www'))),
    );
  });

  test('sem servidor, o erro de rede se repete', () async {
    final porta = Uri.parse(fluux.url).port;
    await fluux.descer();
    final semNinguem = ClienteDoFluux(Config(url: 'http://127.0.0.1:$porta', token: FluuxFalso.tokenDoTeste));
    await expectLater(
      semNinguem.buscarCupons(),
      throwsA(isA<ErroDoFluux>().having((e) => e.repetir, 'repetir', isTrue)),
    );
    semNinguem.fechar();
    fluux = await FluuxFalso.subir();
  });

  test('a confirmação manda o corpo do contrato e devolve o estado gravado', () async {
    fluux.enfileirar(idDoTeste(1), [1]);
    fluux.enfileirar(idDoTeste(2), [2]);
    await cliente.buscarCupons();
    expect(await cliente.confirmar(idDoTeste(1), ok: true), 'impresso');
    expect(await cliente.confirmar(idDoTeste(2), ok: false, erro: 'x' * 900, devolver: true), 'pendente');
    final corpos = fluux.pedidos.where((p) => p.caminho.endsWith('/ack')).map((p) => p.corpo as Map).toList();
    expect(corpos[0], {'id': idDoTeste(1), 'ok': true});
    expect(corpos[1]['devolver'], isTrue);
    expect((corpos[1]['erro'] as String).length, 500);
    expect(fluux.cupons[idDoTeste(2)]!.tentativas, 0);
  });

  test('o cupom de outra impressora (404) devolve nulo', () async {
    expect(await cliente.confirmar(idDoTeste(9), ok: true), isNull);
  });

  test('a confirmação com a impressão desligada não conta como entregue', () async {
    fluux.desligado = true;
    await expectLater(
      cliente.confirmar(idDoTeste(1), ok: true),
      throwsA(isA<ErroDoFluux>().having((e) => e.repetir, 'repetir', isTrue)),
    );
  });

  test('o sinal manda a versão e lê o próximo intervalo e a impressora', () async {
    final s = await cliente.sinal();
    expect(s.proximoSinalS, 30);
    expect(s.impressora?.nome, 'Caixa');
    expect(s.desligado, isFalse);
    expect(fluux.pedidos.single.corpo, {'versao': versaoDoAgente});
    expect(RegExp(r'^[0-9A-Za-z.+-]{1,40}$').hasMatch(versaoDoAgente), isTrue);
  });
}
