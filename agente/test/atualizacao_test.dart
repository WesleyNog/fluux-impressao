import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:fluux_impressao/fluux_impressao.dart';
import 'package:test/test.dart';

final _semente = List<int>.filled(32, 7);
final _outraSemente = List<int>.filled(32, 9);
final _bytesDoInstalador = List<int>.generate(4096, (i) => (i * 31) % 256);

Versao v(String texto) => Versao.ler(texto)!;

Future<Manifesto> manifestoDe(String versao, {List<int>? bytes, List<int>? semente}) async {
  final b = bytes ?? _bytesDoInstalador;
  return Manifesto.assinar(
    semente: semente ?? _semente,
    versao: v(versao),
    arquivo: 'FluuxImpressao-instalador-$versao.exe',
    tamanho: b.length,
    sha256: sha256.convert(b).toString(),
  );
}

/// O GitHub de mentira: `/latest/versao.json` e `/dl/v<versao>/<arquivo>`.
class GitHubFalso {
  GitHubFalso._(this._servidor);

  final HttpServer _servidor;
  Object? versaoJson;
  List<int> instalador = _bytesDoInstalador;
  String? redirecionarVersaoPara;
  int downloads = 0;

  static Future<GitHubFalso> subir() async {
    final s = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final g = GitHubFalso._(s);
    s.listen(g._atender);
    return g;
  }

  OrigemDasVersoes get origem => OrigemDasVersoes(
        manifesto: Uri.parse('http://127.0.0.1:${_servidor.port}/latest/versao.json'),
        downloads: Uri.parse('http://127.0.0.1:${_servidor.port}/dl/'),
        hosts: const {},
        permitirHttpLocal: true,
      );

  Future<void> _atender(HttpRequest r) async {
    final caminho = r.uri.path;
    if (caminho == '/latest/versao.json') {
      final destino = redirecionarVersaoPara;
      if (destino != null) {
        r.response
          ..statusCode = 302
          ..headers.set(HttpHeaders.locationHeader, destino);
      } else if (versaoJson == null) {
        r.response.statusCode = 404;
      } else {
        r.response.write(jsonEncode(versaoJson));
      }
    } else if (caminho == '/latest/redirecionado') {
      r.response
        ..statusCode = 302
        ..headers.set(HttpHeaders.locationHeader, '/latest/versao.json');
    } else if (caminho.startsWith('/dl/')) {
      downloads++;
      r.response.add(instalador);
    } else {
      r.response.statusCode = 404;
    }
    await r.response.close();
  }

  Future<void> fechar() => _servidor.close(force: true);
}

