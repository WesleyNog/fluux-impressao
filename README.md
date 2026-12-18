# Fluux Impressão

O agente que imprime os cupons do Clube do Fluux na impressora térmica da casa (F3 da spec
`docs/specs/clube-impressao-do-uso.md`, no repositório do Fluux; decisão IM7). Fica no computador onde a impressora
está e só fala com as três rotas do Fluux:

| Rota | O que faz |
| --- | --- |
| `GET /api/public/agent/jobs` | puxa até 5 cupons, já em bytes ESC/POS, e diz como imprimir (o cadastro manda) |
| `POST /api/public/agent/ack` | confirma cada cupom: `ok`, ou a falha com o motivo, ou `devolver` (nem foi tentado) |
| `POST /api/public/agent/ping` | o sinal de vida, a cada 30 s ("Online" ou "Sem sinal desde 12h03" no painel) |

Só conexão de saída (nada a abrir no roteador), com o token `flx_print_…` da impressora no cabeçalho
`Authorization`. O endereço é `https://www.meufluux.com.br`, com `www` (o apex responde 307, e o agente não segue
redirecionamento com o token).

## As partes

- **`agente/`**: o núcleo, em Dart puro (`package:fluux_impressao`), e o executável de console. Roda e testa no Mac.
  - `lib/src/api.dart`: o cliente das três rotas.
  - `lib/src/agente.dart`: o laço. Busca a cada 4 s parado, e a cada 1 s depois de um lote. A 1ª falha para o lote, e
    o resto volta à fila sem gastar tentativa. O "ok" que não chegou fica em disco e vai antes da próxima busca, senão
    o cupom sairia em dobro. O sinal de vida roda num laço próprio.
  - `lib/src/transportes/`: `usb` (a fila do Windows em RAW, pelo `winspool.drv` via `dart:ffi`, com o "ok" só
    quando o trabalho sai da fila e o cancelamento em 15 s, no molde do `FluuxPrint.cs` do Labels), `rede` (a porta
    9100) e `arquivo` (grava o `.prn` numa pasta, para testar sem impressora).
  - `bin/fluux_impressao.dart`: `--console` mostra o log na tela; `configurar` lê o token da entrada (nunca da linha
    de comando); `estado` mostra o `estado.json`.
- **`app/`**: o app Flutter de bandeja, que abre com o login do Windows, roda o mesmo núcleo e mostra o estado num
  ícone perto do relógio (azul = pronto, laranja = alguém precisa olhar, cinza = parado). O clique no ícone abre um
  painel colado a ele (o estado, a impressora, o último cupom, os impressos e a versão nova), que fecha com o clique
  fora ou o Esc; o "Abrir o Fluux Impressão" dele leva à janela, e o botão direito mostra o menu de sempre. Na
  janela: o estado, colar o token, "Abrir com o Windows" e a pasta do log. Fechar a janela não para o agente.
- **`instalador/`**: o Inno Setup (por usuário, sem administrador) e o `energia-usb.cmd`, que o técnico roda uma vez
  como administrador para o Windows nunca desligar o USB da impressora.
- **`.github/workflows/windows.yml`**: testa e gera o instalador num Windows do GitHub.

Um agente por computador: o segundo sai na hora (trava em `agente.trava`).

## Onde ficam os dados

