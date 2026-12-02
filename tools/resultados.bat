@echo off
rem Muestra el resumen de la calibracion (cal5.log), la validacion (val5.log) y el jugador que paga (pago5.log) de tools\salida.
rem Tambien se le puede pasar un log concreto: tools\resultados.bat ruta\al.log
setlocal
if not "%~1"=="" (
  powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0resultados.ps1" "%~1"
  pause
  exit /b
)
echo ############ 1) CALIBRACION DEL CALENDARIO A  -^> rooms_A5 ############
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0resultados.ps1" "%~dp0salida\cal5.log"
echo.
echo ############ 2) VALIDACION DE rooms_A5 CON 2.a EXPEDICION ############
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0resultados.ps1" "%~dp0salida\val5.log"
echo.
echo ############ 3) rooms_A5 CON JUGADOR QUE PAGA (offline 3 h), 1a PARTIDA ############
echo Objetivo: terminar un 25-35 %% antes que la 1a partida gratuita del paso 2.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0resultados.ps1" "%~dp0salida\pago5.log"
pause
