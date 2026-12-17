import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'manifesto.dart';
import 'semver.dart';

/// Onde as versões são publicadas: as Releases do GitHub do próprio projeto (público). O `latest` ignora rascunho e
/// pré-lançamento. O instalador sai de um endereço montado aqui, nunca de um que o versao.json mande.
class OrigemDasVersoes {
  const OrigemDasVersoes({
    required this.manifesto,
    required this.downloads,
    this.hosts = const {'github.com', 'objects.githubusercontent.com', 'release-assets.githubusercontent.com'},
    this.permitirHttpLocal = false,
  });

  static final github = OrigemDasVersoes(
    manifesto: Uri.parse('https://github.com/WesleyNog/fluux-impressao/releases/latest/download/versao.json'),
    downloads: Uri.parse('https://github.com/WesleyNog/fluux-impressao/releases/download/'),
  );

  final Uri manifesto;

  /// Termina em `/`: o instalador fica em `<downloads>v<versao>/<arquivo>`.
  final Uri downloads;

  /// Os únicos hosts que o download e os redirecionamentos podem tocar (o GitHub manda para o armazenamento dele).
  final Set<String> hosts;

  /// Só para os testes, com um servidor local em http.
  final bool permitirHttpLocal;

  Uri instalador(Manifesto m) => downloads.resolve('v${m.versao}/${m.arquivo}');

  String? recusa(Uri u) {
    final local = permitirHttpLocal && u.scheme == 'http' && (u.host == '127.0.0.1' || u.host == 'localhost');
    if (u.scheme != 'https' && !local) return 'endereço sem https: $u';
    if (!local && !hosts.contains(u.host)) return 'endereço fora do GitHub: ${u.host}';
    return null;
  }
}

class ErroDaAtualizacao implements Exception {
  const ErroDaAtualizacao(this.motivo);
  final String motivo;

  @override
  String toString() => motivo;
}

/// Consulta e baixa as versões. Instalar é com o `LancadorDoInstalador` (só no Windows).
class Atualizador {
  Atualizador({
    required this.origem,
    required this.pasta,
    required this.versaoAtual,
    required this.chavePublica,
    HttpClient? http,
    this.prazo = const Duration(seconds: 30),
  }) : _http = http ?? (HttpClient()..connectionTimeout = const Duration(seconds: 15));

  final OrigemDasVersoes origem;

  /// Onde o instalador baixado fica (`<dados>/atualizacoes`).
  final Directory pasta;
  final Versao versaoAtual;
  final String chavePublica;
  final Duration prazo;
  final HttpClient _http;

  /// A versão nova, assinada, ou nulo quando não há (nenhuma publicada, ou a publicada não é maior).
  Future<Manifesto?> consultar() async {
    final resposta = await _abrir(origem.manifesto);
    if (resposta.statusCode == 404) {
      await resposta.drain<void>();
      return null;
    }
    if (resposta.statusCode != 200) {
      await resposta.drain<void>();
      throw ErroDaAtualizacao('o GitHub respondeu HTTP ${resposta.statusCode} ao versao.json');
    }
    final texto = await _lerTexto(resposta, 64 * 1024);
    Object? json;
    try {
      json = jsonDecode(texto);
    } catch (_) {
      throw const ErroDaAtualizacao('o versao.json não é JSON');
    }
    final lido = Manifesto.ler(json);
    final m = lido.manifesto;
    if (m == null) throw ErroDaAtualizacao(lido.erro!);
    if (!await m.assinaturaConfere(chavePublica)) {
      throw ErroDaAtualizacao('a assinatura da versão ${m.versao} não confere: não instalo');
    }
    return m.versao > versaoAtual ? m : null;
  }

