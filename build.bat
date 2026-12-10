@echo off
setlocal

set PLATFORM=%1
if "%PLATFORM%"=="" set PLATFORM=Win64

set CONFIG=%2
if "%CONFIG%"=="" set CONFIG=Release

echo === Building AgentWinCLI (%PLATFORM% / %CONFIG%) ===

if not exist "%~dp0assets\app_icon.ico" (
    call "%~dp0assets\build_icons.bat"
    if errorlevel 1 exit /b 1
)

set RSVARS=
for %%V in (23.0 22.0 21.0 20.0) do (
    if exist "C:\Program Files (x86)\Embarcadero\Studio\%%V\bin\rsvars.bat" (
        set "RSVARS=C:\Program Files (x86)\Embarcadero\Studio\%%V\bin\rsvars.bat"
        goto :found
    )
)

echo ERROR: Could not locate Embarcadero RAD Studio rsvars.bat.
echo Open AgentWinCLI.dproj in RAD Studio or run from RAD Studio Command Prompt.
exit /b 1

:found
echo Using: %RSVARS%
call "%RSVARS%"
msbuild "%~dp0AgentWinCLI.dproj" /t:Build /p:Config=%CONFIG% /p:Platform=%PLATFORM% /v:minimal
if errorlevel 1 (
    echo Build failed!
    exit /b 1
)

echo.
echo Build succeeded: build\%PLATFORM%\%CONFIG%\AgentWinCLI.exe
endlocal
