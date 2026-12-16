@echo off
setlocal
cls
title StartUp

cd /d "%~dp0"
if /i "%~1"=="--check" goto check

set "SERVER_IP=192.168.55.32"
set "GAME_PORT=27015"
set "HLTV_PORT=27020"

call :fastdl
if errorlevel 1 exit /b 1

call "%~dp0cstrike\tts\run_tts.bat" --background
if errorlevel 1 echo [TTS] Helper unavailable. HLDS will start without chat speech.

echo [HLTV] Spectators: %SERVER_IP%:%HLTV_PORT% UDP ^| Game source: %SERVER_IP%:%GAME_PORT% UDP
start "INCOMSYSTEM HLTV" /b powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File "%~dp0tools\start_hltv.ps1" -GameAddress "%SERVER_IP%" -GamePort %GAME_PORT% -ListenAddress "%SERVER_IP%" -ListenPort %HLTV_PORT%

:hlds
echo (%time%) HLDS Starting on %SERVER_IP%:%GAME_PORT% UDP...
reg add "HKCU\Software\Valve\Steam\ActiveProcess" /v SteamClientDll /t REG_SZ /d "" /f
start /wait /high hlds.exe -autoupdate -console -game cstrike -secure -master -noipx +maxplayers 32 +ip %SERVER_IP% +port %GAME_PORT%
echo (%time%) HLDS Crashed, restarting...
goto hlds
:check
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File "%~dp0tools\start_fastdl.ps1" -CheckOnly
if errorlevel 1 exit /b 1
call "%~dp0cstrike\tts\run_tts.bat" --check
exit /b %errorlevel%

:fastdl
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File "%~dp0tools\start_fastdl.ps1"
exit /b %errorlevel%