  /// Baixa o instalador e confere o tamanho e o SHA-256. Se já estiver baixado e certo, reusa.
  Future<File> baixar(Manifesto m, {void Function(int recebidos, int total)? progresso}) async {
    await pasta.create(recursive: true);
    final destino = File('${pasta.path}${Platform.pathSeparator}${m.arquivo}');
    if (destino.existsSync() && destino.lengthSync() == m.tamanho && await _sha256(destino) == m.sha256) {
      return destino;
    }
    final parcial = File('${destino.path}.parcial');
    final resposta = await _abrir(origem.instalador(m));
    if (resposta.statusCode != 200) {
      await resposta.drain<void>();
      throw ErroDaAtualizacao('o GitHub respondeu HTTP ${resposta.statusCode} ao instalador ${m.versao}');
    }
    final saida = parcial.openWrite();
    final contas = AccumulatorSink<Digest>();
    final hash = sha256.startChunkedConversion(contas);
    var recebidos = 0;
    try {
      await for (final pedaco in resposta.timeout(prazo)) {
        recebidos += pedaco.length;
        if (recebidos > m.tamanho) throw const ErroDaAtualizacao('o instalador veio maior que o versao.json diz');
        hash.add(pedaco);
        saida.add(pedaco);
        progresso?.call(recebidos, m.tamanho);
      }
    } on TimeoutException {
      throw const ErroDaAtualizacao('o download do instalador parou');
    } finally {
      await saida.close();
    }
    hash.close();
    final soma = contas.events.single.toString();
    if (recebidos != m.tamanho || soma != m.sha256) {
      await parcial.delete();
      throw const ErroDaAtualizacao('o instalador baixado não é o que a versão assinou (tamanho ou SHA-256): apagado');
    }
    if (destino.existsSync()) await destino.delete();
    return parcial.rename(destino.path);
  }

  /// Apaga os instaladores de versões que não são a dada (guarda o último, para voltar à mão).
  Future<void> limpar({required String manter}) async {
    if (!pasta.existsSync()) return;
    for (final f in pasta.listSync().whereType<File>()) {
      final nome = f.uri.pathSegments.last;
      if (nome != manter && (nome.endsWith('.exe') || nome.endsWith('.parcial'))) {
        try {
          await f.delete();
        } on FileSystemException {
          // Em uso (o instalador da última atualização ainda aberto): fica para a próxima.
        }
      }
    }
  }

  void fechar() => _http.close();

  /// Segue os redirecionamentos à mão, conferindo cada endereço (o GitHub manda para o armazenamento dele).
  Future<HttpClientResponse> _abrir(Uri inicio) async {
    var uri = inicio;
    for (var saltos = 0; saltos < 6; saltos++) {
      final recusa = origem.recusa(uri);
      if (recusa != null) throw ErroDaAtualizacao(recusa);
      final HttpClientResponse r;
      try {
        final pedido = await _http.getUrl(uri).timeout(prazo);
        pedido.followRedirects = false;
        pedido.headers.set(HttpHeaders.userAgentHeader, 'FluuxImpressao-atualizador');
        r = await pedido.close().timeout(prazo);
      } on TimeoutException {
        throw const ErroDaAtualizacao('o GitHub não respondeu');
      } on SocketException catch (e) {
        throw ErroDaAtualizacao('sem conexão com o GitHub (${e.osError?.message ?? e.message})');
      } on HandshakeException {
        throw const ErroDaAtualizacao('falha no certificado da conexão com o GitHub');
      } on HttpException catch (e) {
        throw ErroDaAtualizacao('falha na conexão com o GitHub (${e.message})');
      }
      if (r.isRedirect) {
        final destino = r.headers.value(HttpHeaders.locationHeader);
        await r.drain<void>();
        if (destino == null) throw const ErroDaAtualizacao('redirecionamento sem destino');
        uri = uri.resolve(destino);
        continue;
      }
      return r;
    }
    throw const ErroDaAtualizacao('redirecionamentos demais');
  }

  Future<String> _lerTexto(HttpClientResponse r, int teto) async {
    final bytes = <int>[];
    await for (final pedaco in r.timeout(prazo)) {
      bytes.addAll(pedaco);
      if (bytes.length > teto) throw const ErroDaAtualizacao('o versao.json é grande demais');
    }
    return utf8.decode(bytes, allowMalformed: true);
  }

  static Future<String> _sha256(File f) async => (await sha256.bind(f.openRead()).first).toString();
}

/// Acumula o resultado da conversão do SHA-256 por pedaços.
class AccumulatorSink<T> implements Sink<T> {
  final events = <T>[];

  @override
  void add(T event) => events.add(event);

  @override
  void close() {}
}
