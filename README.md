# AgentWinCLI (`awcli`)

> **Developed by Aymen Abdelouahab — Atlasco Polytechnology**

A native Windows CLI power tool, standalone shell, `.awsh` scripting engine, FireDAC database suite, Modern Windows 11 VCL UI toolkit, AI Agent Brain DB, and MCP 2024-11-05 server — built for both **humans** and **AI agents** so neither needs PowerShell or CMD.

---

## Highlights

- **Single Native Executable**: Zero external runtimes (no Node, Python, .NET, or Electron required). Compiled with Delphi 12 Athens RTL, VCL, WinAPI, and FireDAC (Win64 / Win32).
- **Full Standalone Shell & `.awsh` Language**: Interactive multi-line REPL, single-shot CLI, script runner (`-f`), inline scripts (`-e`), and command strings (`-c`) with pipes (`|`), chaining (`&&`, `||`, `;`), redirection (`>`, `>>`, `<`, `2>&1`), `$VAR`/`%VAR%` expansion, aliases, native `CreateProcessW` TTY passthrough, and **automatic PowerShell passthrough** (paste any `Get-*`/`Invoke-*`, `irm ... | iex`, `$env:...`, or `ps: <cmd>` directly — prefers `pwsh`, falls back to `powershell`).
- **AI-Agent & MCP Native**:
  - Append `--json` or `--ndjson` to **any** command for deterministic structured JSON (`{ ok, exitCode, data, error }`).
  - Run `awcli help --json` for self-describing JSON tool schemas.
  - Run `awcli mcp` to start a built-in **MCP 2024-11-05** stdio server (**33 tools**, **5 live resources** + `file:///{path}` template, **4 workflow prompts**), or `awcli mcp install` to auto-configure detected AI agents.
- **Modern Windows 11 VCL UI Toolkit (`ui`)**: DWM dark titlebars, Win11 rounded corners, owner-drawn zebra tables & lists, `ui studio` Desktop Studio, `ui table`, `ui preview`, `ui log`, `ui form`, `ui palette`, `ui card`, `ui tabs`, animated `ui toast`, and desktop window automation.
- **FireDAC Database Suite (`db`) + AI Agent Brain DB (`mem`, `task`, `kb`, `agent`)**: SQLite (embedded static), MSSQL, PostgreSQL, MySQL/MariaDB, Firebird, and ODBC with saved profiles, schema inspection, transactional `exec`, and persistent AI memory/task/KB storage.
- **Polyglot Developer & Windows Power Suite**: Language-agnostic `grep`, `replace`, `outline`, `project`, `build`, `docgen`, `sdd`, `tdd`, `adr`, `changelog`, `audit`, `git`, `json`, `ini`, `ps`/`kill`, `sysinfo`, `reg`, `svc`, `http`, `net`, `clip`, and `terminal`.

---

## Detailed Guides

| Guide | Covers |
| :--- | :--- |
| **[Scripting Language Guide (`docs/SCRIPTING.md`)](docs/SCRIPTING.md)** | `.awsh` syntax, variables, math, `$(...)`, `if`/`match`, `for`/`while`, `fn`, `try/catch`, `assert`, `import`, 30+ built-in functions, and all 11 example scripts. |
| **[Modern Win11 UI Toolkit (`docs/UI_TOOLKIT.md`)](docs/UI_TOOLKIT.md)** | `ui studio`, `ui table`, `ui preview`, `ui log`, `ui form`, `ui palette`, `ui card`, `ui tabs`, animated `ui toast`, window automation, and piping patterns. |
| **[MCP Server Guide (`docs/MCP.md`)](docs/MCP.md)** | Full MCP 2024-11-05 reference: 31 tools, 5 live resources, 4 workflow prompts, and client setup for Antigravity, Claude Desktop, and Cursor. |
| **[AI Agent Brain DB (`docs/AGENT_BRAIN.md`)](docs/AGENT_BRAIN.md)** | Persistent FireDAC SQLite WAL schema, long-term memory (`mem`), task board (`task`), knowledge base (`kb`), episodic log, and LLM Context Packs. |

