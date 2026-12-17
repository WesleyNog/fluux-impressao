; O instalador do Fluux Impressão (spec clube-impressao-do-uso, IM7). Por usuário, sem pedir administrador: o app
; roda com o login do Windows (o computador do caixa fica logado). Compila no Windows com o Inno Setup 6
; (ISCC.exe instalador\FluuxImpressao.iss), depois do "flutter build windows --release" e do console (ver o README).

; A versão vem do build (ISCC /DVersao=0.2.0, da tag); sem ela, a de desenvolvimento.
#ifndef Versao
  #define Versao "0.1.0-dev"
#endif
#define Nome "Fluux Impressão"

[Setup]
AppId={{BBB886DA-F08B-4113-B5B6-E9DDA99A9263}
AppName={#Nome}
AppVersion={#Versao}
AppVerName={#Nome} {#Versao}
AppPublisher=Fluux
AppPublisherURL=https://www.meufluux.com.br
DefaultDirName={localappdata}\Programs\FluuxImpressao
DisableDirPage=yes
DisableProgramGroupPage=yes
DisableReadyPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=saida
OutputBaseFilename=FluuxImpressao-instalador-{#Versao}
SetupIconFile=..\app\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\FluuxImpressao.exe
UninstallDisplayName={#Nome}
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
; Fecha o agente aberto antes de trocar os arquivos (atualização) e antes de desinstalar.
CloseApplications=force
RestartApplications=no

[Languages]
Name: "ptbr"; MessagesFile: "compiler:Languages\BrazilianPortuguese.isl"

[Files]
Source: "..\app\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "..\agente\build\FluuxImpressaoConsole.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "energia-usb.cmd"; DestDir: "{app}\ferramentas"; Flags: ignoreversion
Source: "energia-usb.ps1"; DestDir: "{app}\ferramentas"; Flags: ignoreversion

[Icons]
Name: "{userprograms}\{#Nome}"; Filename: "{app}\FluuxImpressao.exe"
Name: "{userprograms}\{#Nome} - energia do USB (técnico)"; Filename: "{app}\ferramentas\energia-usb.cmd"

[Registry]
; O "Abrir com o Windows" é gravado pelo app (launch_at_startup, com o nome "Fluux Impressão"); aqui só sai junto
; na desinstalação.
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: none; ValueName: "{#Nome}"; Flags: uninsdeletevalue dontcreatekey
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run"; ValueType: none; ValueName: "{#Nome}"; Flags: uninsdeletevalue dontcreatekey

[Run]
; Na atualização (silenciosa) quem reabre o agente é o DeinitializeSetup, com ou sem sucesso.
Filename: "{app}\FluuxImpressao.exe"; Description: "Abrir o {#Nome} agora"; Flags: nowait postinstall skipifsilent

; A pasta de dados (%LOCALAPPDATA%\FluuxImpressao: o token, o log e as confirmações pendentes) fica na desinstalação
; de propósito: reinstalar não pede o token de novo.

[Code]
// A atualização pelo próprio agente (agente/lib/src/atualizacao/instalar.dart) roda este instalador com /VERYSILENT e
// /REABRIR=1, e o agente fecha em seguida.
function Reabrir(): Boolean;
begin
  Result := ExpandConstant('{param:REABRIR|0}') = '1';
end;

// Espera o agente fechar (até 40 s) antes de trocar os arquivos: ele termina o cupom em curso e confirma no Fluux.
// O nome do sinal é o de agente/lib/src/atualizacao/sinal_do_windows.dart. Passado o prazo, o CloseApplications=force
// fecha o agente à força.
function InitializeSetup(): Boolean;
var
  Voltas: Integer;
begin
  if Reabrir() then
  begin
    Voltas := 0;
    while CheckForMutexes('FluuxImpressaoAgente') and (Voltas < 80) do
    begin
      Sleep(500);
      Voltas := Voltas + 1;
    end;
  end;
  Result := True;
end;

// No fim, com ou sem sucesso, o agente volta: o novo, ou o antigo se a instalação não terminou. A casa nunca fica
// sem o agente por causa de uma atualização.
procedure DeinitializeSetup();
var
  Codigo: Integer;
  App: String;
begin
  if not Reabrir() then Exit;
  App := ExpandConstant('{localappdata}\Programs\FluuxImpressao\FluuxImpressao.exe');
  if FileExists(App) then
    Exec(App, '--minimizado --depois-da-atualizacao', '', SW_SHOWNORMAL, ewNoWait, Codigo);
end;
