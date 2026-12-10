@echo off
setlocal
set PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe
if not exist "%PS%" set PS=powershell

set APP_SRC=C:\Users\Aymen\.gemini\antigravity\brain\13c2beaf-9437-40a5-b9a2-5f4004732459\cli_tool_logo_1796935065332.jpg
if not exist "%APP_SRC%" set APP_SRC=%~dp0app_icon.png

set SCR_SRC=C:\Users\Aymen\.gemini\antigravity\brain\13c2beaf-9437-40a5-b9a2-5f4004732459\awsh_script_icon_v2_1796935085184.jpg
if not exist "%SCR_SRC%" set SCR_SRC=%~dp0script_icon.png

echo Generating transparent PNGs (no background) and multi-resolution Windows .ico files...
"%PS%" -NoProfile -ExecutionPolicy Bypass -File "%~dp0make_ico.ps1" -InputImage "%APP_SRC%" -OutputIco "%~dp0app_icon.ico" -OutputPng "%~dp0app_icon.png"
if errorlevel 1 exit /b 1

"%PS%" -NoProfile -ExecutionPolicy Bypass -File "%~dp0make_ico.ps1" -InputImage "%SCR_SRC%" -OutputIco "%~dp0script_icon.ico" -OutputPng "%~dp0script_icon.png"
if errorlevel 1 exit /b 1

echo Done:
echo   assets\app_icon.png    (256x256 transparent PNG)
echo   assets\app_icon.ico    (16..256 transparent ICO)
echo   assets\script_icon.png (256x256 transparent PNG)
echo   assets\script_icon.ico (16..256 transparent ICO)
endlocal
