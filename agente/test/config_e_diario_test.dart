import 'dart:io';

import 'package:fluux_impressao/fluux_impressao.dart';
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('fluux_impressao_'));
  tearDown(() => tmp.deleteSync(recursive: true));

  final token = 'flx_print_${'a1_-' * 10}abc';

  group('configuração', () {
    test('grava e lê de volta; sem url, a de produção com www', () {
      final f = File('${tmp.path}/config.json');
      Config(url: 'https://www.meufluux.com.br/', token: token).gravar(f);
      final lido = Config.ler(f);
      expect(lido.erro, isNull);
      expect(lido.config!.url, 'https://www.meufluux.com.br', reason: 'a barra do fim sai');
      f.writeAsStringSync('{"token": "$token"}');
      expect(Config.ler(f).config!.url, urlPadrao);
      expect(urlPadrao, startsWith('https://www.'));
    });

    test('recusa o que falta, o token torto e o http fora do localhost', () {
      final f = File('${tmp.path}/config.json');
      expect(Config.ler(f).erro, contains('falta'));
      f.writeAsStringSync('não é json');
      expect(Config.ler(f).erro, contains('JSON'));
      f.writeAsStringSync('{"token": "flx_live_abc"}');
      expect(Config.ler(f).erro, contains('flx_print_'));
      f.writeAsStringSync('{"token": "$token", "url": "http://www.meufluux.com.br"}');
      expect(Config.ler(f).erro, contains('https'));
      f.writeAsStringSync('{"token": "$token", "url": "http://localhost:3000/"}');
      expect(Config.ler(f).config!.url, 'http://localhost:3000');
    });

    test('a leitura em arquivo só relê quando o arquivo muda, e anota o erro uma vez', () {
      final f = File('${tmp.path}/config.json');
      final erros = <String>[];
      final leitor = ConfigEmArquivo(f, aoErrar: erros.add);
      expect(leitor.ler(), isNull);
      expect(leitor.ler(), isNull);
      expect(erros, hasLength(1));
      Config(url: urlPadrao, token: token).gravar(f);
      expect(leitor.ler()?.token, token);
    });
  });

  test('o log gira em 1 MB e guarda 5 arquivos', () {
    final f = File('${tmp.path}/agente.log');
    final d = DiarioEmArquivo(f, maxBytes: 100, arquivos: 3);
    for (var i = 0; i < 40; i++) {
      d.anotar('linha $i ${'x' * 20}');
    }
    final nomes = tmp.listSync().map((e) => e.uri.pathSegments.last).toSet();
    expect(nomes, {'agente.log', 'agente.log.1', 'agente.log.2'});
    expect(f.readAsStringSync(), contains('linha 39'));
  });

  test('a trava deixa um agente só por computador: o 2º sai com o código 3', () async {
    final arquivos = Arquivos(tmp);
    final trava = travarInstancia(arquivos.trava);
    expect(trava, isNotNull);
    // A trava do sistema vale por processo: o 2º agente tem de ser outro processo.
    final r = await Process.run(Platform.resolvedExecutable, ['run', 'bin/fluux_impressao.dart', '--dados', tmp.path]);
    trava!.closeSync();
    expect(r.exitCode, 3, reason: '${r.stdout}${r.stderr}');
    // Só o trecho sem acento: no Windows a saída do outro processo pode vir noutra codificação.
    expect(r.stderr, contains('um agente rodando'));
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('as confirmações guardadas sobrevivem ao reinício, sem repetir e com teto', () {
    final f = File('${tmp.path}/pendentes.json');
    final a = AcksGuardados(f, teto: 3);
    for (var i = 0; i < 5; i++) {
      a.guardar(AckPendente(id: 'c$i', ok: true));
    }
    a.guardar(const AckPendente(id: 'c4', ok: false, erro: 'x', devolver: true));
    final relido = AcksGuardados(f, teto: 3);
    expect(relido.todos.map((x) => x.id), ['c2', 'c3', 'c4']);
    expect(relido.todos.last.devolver, isTrue);
    relido.tirar('c3');
    expect(AcksGuardados(f).todos.map((x) => x.id), ['c2', 'c4']);
  });
}
