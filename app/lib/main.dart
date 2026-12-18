import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:fluux_impressao/fluux_impressao.dart';
import 'package:launch_at_startup/launch_at_startup.dart';
import 'package:screen_retriever/screen_retriever.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import 'cores.dart';
import 'painel.dart';
import 'posicao_do_painel.dart';
import 'tela.dart';

const _tamanhoDaJanela = Size(480, 720);
const _minimoDaJanela = Size(420, 560);

/// A mesma janela em dois jeitos: a de sempre (com moldura, na barra de tarefas) e o painel do clique no ícone (sem
/// moldura, fora da barra, colado ao ícone, por cima das outras).
enum _Modo { janela, painel }

/// O app de bandeja (spec clube-impressao-do-uso, IM7): abre com o login do Windows, roda o agente e mostra o estado
/// num ícone perto do relógio. `--minimizado` (o início com o Windows) começa só no ícone, se já houver token.
/// `--depois-da-atualizacao` é a volta do instalador da atualização (ver o [Code] do FluuxImpressao.iss).
Future<void> main(List<String> args) async {
  final abertoEm = DateTime.now();
  final depoisDaAtualizacao = args.contains('--depois-da-atualizacao');
  WidgetsFlutterBinding.ensureInitialized();
  await windowManager.ensureInitialized();

  final arquivos = Arquivos(pastaDeDados());
  final trava = travarInstancia(arquivos.trava);
  final soNoIcone = trava != null && args.contains('--minimizado') && arquivos.config.existsSync();

  await windowManager.waitUntilReadyToShow(
    const WindowOptions(
      size: _tamanhoDaJanela,
      minimumSize: _minimoDaJanela,
      center: true,
      title: 'Fluux Impressão',
      backgroundColor: Cores.pagina,
    ),
    () async {
      if (soNoIcone) {
        await windowManager.hide();
      } else {
        await windowManager.show();
        await windowManager.focus();
      }
    },
  );

  if (trava == null) {
    runApp(const _JaAberto());
    return;
  }
  segurarSinalDoAgente();

  final diario = DiarioEmArquivo(arquivos.diario);
  final leitor = ConfigEmArquivo(arquivos.config, aoErrar: diario.anotar);
  final agente = Agente(
    lerConfig: leitor.ler,
    diario: diario,
    acks: AcksGuardados(arquivos.acks),
    arquivoDeEstado: arquivos.estado,
  );
  launchAtStartup.setup(appName: 'Fluux Impressão', appPath: Platform.resolvedExecutable, args: const ['--minimizado']);
  diario.anotar('app aberto; dados em ${arquivos.pasta.path}');

  runApp(
    _App(
      agente: agente,
      arquivos: arquivos,
      leitor: leitor,
      trava: trava,
      abertoEm: abertoEm,
      peloInicioDoWindows: args.contains('--minimizado') && !depoisDaAtualizacao,
      depoisDaAtualizacao: depoisDaAtualizacao,
    ),
  );
  unawaited(agente.rodar());
}

class _App extends StatefulWidget {
  const _App({
    required this.agente,
    required this.arquivos,
    required this.leitor,
    required this.trava,
    required this.abertoEm,
    required this.peloInicioDoWindows,
    required this.depoisDaAtualizacao,
  });

  final Agente agente;
  final Arquivos arquivos;
  final ConfigEmArquivo leitor;
  final RandomAccessFile trava;
  final DateTime abertoEm;
  final bool peloInicioDoWindows;
  final bool depoisDaAtualizacao;

  @override
  State<_App> createState() => _AppState();
}

class _AppState extends State<_App> with WindowListener, TrayListener {
  final _tela = GlobalKey<TelaDoAgenteState>();
  StreamSubscription<EstadoDoAgente>? _assinatura;
  StreamSubscription<EstadoDaAtualizacao>? _assinaturaDaAtualizacao;
  late final Atualizador _atualizador;
  late final ServicoDeAtualizacao _atualizacao;
  String? _versaoNoMenu;
  Grupo? _grupoNoIcone;
  String? _dicaNoIcone;
  var _saindo = false;
  var _modo = _Modo.janela;

  /// Quando o painel fechou pela perda de foco: o clique no ícone que o fechou não pode reabri-lo.
  DateTime? _painelEscondidoEm;

