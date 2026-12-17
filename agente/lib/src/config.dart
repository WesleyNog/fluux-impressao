import 'dart:convert';
import 'dart:io';

/// O endereço de produção, com `www`: o apex responde 307, e o agente não segue redirecionamento com o token.
const urlPadrao = 'https://www.meufluux.com.br';

/// O token que a tela Configurações › Impressoras mostra uma vez (spec clube-impressao-do-uso, IM4).
final formatoDoToken = RegExp(r'^flx_print_[A-Za-z0-9_-]{43}$');

/// O que o agente precisa saber para começar: onde fica o Fluux e o token da impressora. Como imprimir vem do servidor
/// em toda resposta (o cadastro manda, IM4): nada disso fica aqui.
class Config {
  const Config({required this.url, required this.token});

  final String url;
  final String token;

  /// Lê o `config.json`. Nulo com o motivo quando falta, não lê ou está errado: o agente fica de pé e avisa.
  static ({Config? config, String? erro}) ler(File arquivo) {
    if (!arquivo.existsSync()) return (config: null, erro: 'sem configuração: falta ${arquivo.path}');
    Object? json;
    try {
      json = jsonDecode(arquivo.readAsStringSync());
    } catch (_) {
      return (config: null, erro: 'a configuração não é um JSON válido');
    }
    if (json is! Map) return (config: null, erro: 'a configuração não é um objeto JSON');
    final token = json['token'];
    if (token is! String || !formatoDoToken.hasMatch(token.trim())) {
      return (config: null, erro: 'o token da configuração não tem o formato flx_print_…');
    }
    final url = json['url'];
    final urlLida = url is String && url.trim().isNotEmpty ? url.trim() : urlPadrao;
    final erroDaUrl = conferirUrl(urlLida);
    if (erroDaUrl != null) return (config: null, erro: erroDaUrl);
    return (config: Config(url: semBarraNoFim(urlLida), token: token.trim()), erro: null);
  }

  /// Grava o `config.json` (o instalador chama, com o token colado). Grava num .tmp e troca: nunca fica pela metade.
  void gravar(File arquivo) {
    arquivo.parent.createSync(recursive: true);
    final tmp = File('${arquivo.path}.tmp');
    tmp.writeAsStringSync(const JsonEncoder.withIndent('  ').convert({'url': url, 'token': token}), flush: true);
    tmp.renameSync(arquivo.path);
  }
}

/// Só https, salvo o localhost (o teste e o `npm run dev`). O token nunca vai em texto aberto pela rede.
String? conferirUrl(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null || !uri.hasScheme || uri.host.isEmpty) return 'o endereço do Fluux não é válido: $url';
  final local = uri.host == 'localhost' || uri.host == '127.0.0.1';
  if (uri.scheme != 'https' && !(local && uri.scheme == 'http')) {
    return 'o endereço do Fluux precisa ser https: $url';
  }
  return null;
}

String semBarraNoFim(String url) => url.endsWith('/') ? url.substring(0, url.length - 1) : url;

/// Lê o `config.json` só quando ele muda (o laço pergunta a cada volta), e anota o erro uma vez.
class ConfigEmArquivo {
  ConfigEmArquivo(this.arquivo, {this.aoErrar});

  final File arquivo;
  final void Function(String erro)? aoErrar;
  DateTime? _lidoEm;
  int? _tamanho;
  Config? _config;
  String? _erro;

  String? get erro => _erro;

  Config? ler() {
    DateTime? mudou;
    int? tamanho;
    try {
      final st = arquivo.statSync();
      if (st.type != FileSystemEntityType.notFound) {
        mudou = st.modified;
        tamanho = st.size;
      }
    } on FileSystemException {
      mudou = null;
    }
    if (mudou != null && mudou == _lidoEm && tamanho == _tamanho) return _config;
    _lidoEm = mudou;
    _tamanho = tamanho;
    final r = Config.ler(arquivo);
    _config = r.config;
    if (r.erro != null && r.erro != _erro) aoErrar?.call(r.erro!);
    _erro = r.erro;
    return _config;
  }
}
