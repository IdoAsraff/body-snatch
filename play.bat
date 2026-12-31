@echo off
rem Double-click to play. First run downloads Godot 4.8 (about 70 MB) into tools\godot.
setlocal
cd /d "%~dp0"
set GV=4.8-stable
set GDIR=tools\godot
set GEXE=%GDIR%\Godot_v%GV%_win64.exe
set GCON=%GDIR%\Godot_v%GV%_win64_console.exe
if not exist "%GEXE%" (
  echo Downloading Godot %GV%, first time only, about 70 MB...
  if not exist "%GDIR%" mkdir "%GDIR%"
  curl -L -o "%GDIR%\godot.zip" https://github.com/godotengine/godot/releases/download/%GV%/Godot_v%GV%_win64.exe.zip
  if errorlevel 1 goto fail
  tar -xf "%GDIR%\godot.zip" -C "%GDIR%"
  if errorlevel 1 goto fail
  del "%GDIR%\godot.zip"
)
echo Preparing the game...
if exist "%GCON%" (
  "%GCON%" --headless --path . --import >nul 2>&1
) else (
  "%GEXE%" --headless --path . --import >nul 2>&1
)
if "%1"=="debug" goto debug
start "" "%GEXE%" --path .
exit /b 0

:debug
start "" "%GEXE%" --path . -- --debug --autohost --name=Host --win=0 %2
timeout /t 2 /nobreak >nul
start "" "%GEXE%" --path . -- --debug --autojoin=127.0.0.1:7777 --name=P2 --win=1 %2
start "" "%GEXE%" --path . -- --debug --autojoin=127.0.0.1:7777 --name=P3 --win=2 %2
exit /b 0

:fail
echo Download failed. Check your internet connection and try again.
pause
exit /b 1
