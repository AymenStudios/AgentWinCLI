# AgentWinCLI (`awcli`) v1.0.2

> **Developed by Aymen Abdelouahab — Atlasco Polytechnology**

Adds **automatic PowerShell passthrough** for pasted PS commands, **built-in GitHub Self-Update (`awcli update`)**, and modern `rc.exe` icon compilation support.

## Downloads
- **`AgentWinCLI-Setup-1.0.2-x64.exe`** — Recommended Windows 64-bit Installer (Inno Setup 6, LZMA2 Ultra64):
  - Global CLI access (`PATH`, Windows `App Paths`, optional `C:\Windows\awcli.exe` symlink, Explorer **"Open AgentWinCLI Here"** menu)
  - Auto-configures **MCP Server** for detected AI agents (**Antigravity**, **Claude Desktop**, **Claude Code**, **Cursor**, **Windsurf**, **VS Code**, **Cline**, **Roo Code**)
  - Auto-installs **VS Code / Cursor / Windsurf `.awsh` extension (`v1.2.0`)** with native **F5 Run & Debug**, IntelliSense, hover docs, symbol outline, and live linter, plus **Notepad++** UDL
  - Installs **Windows Terminal** dark-theme profile & Start Menu shortcuts (**Shell**, **Desktop Studio**, **UI Showcase**)
- **`AgentWinCLI.exe`** — Portable standalone Win64 executable (zero dependencies)
- **`SHA256SUMS.txt`** — SHA-256 verification checksums

## What's New in v1.0.2
- **Automatic PowerShell Passthrough**:
  - Paste any PowerShell cmdlet (`Get-Process`, `Invoke-WebRequest`, `Set-ExecutionPolicy`, etc.), alias (`irm ... | iex`, `gci`, `sls`), `$env:...`, `[System.Environment]::...`, or PS pipeline directly into `awcli` — auto-detects and runs seamlessly via `pwsh` (PowerShell 7+) or `powershell.exe` without mangling pipes or `$_`.
  - Force PowerShell explicitly anytime with `ps: <cmd>` or `ps1 <cmd>`, or disable auto-detection via `let AWCLI_PS_AUTO = false`.
- **Native GitHub Self-Update (`awcli update`)**:
  - `awcli update check [--json]` — Checks `AymenStudios/AgentWinCLI` latest GitHub Release and compares semantic versions.
  - `awcli update notes` — Displays the latest release notes right in the terminal.
  - `awcli update install [--silent] [--force]` — Downloads the latest Inno Setup `.exe` installer, prints its SHA-256 checksum, launches setup, and releases the binary lock cleanly.
  - `awcli update install --portable` — Atomic in-place Windows binary upgrade for portable installs.
- **Build Fix**: Switched `AgentWinCLI.dproj` resource compilation to `rc.exe` (`<BRCC_CompilerToUse>rc</BRCC_CompilerToUse>`) to prevent legacy `BRCC32 Allocate failed` errors on 256×256 PNG-compressed `.ico` files.