void main() {
  group('versão', () {
    test('compara como o semver', () {
      expect(v('0.2.0') > v('0.1.0'), isTrue);
      expect(v('0.10.0') > v('0.9.9'), isTrue);
      expect(v('1.0.0') > v('0.99.99'), isTrue);
      expect(v('0.2.0') > v('0.2.0-teste.3'), isTrue);
      expect(v('0.2.0-teste.10') > v('0.2.0-teste.2'), isTrue);
      expect(v('0.2.0-b') > v('0.2.0-a'), isTrue);
      expect(v('0.2.0') == v('0.2.0'), isTrue);
      expect(v('0.2.0') > v('0.2.0'), isFalse);
      expect(v('0.1.0') > v('0.2.0'), isFalse);
    });

    test('recusa o que não é versão', () {
      for (final t in ['v0.2.0', '0.2', '0.2.0-', 'a.b.c', '', '0.2.0-a b', '1.2.3.4']) {
        expect(Versao.ler(t), isNull, reason: t);
      }
      expect(Versao.ler(' 0.2.0 ')?.toString(), '0.2.0', reason: 'espaço nas pontas sai');
    });

    test('a versão de desenvolvimento é a do build local', () {
      expect(v('0.1.0-dev').ehDeDesenvolvimento, isTrue);
      expect(v('0.2.0').ehDeDesenvolvimento, isFalse);
      expect(Versao.ler(versaoDoAgente), isNotNull, reason: 'a versão do agente precisa ser semver');
    });
  });

  group('manifesto', () {
    late String chave;
    setUpAll(() async => chave = await Manifesto.chavePublicaDa(_semente));

    test('a assinatura do build confere com a chave dele', () async {
      final m = await manifestoDe('0.2.0');
      expect(await m.assinaturaConfere(chave), isTrue);
      final relido = Manifesto.ler(jsonDecode(jsonEncode(m.paraJson()))).manifesto!;
      expect(await relido.assinaturaConfere(chave), isTrue);
    });

    test('mudar qualquer campo, ou outra chave, não confere', () async {
      final m = await manifestoDe('0.2.0');
      Future<bool> com(Map<String, Object?> troca) async =>
          (Manifesto.ler({...m.paraJson(), ...troca}).manifesto!).assinaturaConfere(chave);
      expect(await com({'versao': '0.3.0'}), isFalse);
      expect(await com({'arquivo': 'FluuxImpressao-instalador-0.3.0.exe'}), isFalse);
      expect(await com({'tamanho': m.tamanho + 1}), isFalse);
      expect(await com({'sha256': 'f' * 64}), isFalse);
      expect(await m.assinaturaConfere(await Manifesto.chavePublicaDa(_outraSemente)), isFalse);
      expect(await m.assinaturaConfere('nao-e-base64'), isFalse);
      expect(await com({'assinatura': base64Encode(List.filled(64, 0))}), isFalse);
    });

    test('recusa o versao.json que não serve', () async {
      final ok = (await manifestoDe('0.2.0')).paraJson();
      String? erro(Object? json) => Manifesto.ler(json).erro;
      expect(erro('texto'), contains('objeto'));
      expect(erro({...ok, 'produto': 'outro'}), contains('Fluux'));
      expect(erro({...ok, 'versao': 'v1'}), contains('versão'));
      expect(erro({...ok, 'arquivo': '../FluuxImpressao-instalador-0.2.0.exe'}), contains('nome'));
      expect(erro({...ok, 'arquivo': 'outro.exe'}), contains('nome'));
      expect(erro({...ok, 'tamanho': 10}), contains('tamanho'));
      expect(erro({...ok, 'sha256': 'XYZ'}), contains('SHA'));
      expect(erro({...ok, 'assinatura': ''}), contains('assinatura'));
      expect(erro(ok), isNull);
    });

    test('a chave embutida no agente é uma chave Ed25519', () {
      expect(base64Decode(chavePublicaDasVersoes), hasLength(32));
    });
  });

  group('atualizador', () {
    late GitHubFalso github;
    late Directory pasta;
    late String chave;

    setUpAll(() async => chave = await Manifesto.chavePublicaDa(_semente));
    setUp(() async {
      github = await GitHubFalso.subir();
      pasta = await Directory.systemTemp.createTemp('fluux-atualizacao-');
    });
    tearDown(() async {
      await github.fechar();
      await pasta.delete(recursive: true);
    });

    Atualizador atualizador(String atual, {OrigemDasVersoes? origem}) => Atualizador(
          origem: origem ?? github.origem,
          pasta: Directory('${pasta.path}/atualizacoes'),
          versaoAtual: v(atual),
          chavePublica: chave,
        );

    test('acha a versão maior; a igual e a menor não são novidade', () async {
      github.versaoJson = (await manifestoDe('0.2.0')).paraJson();
      expect((await atualizador('0.1.0').consultar())?.versao, v('0.2.0'));
      expect(await atualizador('0.2.0').consultar(), isNull);
      expect(await atualizador('0.3.0').consultar(), isNull);
      expect((await atualizador('0.2.0-teste.1').consultar())?.versao, v('0.2.0'));
    });

    test('nenhuma versão publicada (404) não é erro', () async {
      expect(await atualizador('0.1.0').consultar(), isNull);
    });

    test('assinatura de outra chave é recusada', () async {
      github.versaoJson = (await manifestoDe('0.2.0', semente: _outraSemente)).paraJson();
      await expectLater(atualizador('0.1.0').consultar(),
          throwsA(isA<ErroDaAtualizacao>().having((e) => e.motivo, 'motivo', contains('assinatura'))));
    });

    test('segue o redirecionamento conferindo o destino', () async {
      github.versaoJson = (await manifestoDe('0.2.0')).paraJson();
      final o = github.origem;
      final redirecionada = OrigemDasVersoes(
          manifesto: o.manifesto.resolve('/latest/redirecionado'),
          downloads: o.downloads,
          hosts: const {},
          permitirHttpLocal: true);
      expect((await atualizador('0.1.0', origem: redirecionada).consultar())?.versao, v('0.2.0'));

      github.redirecionarVersaoPara = 'https://exemplo-de-fora.invalid/versao.json';
      await expectLater(atualizador('0.1.0').consultar(),
          throwsA(isA<ErroDaAtualizacao>().having((e) => e.motivo, 'motivo', contains('fora do GitHub'))));
    });

    test('baixa e confere o instalador; o já baixado é reusado', () async {
      final m = await manifestoDe('0.2.0');
      final a = atualizador('0.1.0');
      final progresso = <int>[];
      final arquivo = await a.baixar(m, progresso: (r, _) => progresso.add(r));
      expect(arquivo.readAsBytesSync(), _bytesDoInstalador);
      expect(arquivo.path, endsWith('FluuxImpressao-instalador-0.2.0.exe'));
      expect(progresso.last, _bytesDoInstalador.length);
      await a.baixar(m);
      expect(github.downloads, 1, reason: 'o arquivo certo já estava lá');
    });

    test('o instalador trocado no caminho é apagado e recusado', () async {
      final m = await manifestoDe('0.2.0');
      github.instalador = List<int>.from(_bytesDoInstalador)..[100] ^= 1;
      await expectLater(atualizador('0.1.0').baixar(m),
          throwsA(isA<ErroDaAtualizacao>().having((e) => e.motivo, 'motivo', contains('SHA-256'))));
      expect(Directory('${pasta.path}/atualizacoes').listSync(), isEmpty);

      github.instalador = [..._bytesDoInstalador, 1, 2, 3];
      await expectLater(atualizador('0.1.0').baixar(m),
          throwsA(isA<ErroDaAtualizacao>().having((e) => e.motivo, 'motivo', contains('maior'))));
    });

    test('limpar guarda só o instalador dado', () async {
      final dir = Directory('${pasta.path}/atualizacoes')..createSync();
      for (final n in ['FluuxImpressao-instalador-0.1.0.exe', 'FluuxImpressao-instalador-0.2.0.exe', 'x.parcial']) {
        File('${dir.path}/$n').writeAsStringSync('x');
      }
      await atualizador('0.2.0').limpar(manter: 'FluuxImpressao-instalador-0.2.0.exe');
      expect(dir.listSync().map((f) => f.uri.pathSegments.last), ['FluuxImpressao-instalador-0.2.0.exe']);
    });

    test('a origem do GitHub só aceita https nos hosts dele', () async {
      final o = OrigemDasVersoes.github;
      expect(o.recusa(o.manifesto), isNull);
      expect(o.recusa(Uri.parse('https://release-assets.githubusercontent.com/x')), isNull);
      expect(o.recusa(Uri.parse('http://github.com/x')), contains('https'));
      expect(o.recusa(Uri.parse('https://exemplo.com/x')), contains('fora do GitHub'));
      expect(o.recusa(Uri.parse('http://127.0.0.1/x')), contains('https'), reason: 'local só nos testes');
      expect(o.instalador(await manifestoDe('0.2.0')).toString(),
          'https://github.com/WesleyNog/fluux-impressao/releases/download/v0.2.0/FluuxImpressao-instalador-0.2.0.exe');
    });
  });

  group('quando atualizar sozinho', () {
    final abertoEm = DateTime.utc(2026, 12, 19, 18);
    EstadoDoAgente agente(Situacao s, {DateTime? ultimoCupom, int acks = 0}) =>
        EstadoDoAgente(situacao: s, ultimoCupom: ultimoCupom, acksGuardados: acks);

    test('30 min sem imprimir, sem nada guardado', () {
      final agora = abertoEm.add(const Duration(hours: 2));
      bool pode(EstadoDoAgente a) => podeAtualizarSozinho(agente: a, abertoEm: abertoEm, agora: agora);
      expect(pode(agente(Situacao.ok, ultimoCupom: agora.subtract(const Duration(minutes: 31)))), isTrue);
      expect(pode(agente(Situacao.ok, ultimoCupom: agora.subtract(const Duration(minutes: 29)))), isFalse);
      expect(pode(agente(Situacao.ok)), isTrue, reason: 'aberto há 2 h sem nenhum cupom');
      expect(pode(agente(Situacao.ok, ultimoCupom: agora.subtract(const Duration(hours: 1)), acks: 1)), isFalse);
      expect(pode(agente(Situacao.falhaNaImpressora)), isFalse);
      expect(pode(agente(Situacao.semConexao)), isFalse);
      expect(pode(agente(Situacao.parado)), isFalse);
      expect(pode(agente(Situacao.desligado)), isTrue);
    });

    test('logo ao abrir com o Windows, antes do 1º cupom', () {
      bool pode(EstadoDoAgente a, Duration depois, {bool inicio = true}) => podeAtualizarSozinho(
          agente: a, abertoEm: abertoEm, agora: abertoEm.add(depois), peloInicioDoWindows: inicio);
      expect(pode(agente(Situacao.iniciando), const Duration(minutes: 2)), isTrue);
      expect(pode(agente(Situacao.semConexao), const Duration(minutes: 2)), isTrue);
      expect(pode(agente(Situacao.ok), const Duration(minutes: 2), inicio: false), isFalse);
      expect(pode(agente(Situacao.ok), const Duration(minutes: 6)), isFalse);
      expect(pode(agente(Situacao.ok, ultimoCupom: abertoEm), const Duration(minutes: 2)), isFalse);
      expect(pode(agente(Situacao.falhaNaImpressora), const Duration(minutes: 2)), isFalse);
    });
  });

  group('registro', () {
    test('guarda a tentativa e trava a mesma versão por 6 h', () async {
      final dir = await Directory.systemTemp.createTemp('fluux-registro-');
      addTearDown(() => dir.delete(recursive: true));
      final f = File('${dir.path}/atualizacao.json');
      final em = DateTime.utc(2026, 12, 19, 18);
      RegistroDaAtualizacao(f).anotar(tentou: v('0.2.0'), de: v('0.1.0'), em: em);
      final r = RegistroDaAtualizacao(f);
      expect(r.ler().tentou, v('0.2.0'));
      expect(r.ler().de, v('0.1.0'));
      expect(r.bloqueada(v('0.2.0'), em.add(const Duration(hours: 5))), isTrue);
      expect(r.bloqueada(v('0.2.0'), em.add(const Duration(hours: 7))), isFalse);
      expect(r.bloqueada(v('0.2.1'), em.add(const Duration(hours: 1))), isFalse);
      f.writeAsStringSync('{estragado');
      expect(RegistroDaAtualizacao(f).ler().tentou, isNull);
    });
  });

  test('o instalador roda em silêncio e reabre o agente', () {
    final a = argumentosDoInstalador(r'C:\Users\Caixa Um\AppData\Local\FluuxImpressao\instalacao.log');
    expect(a, containsAll(['/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/CLOSEAPPLICATIONS', '/REABRIR=1']));
    expect(a.last, r'/LOG=C:\Users\Caixa Um\AppData\Local\FluuxImpressao\instalacao.log');
  });

  group('serviço', () {
    late DateTime agora;
    late DiarioNaMemoria diario;
    late List<String> instalados;
    late EstadoDoAgente estadoDoAgente;
    late int consultas;
    late Manifesto? publicada;
    Object? falhaDaConsulta;
    Object? falhaDaInstalacao;
    final abertoEm = DateTime.utc(2026, 12, 19, 18);

    setUp(() async {
      agora = abertoEm;
      diario = DiarioNaMemoria();
      instalados = [];
      estadoDoAgente = const EstadoDoAgente(situacao: Situacao.ok);
      consultas = 0;
      publicada = await manifestoDe('0.2.0');
      falhaDaConsulta = null;
      falhaDaInstalacao = null;
    });

    ServicoDeAtualizacao servico({
      String atual = '0.1.0',
      RegistroDaAtualizacao? registro,
      bool depoisDaAtualizacao = false,
      bool suportaInstalar = true,
    }) =>
        ServicoDeAtualizacao(
          atual: v(atual),
          consultar: () async {
            consultas++;
            final f = falhaDaConsulta;
            if (f != null) throw f;
            final m = publicada;
            return m != null && m.versao > v(atual) ? m : null;
          },
          baixar: (m, progresso) async {
            progresso(m.tamanho, m.tamanho);
            return File('/nao/existe/${m.arquivo}');
          },
          instalar: (arquivo, m) async {
            final f = falhaDaInstalacao;
            if (f != null) throw f;
            instalados.add('${m.versao}');
          },
          estadoDoAgente: () => estadoDoAgente,
          registro: registro ?? RegistroDaAtualizacao(null),
          diario: diario,
          abertoEm: abertoEm,
          depoisDaAtualizacao: depoisDaAtualizacao,
          suportaInstalar: suportaInstalar,
          agora: () => agora,
          intervalos: const IntervalosDaAtualizacao(
            primeiraConsulta: Duration(hours: 1),
            conferirOcioso: Duration(milliseconds: 20),
          ),
        );

    Future<EstadoDaAtualizacao> ate(ServicoDeAtualizacao s, bool Function(EstadoDaAtualizacao) cond) async {
      if (cond(s.estado)) return s.estado;
      return s.estados.firstWhere(cond).timeout(const Duration(seconds: 5));
    }

    test('versão de desenvolvimento e fora do Windows não procuram', () async {
      final dev = servico(atual: '0.1.0-dev')..iniciar();
      await dev.procurarAgora();
      expect(dev.estado.fase, FaseDaAtualizacao.desativada);
      final mac = servico(suportaInstalar: false)..iniciar();
      await mac.procurarAgora();
      expect(mac.estado.fase, FaseDaAtualizacao.desativada);
      expect(consultas, 0);
      dev.parar();
      mac.parar();
    });

    test('em dia', () async {
      final s = servico(atual: '0.2.0')..iniciar();
      await s.procurarAgora();
      expect(s.estado.fase, FaseDaAtualizacao.emDia);
      expect(s.estado.conferidaEm, agora);
      s.parar();
    });

    test('no meio do serviço, espera; ficou 30 min parado, instala sozinho', () async {
      estadoDoAgente = EstadoDoAgente(situacao: Situacao.ok, ultimoCupom: abertoEm);
      agora = abertoEm.add(const Duration(minutes: 5));
      final registro = RegistroDaAtualizacao(null);
      final s = servico(registro: registro)..iniciar();
      await s.procurarAgora();
      expect(s.estado.fase, FaseDaAtualizacao.pronta);
      expect(s.estado.nova, v('0.2.0'));
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(instalados, isEmpty);

      agora = abertoEm.add(const Duration(minutes: 31));
      await ate(s, (e) => e.fase == FaseDaAtualizacao.instalando);
      expect(instalados, ['0.2.0']);
      expect(registro.ler().tentou, v('0.2.0'));
      expect(diario.linhas.join('\n'), contains('sozinho'));
      s.parar();
    });

    test('a mesma versão que não entrou não é tentada sozinha de novo por 6 h; o botão tenta', () async {
      final registro = RegistroDaAtualizacao(null)
        ..anotar(tentou: v('0.2.0'), de: v('0.1.0'), em: abertoEm.subtract(const Duration(hours: 1)));
      agora = abertoEm.add(const Duration(hours: 2));
      final s = servico(registro: registro)..iniciar();
      await s.procurarAgora();
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(instalados, isEmpty);
      await s.atualizarAgora();
      expect(instalados, ['0.2.0']);
      expect(diario.linhas.join('\n'), contains('pelo botão'));
      s.parar();
    });

    test('a falha da procura aparece e é anotada uma vez', () async {
      falhaDaConsulta = const ErroDaAtualizacao('sem conexão com o GitHub (x)');
      final s = servico()..iniciar();
      await s.procurarAgora();
      await s.procurarAgora();
      expect(s.estado.fase, FaseDaAtualizacao.falhou);
      expect(s.estado.erro, contains('sem conexão'));
      expect(diario.linhas.where((l) => l.contains('sem conexão')), hasLength(1));
      s.parar();
    });

    test('a versão já baixada fica, mesmo se a procura seguinte falhar', () async {
      estadoDoAgente = EstadoDoAgente(situacao: Situacao.ok, ultimoCupom: abertoEm);
      final s = servico()..iniciar();
      await s.procurarAgora();
      falhaDaConsulta = const ErroDaAtualizacao('o GitHub respondeu HTTP 503 ao versao.json');
      await s.procurarAgora();
      expect(s.estado.fase, FaseDaAtualizacao.pronta);
      s.parar();
    });

    test('o instalador que não abre volta ao botão com o motivo', () async {
      falhaDaInstalacao = const ErroDaAtualizacao('a atualização só roda no Windows');
      estadoDoAgente = EstadoDoAgente(situacao: Situacao.ok, ultimoCupom: abertoEm);
      final s = servico()..iniciar();
      await s.procurarAgora();
      await s.atualizarAgora();
      expect(s.estado.fase, FaseDaAtualizacao.pronta);
      expect(s.estado.erro, contains('não consegui abrir o instalador'));
      s.parar();
    });

    test('na volta, diz se a versão nova entrou', () async {
      final registro = RegistroDaAtualizacao(null)..anotar(tentou: v('0.2.0'), de: v('0.1.0'), em: abertoEm);
      final entrou = servico(atual: '0.2.0', registro: registro, depoisDaAtualizacao: true);
      expect(entrou.estado.aviso, 'Atualizado para a versão 0.2.0');
      final naoEntrou = servico(atual: '0.1.0', registro: registro, depoisDaAtualizacao: true);
      expect(naoEntrou.estado.aviso, contains('não terminou'));
      expect(servico(atual: '0.2.0', registro: registro).estado.aviso, isNull, reason: 'só na volta da atualização');
      entrou.parar();
      naoEntrou.parar();
    });
  });

  test('a ferramenta do build assina com o segredo e confere com a chave', () async {
    final dir = await Directory.systemTemp.createTemp('fluux-assinar-');
    addTearDown(() => dir.delete(recursive: true));
    final instalador = File('${dir.path}/FluuxImpressao-instalador-0.2.0.exe')..writeAsBytesSync(_bytesDoInstalador);
    final saida = File('${dir.path}/versao.json');
    // Com uma semente que não é o par da chave embutida, a ferramenta recusa (o segredo trocado não publica nada).
    final r = await Process.run(
      Platform.resolvedExecutable,
      ['run', 'tool/assinar.dart', '0.2.0', instalador.path, saida.path],
      environment: {'FLUUX_IMPRESSAO_CHAVE_DE_ASSINATURA': base64Encode(_semente)},
    );
    expect(r.exitCode, 1, reason: '${r.stdout}${r.stderr}');
    // Só o trecho sem acento: no Windows a saída do outro processo pode vir noutra codificação.
    expect('${r.stderr}', contains('confere com a chave'));
    expect(saida.existsSync(), isFalse);
  });
}
