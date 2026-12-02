@echo off
rem Valida los precios de rooms_A4 con 2 expediciones (ECONOMIA.md §19).
rem Si hay un punto de guardado a medias, sigue desde ahí; si no, empieza de cero.
rem Salida: tools\salida\val4.log  ·  Ver el resumen: tools\resultados.bat
setlocal
set GODOT=G:\juego-tycon\godot\Godot_v4.7.2-stable_win64.exe
set PROYECTO=%~dp0..
set SALIDA=%~dp0salida
set CK=%SALIDA%\ck_val4.json
set LOG=%SALIDA%\val4.log
if not exist "%SALIDA%" mkdir "%SALIDA%"

findstr /c:"\"finished\": true" "%CK%" >nul 2>&1 && del "%CK%"
if exist "%CK%" (
  echo Reanudando desde el punto de guardado...
  echo.>> "%LOG%"
  echo ===== Reanudado %date% %time% =====>> "%LOG%"
) else (
  echo Empezando de cero...
  echo ===== Inicio %date% %time% =====> "%LOG%"
)
echo Tarda unas 2-3 horas. Puedes cerrar esta ventana: al volver a lanzarlo sigue donde iba.
"%GODOT%" --headless --path "%PROYECTO%" res://tests/sim_calendar.tscn -- --rooms=res://tests/proposals/rooms_A4.json --expeditions=2 --checkpoint="%CK%" >> "%LOG%" 2>&1
echo Terminado. Ejecuta tools\resultados.bat para ver el resumen.
pause