`%LOCALAPPDATA%\FluuxImpressao\` (no Mac, `~/.fluux-impressao/`; `--dados <pasta>` ou `FLUUX_IMPRESSAO_DADOS`
trocam):

- `config.json`: o endereço e o token, legível só pelo usuário e pelos administradores;
- `agente.log`: gira em 1 MB e guarda 5 arquivos;
- `estado.json`: o estado da última volta (para o suporte);
- `confirmacoes-pendentes.json`: os "ok" que ainda não chegaram ao Fluux;
- `atualizacoes\`: o instalador da versão baixada; `atualizacao.json`, a última tentativa; `instalacao.log`, o log
  do instalador na última atualização.

O token nunca vai para o log nem para a tela inteiro (só os 4 últimos caracteres).

## Testar no Mac

```bash
cd agente && dart test          # o núcleo, com um Fluux falso local (inclui o executável de ponta a ponta)
cd app && flutter test          # a tela
```

Para abrir o app de verdade, sem tocar em produção:

```bash
cd agente && dart run tool/fluux_falso.dart 47811 "<pasta>" 15   # o Fluux falso põe um cupom a cada 15 s
cd app && flutter build macos --debug && open build/macos/Build/Products/Debug/FluuxImpressao.app
```

No Mac o app roda numa caixa de areia: a pasta de dados fica em
`~/Library/Containers/br.com.meufluux.fluuxImpressaoApp/Data/.fluux-impressao/`, e a pasta do transporte `arquivo`
tem de estar dentro de `.../Data/`. O `config.json` para o Fluux falso: `{"url": "http://127.0.0.1:47811", "token":
"<o token que o script mostra>"}` (`http` só vale com `localhost`/`127.0.0.1`).

## Publicar uma versão (e os agentes se atualizam sozinhos)

O executável do Windows só compila num Windows: quem compila é o GitHub Actions
([.github/workflows/windows.yml](.github/workflows/windows.yml)).

```bash
git tag v0.2.0 && git push origin v0.2.0
```

O build roda os testes, gera o instalador, assina o `versao.json` e publica a Release `v0.2.0` com os dois. Os
agentes instalados conferem a Release mais recente ao abrir e a cada 6 h, só aceitam versão **maior** que a sua e
**assinada** pela chave do build, e:

- se atualizam sozinhos quando ficam 30 min sem imprimir (sem confirmação guardada nem falha na impressora) ou logo ao
  abrir com o Windows, antes do 1º cupom;
- ou pelo botão "Atualizar agora" (na janela, no painel e no menu do ícone).

A atualização roda o instalador em silêncio: ele espera o agente fechar (até 40 s), troca os arquivos e abre o agente
de novo, o novo, ou o antigo se a instalação não terminou. Os cupons que chegarem nesse meio tempo esperam na fila.
A mesma versão que não entrou não é tentada sozinha de novo por 6 h.

- **Tag com `-`** (`v0.2.0-teste.1`): pré-lançamento. Nenhum agente pega; serve para testar o build.
- **Voltar atrás:** publique uma versão maior com o conserto (o agente nunca volta para uma versão menor sozinho). Num
  computador só: baixe o instalador anterior na página de Releases e instale por cima.
- **O segredo** `FLUUX_IMPRESSAO_CHAVE_DE_ASSINATURA` (Settings › Secrets and variables › Actions) é a semente da
  chave, gerada uma vez por `dart run tool/gerar_chave.dart <arquivo>`. A chave pública dela está em
  [agente/lib/src/atualizacao/chave.dart](agente/lib/src/atualizacao/chave.dart). Trocar a chave exige reinstalar à
  mão em todas as casas. Guarde uma cópia da semente fora do computador (no cofre de senhas) e proteja a conta do
  GitHub com verificação em duas etapas: quem publica Release com a chave atualiza todos os caixas.
- **À mão** (Actions › Windows › Run workflow): só o instalador para baixar, como artefato, na versão
  `0.0.0-teste.<n>`, que se atualiza para a última Release assim que puder.

## Gerar o instalador num PC Windows

Com o Flutter 3.41.4 e o Inno Setup 6 (sem a versão, o agente é `0.1.0-dev` e não se atualiza sozinho):

```bat
cd app && flutter build windows --release --dart-define=FLUUX_VERSAO=0.2.0
cd ..\agente && dart compile exe -DFLUUX_VERSAO=0.2.0 bin\fluux_impressao.dart -o build\FluuxImpressaoConsole.exe
cd .. && "%ProgramFiles(x86)%\Inno Setup 6\ISCC.exe" /DVersao=0.2.0 instalador\FluuxImpressao.iss
```

O instalador fica em `instalador\saida\`.

O instalador não é assinado: baixado pelo navegador, o Windows mostra "O Windows protegeu o computador". Clique
em "Mais informações" e em "Executar assim mesmo". A atualização automática não passa por esse aviso.

## Instalar no computador do caixa

1. No Fluux, em Configurações › Impressoras, crie a impressora (ou gere um novo token) e copie o token.
2. Baixe o instalador da última Release (https://github.com/WesleyNog/fluux-impressao/releases/latest) e rode. O app abre e pede o token: cole e clique em "Salvar o token". O 1º token liga "Abrir com o
   Windows".
3. Com a impressora USB ligada, rode uma vez o atalho "Fluux Impressão - energia do USB (técnico)" no menu Iniciar e
   aceite a permissão de administrador.
4. No Fluux, clique em "Imprimir teste" na impressora. O cupom de teste sai, e o painel mostra "Online".

**Sem ninguém logado** (opcional): o executável de console roda como serviço pelo
[WinSW](https://github.com/winsw/winsw), com outra pasta de dados, e substitui o app de bandeja (não use os dois no
mesmo computador):

```xml
<service>
  <id>FluuxImpressao</id>
  <name>Fluux Impressão</name>
  <executable>C:\Users\caixa\AppData\Local\Programs\FluuxImpressao\FluuxImpressaoConsole.exe</executable>
  <arguments>--dados C:\ProgramData\FluuxImpressao</arguments>
  <onfailure action="restart" delay="10 sec"/>
  <stoptimeout>30 sec</stoptimeout>
</service>
```

Troque `caixa` pelo usuário em que o app foi instalado (o serviço roda como Sistema, e o `%LOCALAPPDATA%` dele é outro).
Configure o token antes, num prompt de administrador: `FluuxImpressaoConsole.exe configurar --dados
C:\ProgramData\FluuxImpressao`.