---

## Project Architecture

```text
AgentWinCLI/
├── AgentWinCLI.dpr / .dproj / .rc    # Entry point, MSBuild config, embedded MAINICON & SCRIPTICON
├── build.bat                         # Generates icons + builds Win64/Win32 Release via RAD Studio
├── src/
│   ├── AgentWinCLI.inc               # FireDAC driver toggles (SQLite, ODBC, MSSQL, PG, MySQL, FB)
│   ├── Core/
│   │   ├── uTypes.pas                # TExecContext, TParsedArgs, TCommandRegistry & JSON schemas
│   │   ├── uConsole.pas              # UTF-8 console, VT100 colors, ANSI-aware tables, JSON/NDJSON
│   │   ├── uParser.pas               # Shell lexer/parser (quotes, vars, pipes, chains, redirects)
│   │   ├── uShell.pas                # Pipeline executor, CreateProcessW runner, multi-line REPL
│   │   └── uScript.pas               # .awsh scripting engine & 30+ built-in expression functions
│   ├── Commands/
│   │   ├── uCmdRegistry.pas          # Registers all command modules
│   │   ├── uCmdFilesystem.pas        # ls, cd, tree, cat, write, edit, find, hash, diff, zip, eol...
│   │   ├── uCmdCode.pas              # grep, replace, outline, json, project, git, build, loc, ini...
│   │   ├── uCmdSystem.pas            # ps, kill, sysinfo, env, path, clip, exec, run, eval, alias...
│   │   ├── uCmdWindows.pas           # reg, svc, http, net (ports/dns/tcping/scan/serve), terminal
│   │   ├── uCmdDatabase.pas          # FireDAC db (profiles, schema, query, exec, dump, import/export)
│   │   ├── uCmdDev.pas               # Polyglot SE tools: docgen, sdd, tdd, adr, changelog, audit
│   │   ├── uCmdAgent.pas             # FireDAC SQLite AI Agent Brain (mem, task, kb, agent)
│   │   └── uCmdUi.pas                # Modern Win11 Fluent Dark VCL UI Toolkit & Desktop Studio
│   └── Agent/
│       └── uMcpServer.pas            # Native MCP 2024-11-05 JSON-RPC 2.0 stdio server
├── assets/                           # Abstract transparent PNG & multi-resolution .ico generator
├── extensions/                       # VS Code extension & Notepad++ UDL for .awsh files
├── installer/                        # Inno Setup 6 global installer (LZMA2 Ultra64)
├── examples/                         # 11 ready-to-run .awsh & UI demo scripts
└── docs/                             # Full reference guides
```

---

## Building & Global Installation

### 1. Build the Executable
```bat
:: Command line (auto-generates icons + compiles via RAD Studio 12)
build.bat Win64 Release
```
Or open `AgentWinCLI.dproj` in **RAD Studio 12 Athens**, select **Win64 / Release** (or Win32), and build.

> **FireDAC Drivers**: Edit `src\AgentWinCLI.inc` to toggle `FD_SQLITE`, `FD_ODBC`, `FD_MSSQL`, `FD_PG`, `FD_MYSQL`, or `FD_FB` to match your Delphi edition.

