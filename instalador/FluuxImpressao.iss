; O instalador do Fluux Impressão (spec clube-impressao-do-uso, IM7). Por usuário, sem pedir administrador: o app
; roda com o login do Windows (o computador do caixa fica logado). Compila no Windows com o Inno Setup 6
; (ISCC.exe instalador\FluuxImpressao.iss), depois do "flutter build windows --release" e do console (ver o README).

#define Versao "0.1.0"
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
Filename: "{app}\FluuxImpressao.exe"; Description: "Abrir o {#Nome} agora"; Flags: nowait postinstall

; A pasta de dados (%LOCALAPPDATA%\FluuxImpressao: o token, o log e as confirmações pendentes) fica na desinstalação
; de propósito: reinstalar não pede o token de novo.
