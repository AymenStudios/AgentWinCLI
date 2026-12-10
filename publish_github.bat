@echo off
cd /d "%~dp0"
if not exist ".git" git init -b main
git add .
git commit -m "Initial release: AgentWinCLI v1.0.0"
gh repo create AgentWinCLI --public --source=. --remote=origin --push
