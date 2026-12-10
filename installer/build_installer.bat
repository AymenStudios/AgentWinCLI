@echo off
setlocal

echo === Building AgentWinCLI Installer (Inno Setup 6) ===

if not exist "%~dp0..\assets\app_icon.ico" (
    call "%~dp0..\assets\build_icons.bat"
    if errorlevel 1 exit /b 1
)

if not exist "%~dp0..\build\Win64\Release\AgentWinCLI.exe" (
    echo Release binary not found. Building AgentWinCLI first...
    call "%~dp0..\build.bat" Win64 Release
    if errorlevel 1 exit /b 1
)

set ISCC=
for %%P in (
    "C:\Program Files (x86)\Inno Setup 6\ISCC.exe"
    "C:\Program Files\Inno Setup 6\ISCC.exe"
    "%LOCALAPPDATA%\Programs\Inno Setup 6\ISCC.exe"
) do (
    if exist %%P (
        set "ISCC=%%~P"
        goto :found
    )
)

echo ERROR: Inno Setup 6 (ISCC.exe) not found.
echo Install Inno Setup 6 from https://jrsoftware.org/isdl.php or compile installer\AgentWinCLI.iss in Inno Setup IDE.
exit /b 1

:found
echo Using: %ISCC%
"%ISCC%" "%~dp0AgentWinCLI.iss"
if errorlevel 1 (
    echo Installer build failed!
    exit /b 1
)

echo.
echo Installer created in dist\AgentWinCLI-Setup-1.0.0-x64.exe
endlocal