### 2. Build the Global Windows Installer (Inno Setup 6)
```bat
installer\build_installer.bat
```
Produces a maximally compressed (`lzma2/ultra64`) installer in `dist\AgentWinCLI-Setup-1.0.0-x64.exe` that:
- Installs cleanly to `C:\Program Files\AgentWinCLI\bin` (or per-user `%LOCALAPPDATA%\Programs\AgentWinCLI\bin`) with a zero-overhead NTFS hardlink for `awcli.exe`
- Adds `awcli` / `AgentWinCLI` to System/User `PATH`, Windows `App Paths`, optional `C:\Windows\awcli.exe` symlink, and **"Open AgentWinCLI Here"** in Windows Explorer right-click menus
- Associates `.awsh` scripts with the custom script icon (plus right-click **"Edit in AgentWinCLI Editor"**)
- **Auto-detects AI Agents** (Antigravity, Claude Desktop, Claude Code, Cursor, Windsurf, VS Code, Cline, Roo Code) and registers `agentwincli` MCP automatically (and cleans up on uninstall)
- Installs the **AgentWinCLI (`awcli`)** profile into **Windows Terminal** (JSON Fragment)
- Automatically installs the extended `.awsh` extension (IntelliSense, hover docs, symbol outline, live block linter, script runner) into **VS Code, VS Code Insiders, Cursor, and Windsurf**, plus the theme-adaptive UDL for **Notepad++**
- Creates Start Menu shortcuts for **Interactive Shell**, **Desktop Studio**, and **UI Toolkit Showcase**

You can also manage the Windows Terminal profile directly from the CLI at any time:
```bat
awcli terminal install
awcli terminal status
awcli terminal uninstall
```

---

## Quick Start

```bat
:: 1. Interactive full shell (REPL)
awcli

:: 2. Launch the Modern Win11 Desktop Studio GUI
awcli ui studio

:: 3. Single-shot command (human table or AI JSON)
awcli ls src -r --ext=.pas
awcli ls src -r --ext=.pas --json

:: 4. Pipes, chaining & GUI data inspection
awcli -c "ps --json | ui table --title=\"Live Processes\""
awcli -c "grep TFDConnection src --ext=.pas | head -n 10"
awcli -c "project . --json > report.json && echo Done"

:: 5. Run a .awsh script
awcli -f examples\ui_demo_showcase.awsh

:: 6. Start MCP stdio server for AI agents
awcli mcp
```

### MCP Client Configuration
```json
{
  "mcpServers": {
    "agentwincli": {
      "command": "awcli",
      "args": ["mcp"]
    }
  }
}
```

---

## Command Reference

### Filesystem (`src\Commands\uCmdFilesystem.pas`)
| Command | Description |
| :--- | :--- |
| `ls [path] [-a] [-r] [--ext=.pas] [--sort=name\|size\|time]` | List files and folders with metadata |
| `cd <dir>` / `pwd` | Navigate directories (`~` supported) |
| `tree [path] [--depth=4] [-a]` | Directory tree (auto-skips `.git`, `node_modules`, `__history`) |
| `cat <file> [-n] [--start=1] [--end=100]` | Read file with line numbers & line ranges |
| `head` / `tail [file] [-n 20]` | First/last N lines (files or piped stdin) |
| `write <file> --content="..." [--append]` | Create/overwrite/append UTF-8 file (auto-creates dirs) |
| `edit <file> --find="..." --replace="..." [--all] [--dry-run]` | Surgical exact find/replace or `--start`/`--end` line-range edit |
| `stat <path> [--hash]` | Metadata, timestamps, size, optional SHA256 |
| `cp`, `mv`, `rm [-r] [--dry-run]`, `mkdir`, `touch` | File & directory operations |
| `find [glob] [dir] [--ext=.pas] [--max=500]` | Fast recursive file finder |
| `hash <file> [--algo=sha256\|sha1\|md5]` | File cryptographic hashing |
| `diff <fileA> <fileB>` | Line-by-line file comparison |
| `zip <src> <archive.zip>` / `unzip <archive.zip> [dest]` | Compress and extract `.zip` archives |
| `du [dir]` | Disk usage summary per directory sorted by size |
| `sort [file] [-r] [-u] [-i]` / `uniq [file] [-c]` | Sort and deduplicate lines (file or stdin) |
| `exists <path>` | Structured existence & type check for scripts/agents |
| `eol <check\|fix> [path] [--ext=.pas\|*] [--style=crlf\|lf]` | Inspect or convert CRLF/LF line endings |

