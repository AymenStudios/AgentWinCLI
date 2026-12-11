# AgentWinCLI (`awcli`) v1.0.1

> **Developed by Aymen Abdelouahab — Atlasco Polytechnology**

Major stability, performance, security, and developer-experience release — fixing 30+ bugs/leaks across Core, UI, FireDAC, Windows, and MCP, adding interactive TTY shell passthrough, AI Agent MCP auto-installation, and native VS Code Run & Debug for `.awsh` scripts.

## Downloads
- **`AgentWinCLI-Setup-1.0.1-x64.exe`** — Recommended Windows 64-bit Installer (Inno Setup 6, LZMA2 Ultra64):
  - Global CLI access (`PATH`, Windows `App Paths`, optional `C:\Windows\awcli.exe` symlink, Explorer **"Open AgentWinCLI Here"** menu)
  - Auto-configures **MCP Server** for detected AI agents (**Antigravity**, **Claude Desktop**, **Claude Code**, **Cursor**, **Windsurf**, **VS Code**, **Cline**, **Roo Code**)
  - Auto-installs **VS Code / Cursor / Windsurf `.awsh` extension (`v1.2.0`)** with native **F5 Run & Debug**, IntelliSense, hover docs, symbol outline, and live linter, plus **Notepad++** UDL
  - Installs **Windows Terminal** dark-theme profile & Start Menu shortcuts (**Shell**, **Desktop Studio**, **UI Showcase**)
- **`AgentWinCLI.exe`** — Portable standalone Win64 executable (zero dependencies)
- **`SHA256SUMS.txt`** — SHA-256 verification checksums

## What's New & Fixed in v1.0.1
- **Live Interactive TTY Passthrough**: External interactive tools (`gh auth login`, `ssh`, `python`, `vim`, `git`, etc.) now inherit the live Windows console cleanly inside `awcli` with no stray JSON output.
- **MCP Server & AI Agent Auto-Installer (`awcli mcp install|status|uninstall`)**:
  - 33 MCP tools (added `ui_preview`, `ui_table`, `ui_log`, `ui_studio`), `resources/templates/list`, and `instructions`.
  - Fixed JSON number/boolean argument parsing in `CallTool`, JSON-RPC 2.0 notifications, unhandled exception protection (`-32603`), single-quoted literal escaping, and chunked UTF-8 stdin reading.
- **VS Code `.awsh` Extension `v1.2.0` (Run & Debug)**:
  - Native zero-dependency Inline Debug Adapter (`F5` step debugging with gutter breakpoints, `F10` Step Over, live Variables sidebar, hover inspection, Debug Console eval, and `Ctrl+F5` Run Without Debugging).
- **Modern Win11 VCL UI Toolkit Fixes**:
  - Fixed Use-After-Free across all 8 controller dialogs, broke recursive anonymous-method leak in `ui json`, fixed shared `MAINICON` handle ownership, added incremental non-locking live tailing in `ui log` (`--interval`), and added GIF support + `--title` in `ui preview` / `ui studio`.
- **Core Shell, Scripting, Windows & FireDAC Hardening**:
  - Eliminated >4 KB stdin pipe deadlock via async writer thread and removed 25 ms pipe polling throttle.
  - Fixed `>` / `>>` output redirection, Windows `CommandLineToArgvW` backslash quoting, `try..catch` propagation into nested blocks, `for` range parsing on `..` paths, and JSON `.Clone` overhead.
  - Hardened `net serve` against sibling-directory path traversal + added `SO_REUSEADDR`, URL decoding, and full `send()` loops; fixed `TcpConnectTest` IPv4 `localhost` & instant closed-port detection.
  - Protected `eol fix` from binary corruption, precompiled `audit`/`grep`/`replace` regexes (10x–50x faster), fixed locale-safe invariant floats in `db dump`, typed params + statement reuse in `db import`, and SQLite `BusyTimeout=5000` + schema-init caching in AI Agent Brain DB.
