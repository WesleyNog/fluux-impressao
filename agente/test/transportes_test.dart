import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:fluux_impressao/fluux_impressao.dart';
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('fluux_impressao_'));
  tearDown(() => tmp.deleteSync(recursive: true));

  group('arquivo', () {
    test('grava os bytes exatos num .prn com a hora e o documento no nome', () async {
      final t = TransporteArquivo('${tmp.path}/cupons', agora: () => DateTime(2026, 12, 17, 9, 5, 7));
      final bytes = Uint8List.fromList([0x1b, 0x40, 0xe7, 0x0a, 0x1d, 0x56, 0x42, 0x00]);
      final r = await t.imprimir(bytes, documento: 'Fluux cupom 0000abcd');
      expect(r.ok, isTrue);
      final gravados = Directory('${tmp.path}/cupons').listSync().whereType<File>().toList();
      expect(gravados, hasLength(1));
      expect(gravados.single.path, endsWith('20261217-090507-Fluuxcupom0000abcd.prn'));
      expect(gravados.single.readAsBytesSync(), bytes);
    });

    test('a pasta que não dá para criar vira falha, sem lançar', () async {
      final arquivo = File('${tmp.path}/um-arquivo')..writeAsStringSync('x');
      final r = await TransporteArquivo('${arquivo.path}/dentro').imprimir(Uint8List(1), documento: 'x');
      expect(r.ok, isFalse);
      expect(r.erro, contains('não consegui gravar'));
    });
  });

  group('rede', () {
    test('manda os bytes crus na porta e fecha', () async {
      final servidor = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final recebido = Completer<List<int>>();
      servidor.listen((s) async {
        final tudo = <int>[];
        await s.forEach(tudo.addAll);
        recebido.complete(tudo);
      });
      final bytes = Uint8List.fromList(List.generate(3000, (i) => i % 256));
      final r = await TransporteRede('127.0.0.1', servidor.port).imprimir(bytes, documento: 'x');
      expect(r.ok, isTrue);
      expect(await recebido.future, bytes);
      await servidor.close();
    });

    test('a impressora desligada (porta fechada) vira falha com a frase para a casa', () async {
      final livre = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final porta = livre.port;
      await livre.close();
      // No Windows a conexão recusada leva uns 2 s (ele tenta de novo): a frase vale no prazo e na recusa.
      final r = await TransporteRede('127.0.0.1', porta, prazo: const Duration(seconds: 8)).imprimir(Uint8List(1), documento: 'x');
      expect(r.ok, isFalse);
      expect(r.erro, contains('ligada e na rede'));
    });
  });

  group('escolher', () {
    ComoImprimir c(String conexao, {String? fila, String? endereco, int? porta, String? pasta}) => ComoImprimir(
        nome: 'Caixa', conexao: conexao, filaWindows: fila, endereco: endereco, porta: porta, pasta: pasta);

    test('cada conexão vira o seu transporte', () {
      expect(escolherTransporte(c('usb', fila: 'EPSON TM-T20')).transporte, isA<TransporteSpooler>());
      expect(escolherTransporte(c('rede', endereco: '192.168.0.50')).transporte?.descricao, 'Rede · 192.168.0.50:9100');
      expect(escolherTransporte(c('arquivo', pasta: tmp.path)).transporte, isA<TransporteArquivo>());
    });

    test('o cadastro incompleto vira o motivo', () {
      expect(escolherTransporte(c('usb')).erro, contains('fila do Windows'));
      expect(escolherTransporte(c('rede')).erro, contains('IP'));
      expect(escolherTransporte(c('rede', endereco: '10.0.0.1', porta: 70000)).erro, contains('porta'));
      expect(escolherTransporte(c('bluetooth')).erro, contains('desconhecida'));
    });

    test('a pasta do teste só vale absoluta e sem ..', () {
      expect(conferirPasta(''), isNotNull);
      expect(conferirPasta('cupons'), contains('caminho completo'));
      expect(conferirPasta('${tmp.path}/../etc'), contains('..'));
      expect(conferirPasta(tmp.path), isNull);
    });
  });

  test('o USB fora do Windows avisa; no Windows, a fila que não existe vira falha, sem lançar', () async {
    final r = await TransporteSpooler('Fluux fila que nao existe').imprimir(Uint8List(1), documento: 'x');
    expect(r.ok, isFalse);
    if (!Platform.isWindows) expect(r.erro, contains('só funciona no Windows'));
  });
}
