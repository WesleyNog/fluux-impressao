import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:fluux_impressao/fluux_impressao.dart';
import 'package:test/test.dart';

import 'fluux_falso.dart';

/// Uma impressora de mentira: guarda o que recebeu e falha quando mandam.
class ImpressoraFalsa implements Transporte {
  final recebidos = <List<int>>[];
  final falhas = <String?>[];

  @override
  String get descricao => 'Falsa';

  @override
  Future<ResultadoDaImpressao> imprimir(Uint8List bytes, {required String documento}) async {
    final falha = falhas.isEmpty ? null : falhas.removeAt(0);
    if (falha != null) return ResultadoDaImpressao.falhou(falha);
    recebidos.add(bytes);
    return const ResultadoDaImpressao.ok();
  }
}

const rapido = Intervalos(
  ativo: Duration(milliseconds: 5),
  ocioso: Duration(milliseconds: 10),
  depoisDaFalha: Duration(milliseconds: 10),
  semConfig: Duration(milliseconds: 10),
  tokenRecusado: Duration(milliseconds: 10),
  desligado: Duration(milliseconds: 10),
  recuoInicial: Duration(seconds: 5),
  recuoMaximo: Duration(seconds: 60),
  entreConfirmacoes: Duration(milliseconds: 1),
  sinal: Duration(milliseconds: 50),
);

