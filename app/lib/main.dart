import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:fluux_impressao/fluux_impressao.dart';
import 'package:launch_at_startup/launch_at_startup.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import 'cores.dart';
import 'tela.dart';

/// O app de bandeja (spec clube-impressao-do-uso, IM7): abre com o login do Windows, roda o agente e mostra o estado
/// num ícone perto do relógio. `--minimizado` (o início com o Windows) começa só no ícone, se já houver token.
Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  await windowManager.ensureInitialized();

  final arquivos = Arquivos(pastaDeDados());
  final trava = travarInstancia(arquivos.trava);
  final soNoIcone = trava != null && args.contains('--minimizado') && arquivos.config.existsSync();

  await windowManager.waitUntilReadyToShow(
    const WindowOptions(
      size: Size(480, 720),
      minimumSize: Size(420, 560),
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

  final diario = DiarioEmArquivo(arquivos.diario);
  final leitor = ConfigEmArquivo(arquivos.config, aoErrar: diario.anotar);
  final agente = Agente(
    lerConfig: leitor.ler,
    diario: diario,
    acks: AcksGuardados(arquivos.acks),
    arquivoDeEstado: arquivos.estado,
  );
  launchAtStartup.setup(
    appName: 'Fluux Impressão',
    appPath: Platform.resolvedExecutable,
    args: const ['--minimizado'],
  );
  diario.anotar('app aberto; dados em ${arquivos.pasta.path}');

  runApp(_App(agente: agente, arquivos: arquivos, leitor: leitor, trava: trava));
  unawaited(agente.rodar());
}

class _App extends StatefulWidget {
  const _App({required this.agente, required this.arquivos, required this.leitor, required this.trava});

  final Agente agente;
  final Arquivos arquivos;
  final ConfigEmArquivo leitor;
  final RandomAccessFile trava;

  @override
  State<_App> createState() => _AppState();
}

class _AppState extends State<_App> with WindowListener, TrayListener {
  final _tela = GlobalKey<TelaDoAgenteState>();
  StreamSubscription<EstadoDoAgente>? _assinatura;
  Grupo? _grupoNoIcone;
  String? _dicaNoIcone;
  var _saindo = false;

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    trayManager.addListener(this);
    unawaited(windowManager.setPreventClose(true));
    unawaited(_montarBandeja());
    _assinatura = widget.agente.estados.listen(_mostrarNoIcone);
  }

  @override
  void dispose() {
    _assinatura?.cancel();
    windowManager.removeListener(this);
    trayManager.removeListener(this);
    super.dispose();
  }

  Future<void> _montarBandeja() async {
    await _mostrarNoIcone(widget.agente.estado);
    await trayManager.setContextMenu(Menu(items: [
      MenuItem(key: 'abrir', label: 'Abrir o Fluux Impressão'),
      MenuItem.separator(),
      MenuItem(key: 'sair', label: 'Sair do agente'),
    ]));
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

  Future<void> _abrirJanela() async {
    await windowManager.show();
    await windowManager.focus();
  }

  @override
  void onWindowClose() {
    // O X só esconde: o agente segue no ícone.
    unawaited(windowManager.hide());
  }

  @override
  void onTrayIconMouseDown() => unawaited(_abrirJanela());

  @override
  void onTrayIconRightMouseDown() => unawaited(trayManager.popUpContextMenu());

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    switch (menuItem.key) {
      case 'abrir':
        unawaited(_abrirJanela());
      case 'sair':
        unawaited(_abrirJanela().then((_) => _tela.currentState?.confirmarSaida()));
    }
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
        home: TelaDoAgente(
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
                  const Text('O Fluux Impressão já está aberto',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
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
