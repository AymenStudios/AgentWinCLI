@echo off
cd /d "%~dp0"
if not exist ".git" git init -b main
git add .
git commit -m "Release v1.0.1: AgentWinCLI"
git remote get-url origin >nul 2>&1
if errorlevel 1 (
  gh repo create AgentWinCLI --public --source=. --remote=origin --push
) else (
  git push -u origin main
)
if exist "dist\AgentWinCLI-Setup-1.0.1-x64.exe" (
  gh release create v1.0.1 dist\AgentWinCLI-Setup-1.0.1-x64.exe build\Win64\Release\AgentWinCLI.exe --title "AgentWinCLI v1.0.1" --notes-file RELEASE_NOTES.md
) else (
  gh release create v1.0.1 build\Win64\Release\AgentWinCLI.exe --title "AgentWinCLI v1.0.1" --notes-file RELEASE_NOTES.md
)
