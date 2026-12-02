@echo off
rem Calendario A, ronda 3 (ECONOMIA.md seccion 19), una simulacion detras de otra:
rem   1) recalibracion del calendario A  a  tests\proposals\rooms_A5.json  (log: tools\salida\cal5.log)
rem   2) validacion de rooms_A5 con 2a expedicion, jugador gratuito       (log: tools\salida\val5.log)
rem   3) validacion de rooms_A5, jugador que paga (offline 3 h), 1a partida (log: tools\salida\pago5.log)
rem Cada paso tiene su punto de guardado: si cierras la ventana, al volver a lanzarlo sigue donde iba.
rem Un paso ya terminado no se repite. Para empezar todo de cero, borra la carpeta tools\salida.
rem Ver el resumen: tools\resultados.bat
setlocal
set GODOT=G:\juego-tycon\godot\Godot_v4.7.2-stable_win64.exe
set PROYECTO=%~dp0..
set SALIDA=%~dp0salida
if not exist "%SALIDA%" mkdir "%SALIDA%"
echo Tarda varias horas en total. Puedes cerrar esta ventana y relanzarlo luego.

rem --- Paso 1: calibracion (precios de referencia de los niveles: rooms_A4)
findstr /c:"Escrito en res://tests/proposals/rooms_A5.json" "%SALIDA%\cal5.log" >nul 2>&1
if errorlevel 1 (
  call :lanzar cal5 "--rooms=res://tests/proposals/rooms_A4.json --calibrate=A --out=res://tests/proposals/rooms_A5.json"
) else (
  echo Paso 1 ya terminado: rooms_A5.json existe.
)
findstr /c:"Escrito en res://tests/proposals/rooms_A5.json" "%SALIDA%\cal5.log" >nul 2>&1
if errorlevel 1 (
  echo La calibracion no ha terminado. Vuelve a lanzar este archivo para seguir.
  pause
  exit /b
)

rem --- Paso 2: validacion con 2a expedicion
findstr /c:"n 2: sala 15 el d" "%SALIDA%\val5.log" >nul 2>&1
if errorlevel 1 (
  call :lanzar val5 "--rooms=res://tests/proposals/rooms_A5.json --expeditions=2"
) else (
  echo Paso 2 ya terminado.
)
findstr /c:"n 2: sala 15 el d" "%SALIDA%\val5.log" >nul 2>&1
if errorlevel 1 (
  echo La validacion no ha terminado. Vuelve a lanzar este archivo para seguir.
  pause
  exit /b
)

rem --- Paso 3: jugador que paga (Generador de reserva: offline 3 h), solo la 1a partida
findstr /c:"n 1: sala 15 el d" "%SALIDA%\pago5.log" >nul 2>&1
if errorlevel 1 (
  call :lanzar pago5 "--rooms=res://tests/proposals/rooms_A5.json --paid"
) else (
  echo Paso 3 ya terminado.
)
echo Terminado. Ejecuta tools\resultados.bat para ver el resumen.
pause
exit /b

:lanzar
rem %1 = nombre (cal5 / val5), %2 = argumentos de la simulacion
set CK=%SALIDA%\ck_%1.json
set LOG=%SALIDA%\%1.log
findstr /c:"\"finished\": true" "%CK%" >nul 2>&1 && del "%CK%"
if exist "%CK%" (
  echo %1: reanudando desde el punto de guardado...
  echo.>> "%LOG%"
  echo ===== Reanudado %date% %time% =====>> "%LOG%"
) else (
  echo %1: empezando de cero...
  echo ===== Inicio %date% %time% =====> "%LOG%"
)
"%GODOT%" --headless --path "%PROYECTO%" res://tests/sim_calendar.tscn -- %~2 --checkpoint="%CK%" >> "%LOG%" 2>&1
exit /b