### Code & Polyglot Developer Tools (`src\Commands\uCmdCode.pas`)
| Command | Description |
| :--- | :--- |
| `grep <regex> [path] [-i] [--ext=.ts] [--max=200]` | Ripgrep-style recursive regex search (`file`, `line`, `column`, `text`) |
| `replace <regex> <repl> [path] [--ext=.ts] [--dry-run]` | Multi-file regex refactor with dry-run preview |
| `outline <file>` | Polyglot symbol outline (TS/JS, Python, C#, Java, Kotlin, Go, Rust, C/C++, PHP, Ruby, Swift, SQL, Delphi) |
| `json <fmt\|minify\|validate\|keys\|get> [file] [path]` | Format, validate, or query JSON by path (e.g. `data.items[0].name`) |
| `project [dir]` | Detect tech stack & summarize file counts/sizes by extension |
| `git <args...>` | Git wrapper with structured JSON output |
| `build [dir] [--config=Release] [--platform=Win64]` | Auto-detect and build Node, Python, `.NET`, Rust, Go, Java, CMake, or Delphi |
| `wc [file]` / `loc [dir]` / `todo [path]` | Line/word/byte counts, language LOC breakdown, and `TODO`/`FIXME`/`BUG` scanner |
| `encode` / `decode <base64\|url\|hex> [text]` | Base64, URL, and Hex encoding/decoding (arg or stdin) |
| `uuid [-n 1] [--bare] [--upper]` | Generate RFC-4122 UUIDs / GUIDs |
| `ini <sections\|keys\|get\|set\|del> <file.ini> ...` | Read, edit, and inspect `.ini` configuration files |
| `delphi <units\|check> [dir]` | List Delphi `.pas` units & verify `.dpr` unit paths exist |

### FireDAC Database Suite (`src\Commands\uCmdDatabase.pas`)
| Command | Description |
| :--- | :--- |
| `db drivers` | List compiled FireDAC drivers |
| `db profile <add\|list\|remove>` / `db use <name>` | Save, manage, and activate persistent connection profiles |
| `db test --sqlite=app.db` | Test connection and print server version |
| `db tables` / `db views` / `db indexes <table>` / `db describe <table>` | Full schema inspection (tables, views, indexes, columns, PKs) |
| `db query "SELECT ..." [--limit=200]` / `db sample <table>` | Run query as formatted table or typed JSON array |
| `db exec "CREATE TABLE ..." [--file=init.sql]` | Transactional DDL/DML (auto-creates SQLite parent directories) |
| `db count [table]` / `db stats` | Row counts & summary across all tables |
| `db export "SELECT ..." --out=out.csv\|out.json` | Export query results to CSV or JSON |
| `db dump <table> [--out=dump.sql]` / `db import <data.json> --table=<table>` | SQL `INSERT` script dump & transactional JSON bulk import |

### Windows OS, Network & Shell (`src\Commands\uCmdSystem.pas`, `uCmdWindows.pas`)
| Command | Description |
| :--- | :--- |
| `sysinfo` / `ps [filter]` / `kill <pid>` | OS/CPU/RAM/drives overview, process list, and termination |
| `svc <list\|status\|start\|stop> [name]` | Inspect and control Windows Services |
| `reg <list\|get\|set\|del> <HKCU\|HKLM\SubKey> ...` | Read, list, set, and delete Windows Registry keys/values |
| `http [get\|post\|put\|delete\|head] <url> [--body="..."] [--out=file]` | Native HTTP client & file downloader |
| `net <ports\|dns\|ip\|tcping\|scan\|ping\|download\|serve>` | Listening ports, DNS/IP, TCP latency, port scan, ping, verified download, static HTTP dev server |
| `terminal <install\|uninstall\|status> [--all-users]` | Install or remove the **AgentWinCLI (awcli)** profile in Windows Terminal |
| `update <check\|install\|notes> [--portable] [--silent] [--force]` | Check for and install AgentWinCLI updates directly from GitHub Releases |
| `env` / `path [--add=dir]` / `which <cmd>` / `clip <get\|set>` | Environment, PATH, executable lookup, and clipboard |
| `exec <program> [args...] [--timeout=ms]` | Direct external process execution without CMD/PowerShell |
| `help [cmd] [--json]`, `alias`, `history`, `echo`, `clear`, `sleep`, `version`, `exit` | Shell built-ins |

### Software Engineering Tools (`src\Commands\uCmdDev.pas`)
| Command | Description |
| :--- | :--- |
| `docgen [path] [--out=API.md]` | Generate Markdown API docs from source comments & declarations |
| `sdd <init\|new\|list\|check> [name]` | Spec-Driven Development: scaffold specs (`REQ-xxx`/`AC-xxx`) & trace code coverage |
| `tdd <init\|new\|run> [name]` | Test-Driven Development: scaffold test harness, generate tests, run test suites |
| `adr <new\|list> [title]` | Architecture Decision Records (`docs/adr/0001-*.md`) |
| `changelog [git-range] [--out=CHANGELOG.md]` | Generate grouped Markdown changelog from conventional git commits |
| `audit [dir]` | Static security & code quality audit (secrets, oversized files, `FIXME`/`HACK`/`BUG`) |

### Modern Win11 VCL UI Toolkit (`src\Commands\uCmdUi.pas`)
| Command | Description |
| :--- | :--- |
| `ui studio` / `ui launcher` | Full **AgentWinCLI Desktop Studio** (interactive command runner, history, file browser & quick tools) |
| `ui table [file.json]` / `ui grid [file.csv]` | Filterable JSON-to-table viewer (supports piping) & CSV zebra grid |
| `ui preview <image>` / `ui log <file>` | Dark-mode image previewer (PNG/JPG/BMP/GIF) & live tailing log viewer |
| `ui form` / `ui pick` / `ui multi` / `ui palette` | Declarative JSON form builder, searchable pickers, and VS Code-style command palette |
| `ui card` / `ui tabs` / `ui toast` / `ui progress` / `ui dashboard` / `ui about` | Status cards, tabbed viewers, animated multi-type toasts, progress bars, and live system monitor |
| `ui view` / `ui edit` / `ui json` / `ui diff <A> <B>` | Monospace viewer, code editor, `TTreeView` JSON inspector, and dual-pane diff viewer |
| `ui msg` / `ui confirm` / `ui prompt` / `ui open` / `ui save` / `ui folder` / `ui color` / `ui font` | Native Windows & VCL dialogs |
| `ui screenshot` / `ui monitors` / `ui windows` / `ui focus` / `ui window <action>` | Desktop screenshots, multi-monitor info, and Win32 window geometry control |

### AI Agent Brain DB (`src\Commands\uCmdAgent.pas`)
| Command | Description |
| :--- | :--- |
| `mem <put\|get\|search\|list\|del\|export>` | Persistent FireDAC SQLite long-term AI memory with namespaces, tags & importance |
| `task <add\|list\|update\|done\|del>` | Persistent AI task board (`todo`, `in_progress`, `done`, `blocked`) |
| `kb <add\|search\|list\|get\|del>` | Structured project knowledge base |
| `agent <status\|log\|history\|context>` | Brain DB stats, episodic event trace, and compact LLM Context Pack |

---

## Editor Support (`.awsh`)

- **VS Code / Cursor / Windsurf**: [extensions/vscode-awsh](extensions/vscode-awsh/) — Zero-dependency extension (`v1.2.0`) with **native Run & Debug** (`F5` step debugging with gutter breakpoints, `F10` Step Over, live Variables pane, hover variable inspection, Debug Console evaluation, and `Ctrl+F5` Run Without Debugging), syntax highlighting, IntelliSense completions, hover docs, symbol outline, live block-balance linter, one-click **Run** (`Ctrl+Alt+R`), **Launch Desktop Studio**, and **MCP Auto-Install**. Workspace [launch.json](.vscode/launch.json) & [tasks.json](.vscode/tasks.json) are included.
- **Notepad++**: [extensions/notepadpp/awsh-udl.xml](extensions/notepadpp/awsh-udl.xml) — Theme-adaptive User-Defined Language (transparent backgrounds for both Light and Dark mode).