  /// As trocas da janela uma de cada vez: cada uma são várias chamadas ao Windows, e duas ao mesmo tempo se misturam.
  Future<void> _fila = Future.value();

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    trayManager.addListener(this);
    unawaited(windowManager.setPreventClose(true));
    _iniciarAtualizacao();
    unawaited(_montarBandeja());
    _assinatura = widget.agente.estados.listen(_mostrarNoIcone);
  }

  void _iniciarAtualizacao() {
    final atual = Versao.ler(versaoDoAgente) ?? const Versao(0, 0, 0, ['dev']);
    _atualizador = Atualizador(
      origem: OrigemDasVersoes.github,
      pasta: widget.arquivos.atualizacoes,
      versaoAtual: atual,
      chavePublica: chavePublicaDasVersoes,
    );
    _atualizacao = ServicoDeAtualizacao(
      atual: atual,
      consultar: _atualizador.consultar,
      baixar: (m, progresso) => _atualizador.baixar(m, progresso: progresso),
      instalar: _instalarAtualizacao,
      estadoDoAgente: () => widget.agente.estado,
      registro: RegistroDaAtualizacao(widget.arquivos.atualizacao),
      diario: widget.agente.diario,
      abertoEm: widget.abertoEm,
      peloInicioDoWindows: widget.peloInicioDoWindows,
      depoisDaAtualizacao: widget.depoisDaAtualizacao,
      suportaInstalar: Platform.isWindows,
    )..iniciar();
    _assinaturaDaAtualizacao = _atualizacao.estados.listen((_) => unawaited(_montarMenu()));
    // O instalador desta versão fica (para reinstalar à mão); os das outras saem.
    unawaited(_atualizador.limpar(manter: 'FluuxImpressao-instalador-$atual.exe').catchError((Object _) {}));
  }

  /// Abre o instalador e fecha o agente: o instalador espera o agente sair (o sinal do Windows), troca os arquivos e
  /// abre o agente de novo, o novo ou o antigo.
  Future<void> _instalarAtualizacao(File instalador, Manifesto m) async {
    await abrirOInstalador(instalador, log: widget.arquivos.logDaInstalacao);
    unawaited(_sair());
  }

  @override
  void dispose() {
    _assinatura?.cancel();
    _assinaturaDaAtualizacao?.cancel();
    windowManager.removeListener(this);
    trayManager.removeListener(this);
    super.dispose();
  }

  Future<void> _montarBandeja() async {
    await _mostrarNoIcone(widget.agente.estado);
    await _montarMenu(forcar: true);
  }

  /// O menu ganha "Atualizar para a versão X" quando ela está pronta; só é refeito quando isso muda.
  Future<void> _montarMenu({bool forcar = false}) async {
    final a = _atualizacao.estado;
    final nova = a.fase == FaseDaAtualizacao.pronta ? '${a.nova}' : null;
    if (!forcar && nova == _versaoNoMenu) return;
    _versaoNoMenu = nova;
    await trayManager.setContextMenu(
      Menu(
        items: [
          MenuItem(key: 'abrir', label: 'Abrir o Fluux Impressão'),
          if (nova != null) MenuItem(key: 'atualizar', label: 'Atualizar para a versão $nova'),
          MenuItem.separator(),
          MenuItem(key: 'sair', label: 'Sair do agente'),
        ],
      ),
    );
  }

  /// O ícone só muda quando muda o grupo; a dica, quando muda a frase.
  Future<void> _mostrarNoIcone(EstadoDoAgente e) async {
    final grupo = grupoDe(e.situacao);
    if (grupo != _grupoNoIcone) {
      _grupoNoIcone = grupo;
      final extensao = Platform.isWindows ? 'ico' : 'png';
      await trayManager.setIcon('assets/icones/bandeja-${grupo.name}.$extensao');
    }
    final nome = e.impressora?.nome;
    final dica = 'Fluux Impressão${nome == null ? '' : ' · $nome'}\n${e.situacao.frase}';
    // A dica da bandeja do Windows corta em 127 caracteres.
    final cortada = dica.length > 127 ? '${dica.substring(0, 126)}…' : dica;
    if (cortada != _dicaNoIcone) {
      _dicaNoIcone = cortada;
      await trayManager.setToolTip(cortada);
    }
  }

  void _emFila(Future<void> Function() troca) {
    _fila = _fila.then((_) => troca()).catchError((Object e) {
      widget.agente.diario.anotar('janela: $e');
    });
  }

  /// A janela de sempre. Vindo do painel, ela volta a ter moldura, tamanho e lugar na barra de tarefas.
  Future<void> _abrirJanela() async {
    if (_modo == _Modo.painel) {
      await windowManager.hide();
      setState(() => _modo = _Modo.janela);
      await windowManager.setAlwaysOnTop(false);
      // A borda de redimensionar antes da moldura: é o setTitleBarStyle que manda o Windows refazer o quadro.
      await windowManager.setResizable(true);
      await windowManager.setTitleBarStyle(TitleBarStyle.normal);
      await windowManager.setMinimumSize(_minimoDaJanela);
      await windowManager.setSize(_tamanhoDaJanela);
      await windowManager.center();
      await windowManager.show();
      await windowManager.setSkipTaskbar(false);
    } else {
      await windowManager.show();
    }
    await windowManager.focus();
  }

  /// O clique no ícone: abre o painel, ou fecha o que está aberto. Com a janela de sempre à vista, só a traz para a
  /// frente. Se o painel falhar, abre a janela de sempre: o clique no ícone nunca fica sem resposta.
  Future<void> _alternarPainel() async {
    try {
      // O clique que fechou o painel pela perda de foco chega depois dela (a bandeja avisa no soltar do botão).
      final escondido = _painelEscondidoEm;
      if (escondido != null && DateTime.now().difference(escondido) < const Duration(milliseconds: 500)) return;
      if (await windowManager.isVisible()) {
        if (_modo == _Modo.painel) {
          await _esconderPainel();
        } else {
          await windowManager.show();
          await windowManager.focus();
        }
        return;
      }
      await _mostrarPainel();
    } catch (e) {
      widget.agente.diario.anotar('painel: $e');
      await _abrirJanela();
    }
  }

  Future<void> _mostrarPainel() async {
    final posicao = await _posicaoDoPainel();
    if (_modo != _Modo.painel) {
      setState(() => _modo = _Modo.painel);
      await windowManager.setResizable(false);
      // Sem moldura nenhuma, a janela tem o tamanho exato do painel; com o título escondido, o Windows deixaria 8 px
      // de borda invisível em três lados, e o painel sairia do lugar.
      await windowManager.setAsFrameless();
      await windowManager.setHasShadow(true);
      // O mínimo da janela de sempre é maior que o painel: baixa antes de encolher.
      await windowManager.setMinimumSize(tamanhoDoPainel);
      await windowManager.setAlwaysOnTop(true);
    }
    await windowManager.setSize(tamanhoDoPainel);
    await windowManager.setPosition(posicao);
    await windowManager.show();
    // Depois do show, sempre: o Windows devolve o botão à barra de tarefas a cada vez que a janela aparece.
    await windowManager.setSkipTaskbar(true);
    await windowManager.focus();
  }

  Future<void> _esconderPainel() async {
    _painelEscondidoEm = DateTime.now();
    await windowManager.hide();
  }

  /// Colado ao ícone, na tela dele. Sem a posição do ícone (o Windows não achou), perto do relógio da principal.
  Future<Offset> _posicaoDoPainel() async {
    Rect? icone;
    try {
      icone = await trayManager.getBounds();
    } catch (_) {
      icone = null;
    }
    final principal = _areaUtil(await screenRetriever.getPrimaryDisplay());
    List<Display> telas;
    try {
      telas = await screenRetriever.getAllDisplays();
    } catch (_) {
      telas = const [];
    }
    final area = escolherAreaUtil(telas.map(_areaUtil).toList(), icone, principal);
    return posicaoDoPainel(icone: icone, areaUtil: area);
  }

  static Rect _areaUtil(Display d) {
    final origem = d.visiblePosition ?? Offset.zero;
    final tamanho = d.visibleSize ?? d.size;
    return origem & tamanho;
  }

  @override
  void onWindowClose() {
    // O X só esconde: o agente segue no ícone.
    unawaited(windowManager.hide());
  }

  @override
  void onWindowBlur() {
    // O clique fora fecha o painel. Confere na hora de rodar: a troca para a janela de sempre também tira o foco.
    _emFila(() async {
      if (_modo == _Modo.painel && await windowManager.isVisible()) await _esconderPainel();
    });
  }

  @override
  void onTrayIconMouseDown() => _emFila(_alternarPainel);

  @override
  void onTrayIconRightMouseDown() => unawaited(trayManager.popUpContextMenu());

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    switch (menuItem.key) {
      case 'abrir':
        _emFila(_abrirJanela);
      case 'atualizar':
        _emFila(() async {
          await _abrirJanela();
          unawaited(_atualizacao.atualizarAgora());
        });
      case 'sair':
        _confirmarSaida();
    }
  }

  /// O "Sair" pergunta na janela de sempre. A pergunta fica fora da fila: esperando a resposta, a fila travaria o ícone.
  void _confirmarSaida() {
    _emFila(() async {
      await _abrirJanela();
      await WidgetsBinding.instance.endOfFrame;
      final tela = _tela.currentState;
      if (tela != null) unawaited(tela.confirmarSaida());
    });
  }

  Future<String?> _salvarToken(String token) async {
    if (!formatoDoToken.hasMatch(token)) {
      return 'Esse não é um token de impressora do Fluux (começa com flx_print_). Copie de novo e cole aqui.';
    }
    final anterior = widget.leitor.ler();
    try {
      Config(url: anterior?.url ?? urlPadrao, token: token).gravar(widget.arquivos.config);
    } on FileSystemException catch (e) {
      return 'Não consegui gravar a configuração (${e.osError?.message ?? e.message}).';
    }
    // O 1º token liga o "Abrir com o Windows": o agente que não abre não imprime.
    if (anterior == null && !await launchAtStartup.isEnabled()) await launchAtStartup.enable();
    widget.agente.diario.anotar('token novo gravado (final ${token.substring(token.length - 4)})');
    widget.agente.acordar();
    return null;
  }

  String? _finalDoToken() {
    final t = widget.leitor.ler()?.token;
    return t?.substring(t.length - 4);
  }

  void _abrirPasta() {
    final pasta = widget.arquivos.pasta.path;
    if (Platform.isWindows) {
      unawaited(Process.run('explorer.exe', [pasta]));
    } else if (Platform.isMacOS) {
      unawaited(Process.run('open', [pasta]));
    }
  }

  Future<void> _sair() async {
    if (_saindo) return;
    _saindo = true;
    _atualizacao.parar();
    _atualizador.fechar();
    await widget.agente.parar().timeout(const Duration(seconds: 25), onTimeout: () {});
    widget.trava.closeSync();
    await trayManager.destroy();
    await windowManager.setPreventClose(false);
    await windowManager.destroy();
    exit(0);
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Fluux Impressão',
    debugShowCheckedModeBanner: false,
    theme: temaDoFluux(),
    home: _modo == _Modo.painel
        ? PainelDoAgente(
            estadoInicial: widget.agente.estado,
            estados: widget.agente.estados,
            abrirJanela: () => _emFila(_abrirJanela),
            sair: _confirmarSaida,
            fechar: () => _emFila(_esconderPainel),
            atualizacaoInicial: _atualizacao.estado,
            atualizacoes: _atualizacao.estados,
            atualizarAgora: _atualizacao.atualizarAgora,
          )
        : TelaDoAgente(
            key: _tela,
            estadoInicial: widget.agente.estado,
            estados: widget.agente.estados,
            finalDoToken: _finalDoToken,
            salvarToken: _salvarToken,
            abreComOWindows: () => launchAtStartup.isEnabled(),
            mudarAbrirComOWindows: (ligar) async {
              if (ligar) {
                await launchAtStartup.enable();
              } else {
                await launchAtStartup.disable();
              }
            },
            abrirPasta: _abrirPasta,
            sair: _sair,
            atualizacaoInicial: _atualizacao.estado,
            atualizacoes: _atualizacao.estados,
            atualizarAgora: _atualizacao.atualizarAgora,
            procurarAtualizacao: _atualizacao.procurarAgora,
          ),
  );
}

/// O 2º clique no atalho: o agente já roda (um por computador).
class _JaAberto extends StatelessWidget {
  const _JaAberto();

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Fluux Impressão',
    debugShowCheckedModeBanner: false,
    theme: temaDoFluux(),
    home: Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'O Fluux Impressão já está aberto',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              const Text(
                'Ele fica no ícone perto do relógio. Clique nele para ver o estado da impressora.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Cores.tinta3, height: 1.4),
              ),
              const SizedBox(height: 16),
              FilledButton(onPressed: () => exit(0), child: const Text('Entendi')),
            ],
          ),
        ),
      ),
    ),
  );
}
