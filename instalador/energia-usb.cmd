@echo off
setlocal
title Fluux Impressao - energia do USB
rem Desliga a economia de energia do USB da impressora termica e grava um relatorio na Area de Trabalho
rem (ver energia-usb.ps1). "energia-usb.cmd relatorio" so faz o relatorio, sem mudar nada.
cd /d "%~dp0"

set "MODO=%~1"
if /i "%MODO%"=="elevado" set "MODO=%~2"

fltmc >nul 2>&1
if not errorlevel 1 goto :admin
if /i "%~1"=="elevado" goto :sem_admin
echo  Pedindo permissao de administrador...
powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -ArgumentList 'elevado %MODO%' -Verb RunAs"
exit /b 0

:sem_admin
echo.
echo  A permissao de administrador foi recusada. Rode de novo e clique em Sim.
echo.
pause
exit /b 1

:admin
set "PARAM=-Aplicar"
if /i "%MODO%"=="relatorio" set "PARAM="
echo.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0energia-usb.ps1" %PARAM%
echo.
pause