void main() {
  late FluuxFalso fluux;
  late ImpressoraFalsa impressora;
  late DiarioNaMemoria diario;
  late Config? config;
  late Agente agente;

  Agente montar({AcksGuardados? acks}) => Agente(
        lerConfig: () => config,
        escolher: (_) => (transporte: impressora, erro: null),
        diario: diario,
        acks: acks,
        intervalos: rapido,
      );

  setUp(() async {
    fluux = await FluuxFalso.subir();
    impressora = ImpressoraFalsa();
    diario = DiarioNaMemoria();
    config = Config(url: fluux.url, token: FluuxFalso.tokenDoTeste);
    agente = montar();
  });
  tearDown(() => fluux.descer());

  List<String> rotas() => fluux.pedidos.map((p) => '${p.metodo} ${p.caminho.split('/').last}').toList();

  test('imprime na ordem da fila e confirma cada cupom', () async {
    fluux.enfileirar(idDoTeste(1), [1]);
    fluux.enfileirar(idDoTeste(2), [2]);
    fluux.enfileirar(idDoTeste(3), [3]);
    expect(await agente.passo(), rapido.ativo);
    expect(impressora.recebidos, [[1], [2], [3]]);
    expect(fluux.cupons.values.map((c) => c.estado), everyElement('impresso'));
    expect(rotas(), ['GET jobs', 'POST ack', 'POST ack', 'POST ack']);
    expect(agente.estado.situacao, Situacao.ok);
    expect(agente.estado.impressos, 3);
    expect(agente.estado.impressora?.nome, 'Caixa');
  });

  test('dois cupons no mesmo segundo viram dois arquivos (o nome leva o id inteiro)', () async {
    final dir = Directory.systemTemp.createTempSync('fluux_impressao_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final pasta = TransporteArquivo(dir.path, agora: () => DateTime(2026, 12, 17, 16, 32, 59));
    agente = Agente(lerConfig: () => config, escolher: (_) => (transporte: pasta, erro: null), intervalos: rapido);
    fluux.enfileirar('00000000-0000-4000-8000-000000000001', [1]);
    fluux.enfileirar('00000000-0000-4000-8000-000000000002', [2]);
    await agente.passo();
    final gravados = dir.listSync().whereType<File>().map((f) => f.readAsBytesSync()).toList();
    expect(gravados, unorderedEquals([[1], [2]]));
  });

  test('a fila vazia espera o ocioso', () async {
    expect(await agente.passo(), rapido.ocioso);
    expect(agente.estado.situacao, Situacao.ok);
  });

  test('a 1ª falha para o lote: o resto volta sem gastar tentativa', () async {
    fluux.enfileirar(idDoTeste(1), [1]);
    fluux.enfileirar(idDoTeste(2), [2]);
    fluux.enfileirar(idDoTeste(3), [3]);
    impressora.falhas.add('sem papel');
    expect(await agente.passo(), rapido.depoisDaFalha);
    expect(impressora.recebidos, isEmpty);
    final c1 = fluux.cupons[idDoTeste(1)]!;
    expect((c1.estado, c1.tentativas, c1.erro), ('pendente', 1, 'sem papel'));
    for (final id in [idDoTeste(2), idDoTeste(3)]) {
      final c = fluux.cupons[id]!;
      expect((c.estado, c.tentativas, c.devolvido), ('pendente', 0, 1));
    }
    expect(agente.estado.situacao, Situacao.falhaNaImpressora);
    expect(agente.estado.detalhe, 'sem papel');

    // Na volta seguinte a impressora voltou: sai tudo, e o estado volta ao normal.
    await agente.passo();
    expect(impressora.recebidos, [[1], [2], [3]]);
    expect(agente.estado.situacao, Situacao.ok);
  });

  test('na 3ª falha o Fluux marca o cupom como erro', () async {
    fluux.enfileirar(idDoTeste(1), [1]);
    impressora.falhas.addAll(['offline', 'offline', 'offline']);
    await agente.passo();
    await agente.passo();
    await agente.passo();
    expect(fluux.cupons[idDoTeste(1)]!.estado, 'erro');
    expect(agente.estado.falhas, 3);
  });

  test('o ok que não chegou fica guardado e vai ANTES da próxima busca', () async {
    final dir = Directory.systemTemp.createTempSync('fluux_impressao_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final arquivo = File('${dir.path}/pendentes.json');
    agente = montar(acks: AcksGuardados(arquivo));
    fluux.enfileirar(idDoTeste(1), [1]);
    fluux.acksQueFalham = 2;
    await agente.passo();
    expect(impressora.recebidos, [[1]]);
    expect(fluux.cupons[idDoTeste(1)]!.estado, 'entregue');
    expect(agente.estado.acksGuardados, 1);
    expect(arquivo.readAsStringSync(), contains(idDoTeste(1)));

    // O agente reinicia (o computador desligou): a confirmação guardada vai primeiro.
    fluux.pedidos.clear();
    agente = montar(acks: AcksGuardados(arquivo));
    await agente.passo();
    expect(rotas(), ['POST ack', 'GET jobs']);
    expect(fluux.cupons[idDoTeste(1)]!.estado, 'impresso');
    expect(impressora.recebidos, [[1]], reason: 'o cupom não pode sair em dobro');
    expect(agente.estado.acksGuardados, 0);
  });

  test('com a confirmação guardada sem chegar, não busca a fila', () async {
    final acks = AcksGuardados(null)..guardar(AckPendente(id: idDoTeste(1), ok: true));
    agente = montar(acks: acks);
    fluux.acksQueFalham = 1;
    final espera = await agente.passo();
    expect(rotas(), ['POST ack']);
    expect(espera, rapido.recuoInicial);
    expect(agente.estado.situacao, Situacao.semConexao);
  });

  test('o cupom ilegível é confirmado como falha e não vai à impressora', () async {
    fluux.enfileirar(idDoTeste(1), []);
    await agente.passo();
    expect(impressora.recebidos, isEmpty);
    expect(fluux.cupons[idDoTeste(1)]!.erro, contains('sem bytes'));
  });

  test('sem configuração espera, sem falar com o Fluux', () async {
    config = null;
    expect(await agente.passo(), rapido.semConfig);
    expect(fluux.pedidos, isEmpty);
    expect(agente.estado.situacao, Situacao.semConfig);
  });

  test('o token recusado fica de pé e avisa; o token novo vale na volta seguinte', () async {
    config = Config(url: fluux.url, token: 'flx_print_${'B' * 43}');
    expect(await agente.passo(), rapido.tokenRecusado);
    expect(agente.estado.situacao, Situacao.tokenRecusado);
    config = Config(url: fluux.url, token: FluuxFalso.tokenDoTeste);
    await agente.passo();
    expect(agente.estado.situacao, Situacao.ok);
  });

  test('a impressão desligada no Fluux espera sem erro', () async {
    fluux.desligado = true;
    expect(await agente.passo(), rapido.desligado);
    expect(agente.estado.situacao, Situacao.desligado);
  });

  test('o Fluux fora do ar: o recuo dobra até 60 s e o log não se repete', () async {
    fluux.statusFixo = 502;
    final esperas = [for (var i = 0; i < 6; i++) await agente.passo()];
    expect(esperas.map((d) => d.inSeconds), [5, 10, 20, 40, 60, 60]);
    expect(agente.estado.situacao, Situacao.semConexao);
    expect(diario.linhas.where((l) => l.contains('HTTP 502')), hasLength(1));
    fluux.statusFixo = null;
    expect(await agente.passo(), rapido.ocioso);
    expect(agente.estado.situacao, Situacao.ok);
  });

  test('o cadastro incompleto falha o 1º cupom com o motivo e devolve o resto', () async {
    agente = Agente(lerConfig: () => config, diario: diario, intervalos: rapido);
    fluux.impressora = {...fluux.impressora, 'conexao': 'usb', 'fila_windows': null};
    fluux.enfileirar(idDoTeste(1), [1]);
    fluux.enfileirar(idDoTeste(2), [2]);
    await agente.passo();
    expect(fluux.cupons[idDoTeste(1)]!.erro, contains('fila do Windows'));
    expect(fluux.cupons[idDoTeste(2)]!.devolvido, 1);
  });

  test('o sinal de vida mantém o contato e a impressora', () async {
    expect(await agente.mandarSinal(), const Duration(seconds: 30));
    expect(agente.estado.ultimoContato, isNotNull);
    expect(agente.estado.impressora?.nome, 'Caixa');
    expect(rotas(), ['POST ping']);
  });

  test('parar no meio do lote termina o cupom da vez e devolve o resto', () async {
    final lenta = _ImpressoraLenta();
    agente = Agente(
      lerConfig: () => config,
      escolher: (_) => (transporte: lenta, erro: null),
      diario: diario,
      intervalos: rapido,
    );
    for (var i = 1; i <= 3; i++) {
      fluux.enfileirar(idDoTeste(i), [i]);
    }
    final rodando = agente.rodar();
    await lenta.comecou.future;
    final parando = agente.parar();
    lenta.liberar.complete();
    await parando;
    await rodando;
    expect(fluux.cupons[idDoTeste(1)]!.estado, 'impresso');
    expect(fluux.cupons[idDoTeste(2)]!.devolvido, 1);
    expect(fluux.cupons[idDoTeste(3)]!.devolvido, 1);
    expect(agente.estado.situacao, Situacao.parado);
  });

  test('acordar interrompe a espera: o token colado vale na hora', () async {
    config = null;
    agente = Agente(
      lerConfig: () => config,
      escolher: (_) => (transporte: impressora, erro: null),
      diario: diario,
      intervalos: const Intervalos(semConfig: Duration(minutes: 5), sinal: Duration(minutes: 5)),
    );
    final rodando = agente.rodar();
    await _ate(() => agente.estado.situacao == Situacao.semConfig);
    fluux.enfileirar(idDoTeste(1), [1]);
    config = Config(url: fluux.url, token: FluuxFalso.tokenDoTeste);
    agente.acordar();
    await _ate(() => impressora.recebidos.isNotEmpty);
    await agente.parar();
    await rodando;
  });

  test('rodando, o estado vai ao disco e a fila sai sozinha', () async {
    final dir = Directory.systemTemp.createTempSync('fluux_impressao_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final estado = File('${dir.path}/estado.json');
    agente = Agente(
      lerConfig: () => config,
      escolher: (_) => (transporte: impressora, erro: null),
      diario: diario,
      arquivoDeEstado: estado,
      intervalos: rapido,
    );
    final rodando = agente.rodar();
    fluux.enfileirar(idDoTeste(1), [7]);
    await _ate(() => impressora.recebidos.isNotEmpty);
    await _ate(() => estado.existsSync() && estado.readAsStringSync().contains('"impressos": 1'));
    await agente.parar();
    await rodando;
    expect(rotas(), contains('POST ping'));
    expect(estado.readAsStringSync(), contains('"situacao"'));
  });
}

class _ImpressoraLenta implements Transporte {
  final comecou = Completer<void>();
  final liberar = Completer<void>();

  @override
  String get descricao => 'Lenta';

  @override
  Future<ResultadoDaImpressao> imprimir(Uint8List bytes, {required String documento}) async {
    if (!comecou.isCompleted) comecou.complete();
    await liberar.future;
    return const ResultadoDaImpressao.ok();
  }
}

Future<void> _ate(bool Function() condicao) async {
  final limite = DateTime.now().add(const Duration(seconds: 5));
  while (!condicao()) {
    if (DateTime.now().isAfter(limite)) fail('a condição não chegou em 5 s');
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}
