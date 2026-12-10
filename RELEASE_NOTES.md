# AgentWinCLI (`awcli`) v1.0.0

> **Developed by Aymen Abdelouahab — Atlasco Polytechnology**

Native Windows CLI power tool, standalone shell, `.awsh` scripting engine, FireDAC database suite, Modern Windows 11 VCL UI toolkit, AI Agent Brain DB, and MCP 2024-11-05 server — single executable, zero external runtimes.

## Downloads
- **`AgentWinCLI-Setup-1.0.0-x64.exe`** — Recommended Windows 64-bit Installer (Inno Setup 6, LZMA2 Ultra64):
  - Installs `awcli` & `AgentWinCLI` globally (`PATH`, Windows `App Paths`, optional `C:\Windows\awcli.exe` symlink)
  - Adds **Windows Terminal** profile (`AgentWinCLI (awcli)`) & Explorer **"Open AgentWinCLI Here"** menu
  - Auto-configures **MCP Server** for detected AI agents (**Antigravity**, **Claude Desktop**, **Claude Code**, **Cursor**, **Windsurf**, **VS Code**, **Cline**, **Roo Code**)
  - Auto-installs extended **`.awsh` VS Code extension (`v1.2.0`)** (with F5 Run & Debug, IntelliSense, hover docs, linter) and **Notepad++** UDL
- **`AgentWinCLI.exe`** — Portable standalone Win64 executable (zero dependencies)

## Highlights
- **Full Standalone Windows Shell** with live interactive TTY passthrough (`gh`, `ssh`, `python`, `git`, etc.), pipes, chaining, redirects, and `--json` / `--ndjson` output on every command
- **`.awsh` Scripting Language** (`let`, math, `$(...)`, `if`/`match`, `for`/`while`, `fn`, `try`/`catch`, `assert`, `import`, 30+ built-in functions)
- **FireDAC Multi-Database Suite (`db`)** — SQLite, MSSQL, PostgreSQL, MySQL, Firebird, ODBC
- **AI Agent Brain DB** (`mem`, `task`, `kb`, `agent`) — Persistent SQLite WAL memory, tasks, knowledge base & Context Packs
- **MCP 2024-11-05 Server (`awcli mcp`)** — 33 tools, 5 live resources + `file:///{path}` template, 4 prompts, and `awcli mcp install` auto-installer
- **Modern Win11 VCL UI Toolkit (`ui`)** — `ui studio`, `ui table`, `ui preview`, `ui log`, `ui form`, `ui palette`, `ui card`, `ui tabs`, animated `ui toast`, and window automation
- **Polyglot SE & Windows Power Tools** — `grep`, `replace`, `outline`, `project`, `build`, `docgen`, `sdd`, `tdd`, `adr`, `changelog`, `audit`, `net`, `http`, `reg`, `svc`, `ps`, `sysinfo`
