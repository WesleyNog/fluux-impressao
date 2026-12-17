# energia-usb.ps1 - o Windows nunca desliga o USB da impressora termica, e um relatorio do que estava configurado.
#
# Adaptado do Fluux Labels (agent/win/energia-usb.ps1), sem o que era da Zebra: aqui a impressora e qualquer uma
# ligada pelo driver de impressao USB do Windows (servico usbprint).
#
#   sem -Aplicar   so o relatorio: grava fluux-impressao-energia.txt na Area de Trabalho
#   com -Aplicar   o relatorio e, depois dele:
#                    - "suspensao seletiva do USB" desligada no plano de energia
#                    - o PC nunca dorme nem hiberna na tomada (dormindo, o cupom nao sai)
#                    - desmarca "O computador pode desligar este dispositivo" em cada impressora USB e nos hubs
#                      acima dela
#
# Nada aqui mexe na fila de impressao, no driver ou nas outras impressoras. energia-usb.cmd chama, como administrador.

param([switch]$Aplicar)

$ErrorActionPreference = 'Continue'
$saida = Join-Path ([Environment]::GetFolderPath('Desktop')) 'fluux-impressao-energia.txt'
$linhas = New-Object System.Collections.Generic.List[string]
function Diz([string]$t) { $linhas.Add($t); Write-Host $t }

# GUIDs fixos do powercfg (iguais em qualquer idioma do Windows).
$SUB_USB = '2a737441-1930-4402-8d77-b2bebba308a3'
$USB_SUSPENSAO = '48e6b7a6-50f5-4782-a5d4-53bb8f07e226'

function ImpressorasUsb {
    @(Get-CimInstance Win32_PnPEntity -ErrorAction SilentlyContinue |
        Where-Object { $_.Service -eq 'usbprint' -and $_.PNPDeviceID -like 'USB\*' })
}

# A impressora e cada pai dela ate a raiz do USB.
function Cadeia([string]$id) {
    $l = @()
    $atual = $id
    for ($i = 0; $i -lt 8 -and $atual; $i++) {
        $l += $atual
        $pai = (Get-PnpDeviceProperty -InstanceId $atual -KeyName DEVPKEY_Device_Parent -ErrorAction SilentlyContinue).Data
        if (-not $pai -or $pai -notlike 'USB*') { break }
        $atual = $pai
    }
    return $l
}

# O "O computador pode desligar este dispositivo para economizar energia".
function EnergiaWmi([string]$id) {
    Get-CimInstance -Namespace root\wmi -ClassName MSPower_DeviceEnable -ErrorAction SilentlyContinue |
        Where-Object { $_.InstanceName -like ($id + '*') }
}

function PodeDesligar([string]$id) {
    $e = EnergiaWmi $id
    if ($null -eq $e) { return 'n/a' }
    return [string]$e.Enable
}

function Relatorio {
    Diz ('Fluux Impressao - energia do USB - ' + (Get-Date -Format 'dd/MM/yyyy HH:mm') + ' - ' + $env:COMPUTERNAME)
    $os = Get-CimInstance Win32_OperatingSystem
    Diz ('Windows: ' + $os.Caption + ' ' + $os.Version)
    Diz ''
    Diz '== Plano de energia =='
    powercfg /getactivescheme | ForEach-Object { Diz $_ }
    Diz '-- suspensao seletiva do USB (0 = desligada, 1 = ligada):'
    powercfg /q SCHEME_CURRENT $SUB_USB $USB_SUSPENSAO | Select-String '0x' | ForEach-Object { Diz ('   ' + $_.Line.Trim()) }
    Diz '-- dormir / hibernar (segundos, 0 = nunca):'
    powercfg /q SCHEME_CURRENT SUB_SLEEP STANDBYIDLE | Select-String '0x' | ForEach-Object { Diz ('   dormir: ' + $_.Line.Trim()) }
    powercfg /q SCHEME_CURRENT SUB_SLEEP HIBERNATEIDLE | Select-String '0x' | ForEach-Object { Diz ('   hibernar: ' + $_.Line.Trim()) }
    Diz ''
    Diz '== Impressoras no USB =='
    $imps = ImpressorasUsb
    if ($imps.Count -eq 0) { Diz 'NENHUMA impressora USB agora (desligada ou cabo solto?)' }
    foreach ($p in $imps) {
        Diz ($p.PNPDeviceID + ' | ' + $p.Name + ' | ' + $p.Status)
        foreach ($id in (Cadeia $p.PNPDeviceID)) {
            $nome = (Get-PnpDevice -InstanceId $id -ErrorAction SilentlyContinue).FriendlyName
            Diz ('   ' + $nome + ' | pode desligar: ' + (PodeDesligar $id))
        }
    }
    Diz ''
    Diz '== Filas de impressao em porta USB =='
    Get-CimInstance Win32_Printer | Where-Object { $_.PortName -like 'USB*' } | ForEach-Object {
        Diz ($_.Name + ' | porta ' + $_.PortName + ' | driver ' + $_.DriverName + ' | offline ' + $_.WorkOffline)
    }
    Diz ''
}

Relatorio

if ($Aplicar) {
    Diz '== Aplicando =='
    powercfg /setacvalueindex SCHEME_CURRENT $SUB_USB $USB_SUSPENSAO 0 | Out-Null
    powercfg /setdcvalueindex SCHEME_CURRENT $SUB_USB $USB_SUSPENSAO 0 | Out-Null
    powercfg /change standby-timeout-ac 0 | Out-Null
    powercfg /change hibernate-timeout-ac 0 | Out-Null
    powercfg /setactive SCHEME_CURRENT | Out-Null
    Diz 'suspensao seletiva do USB: desligada; dormir e hibernar na tomada: nunca'
    $imps = ImpressorasUsb
    if ($imps.Count -eq 0) { Diz 'A impressora nao esta no USB: ligue-a e rode de novo para ajustar os hubs dela.' }
    foreach ($p in $imps) {
        foreach ($id in (Cadeia $p.PNPDeviceID)) {
            $e = EnergiaWmi $id
            if ($null -eq $e) { continue }
            if ($e.Enable) {
                Set-CimInstance -InputObject $e -Property @{ Enable = $false } -ErrorAction SilentlyContinue
                Diz ('desmarcado "pode desligar": ' + $id + ' -> ' + (EnergiaWmi $id).Enable)
            } else {
                Diz ('ja estava desmarcado: ' + $id)
            }
        }
    }
    Diz ''
    Diz 'Pronto.'
}

$linhas | Out-File -FilePath $saida -Encoding UTF8
Write-Host ''
Write-Host ('Relatorio salvo em: ' + $saida)
