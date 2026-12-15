@echo off
setlocal EnableExtensions
cd /d "%~dp0"
set "EDGE_VENV=%~dp0..\addons\amxmodx\data\incom_tts\edge-venv"
if /i "%~1"=="--setup-edge" goto setup_edge

if /i "%~1"=="--worker" goto run
where node.exe >nul 2>&1
if errorlevel 1 (
    echo [TTS] Node.js is missing from PATH.
    exit /b 1
)
where ffmpeg.exe >nul 2>&1
if errorlevel 1 (
    echo [TTS] FFmpeg is missing from PATH.
    exit /b 1
)
node -e "if (Number(process.versions.node.split('.')[0]) < 18) process.exit(1)"
if errorlevel 1 (
    echo [TTS] Node.js 18 or newer is required.
    exit /b 1
)
node --check "%~dp0incom_tts.js"
if errorlevel 1 exit /b 1
if /i "%~1"=="--check" goto check
if /i "%~1"=="--background" goto background

goto run

:check
if not defined INCOM_TTS_PROVIDER goto check_edge
if /i "%INCOM_TTS_PROVIDER%"=="edge" goto check_edge
exit /b 0

:check_edge
if exist "%EDGE_VENV%\Scripts\python.exe" (
    "%EDGE_VENV%\Scripts\python.exe" -I -c "import edge_tts" >nul 2>&1
    if not errorlevel 1 exit /b 0
)
echo [TTS] Edge TTS is missing. Run cstrike\tts\run_tts.bat --setup-edge.
exit /b 1

:setup_edge
if not exist "%EDGE_VENV%\Scripts\python.exe" (
    python -m venv "%EDGE_VENV%"
    if errorlevel 1 exit /b 1
)
"%EDGE_VENV%\Scripts\python.exe" -m pip --disable-pip-version-check install --upgrade --no-cache-dir edge-tts
exit /b %errorlevel%

:background
if not exist "..\addons\amxmodx\data\incom_tts" mkdir "..\addons\amxmodx\data\incom_tts"
start "" /b "%ComSpec%" /d /c call "%~f0" --worker
exit /b %errorlevel%

:run
echo (%time%) Starting incom_tts...
if /i "%~1"=="--worker" (
    node "%~dp0incom_tts.js" >> "..\addons\amxmodx\data\incom_tts\helper.log" 2>&1
) else (
    node "%~dp0incom_tts.js"
)
if "%errorlevel%"=="2" exit /b 0
echo (%time%) incom_tts stopped, restarting...
timeout /t 2 /nobreak >nul
goto run