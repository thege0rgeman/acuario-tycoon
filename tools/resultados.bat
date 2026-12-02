@echo off
rem Muestra el resumen de tools\salida\val4.log (o del log que se pase como argumento).
setlocal
set LOG=%~1
if "%LOG%"=="" set LOG=%~dp0salida\val4.log
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0resultados.ps1" "%LOG%"
pause
