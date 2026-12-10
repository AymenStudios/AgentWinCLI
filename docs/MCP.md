# AgentWinCLI MCP Server Guide (Model Context Protocol 2024-11-05)

> **Developed by Aymen Abdelouahab — Atlasco Polytechnology**

AgentWinCLI includes a native, zero-dependency **MCP JSON-RPC 2.0 stdio server** (`awcli mcp`) exposing **33 tools**, **5 live resources** (+ `file:///{path}` resource template), and **4 guided workflow prompts**, plus a built-in **AI Agent Auto-Installer** (`awcli mcp install`).

---

## Automatic Setup for Detected AI Agents (Recommended)

Run one command to automatically detect installed AI agents (**Antigravity**, **Claude Desktop**, **Claude Code**, **Cursor**, **Windsurf**, **VS Code**, **Cline**, **Roo Code**) and safely merge `agentwincli` into their MCP JSON configs without touching existing servers:

```bat
:: Check which AI agents are installed and configured
awcli mcp status

:: Auto-install AgentWinCLI MCP into all detected AI agents
awcli mcp install

:: Remove AgentWinCLI MCP from all AI agent configs
awcli mcp uninstall
```

*(The Inno Setup installer also runs `awcli mcp install` automatically when any AI agent is detected!)*

---

## Client Configuration

### If Installed Globally (Recommended)
Once installed via the Inno Setup installer (`awcli` on `PATH`), any MCP client (Antigravity, Claude Desktop, Cursor, Windsurf, Cline, etc.) can invoke `awcli` directly:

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

### Portable / Build Path
```json
{
  "mcpServers": {
    "agentwincli": {
      "command": "D:\\Projects\\AgentWinCLI\\build\\Win64\\Release\\AgentWinCLI.exe",
      "args": ["mcp"]
    }
  }
}
```

---

## Exposed Tools (33)

### Shell & Scripting (2)
| Tool | Parameters | Description |
| :--- | :--- | :--- |
| `shell_exec` | `command`, `cwd?` | Execute any AgentWinCLI command line (pipes, chaining, redirects, external Windows EXEs — no PowerShell/CMD required). |
| `script_run` | `source`, `cwd?` | Run a multi-line `.awsh` script with `let`, `if`/`match`, `for`/`while`, `fn`, `try`/`catch`. |

### Files & Code (5)
| Tool | Parameters | Description |
| :--- | :--- | :--- |
| `file_read` | `path`, `start?`, `end?` | Read file with line numbers and optional line range. |
| `file_write` | `path`, `content` | Directly write UTF-8 file contents (auto-creates parent dirs; bypasses shell parsing so `$VAR` and quotes in source code are preserved verbatim). |
| `file_edit` | `path`, `find`, `replace` | Surgical exact find/replace inside a file. |
| `code_grep` | `pattern`, `path?`, `ext?` | Recursive regex search across code files. |
| `code_outline` | `path` | Polyglot symbol outline (classes, functions, procedures, types with line numbers). |

### Software Engineering: Docs, SDD, TDD, Audit (4)
| Tool | Parameters | Description |
| :--- | :--- | :--- |
| `dev_docgen` | `path?`, `out?` | Generate Markdown API documentation from source comments & declarations. |
| `dev_sdd` | `action`, `name?`, `title?` | Spec-Driven Development (`init`, `new`, `list`, `check` traceability). |
| `dev_tdd` | `action`, `name?` | Test-Driven Development (`init`, `new`, `run`). |
| `dev_audit` | `path?` | Static security & code quality audit (secrets, oversized files, `FIXME`/`HACK`/`BUG`). |

### FireDAC Databases (3)
| Tool | Parameters | Description |
| :--- | :--- | :--- |
| `db_query` | `sql`, `sqlite?`, `profile?`, `conn?`, `limit?` | Run SQL `SELECT` and return typed JSON rows. |
| `db_exec` | `sql`, `sqlite?`, `profile?`, `conn?` | Execute DDL/DML inside a FireDAC transaction (auto-creates SQLite parent directories). |
| `db_schema` | `table?`, `sqlite?`, `profile?`, `conn?` | List tables or describe a table's columns, types & primary keys. |

### AI Agent Brain DB — FireDAC SQLite (8)
| Tool | Parameters | Description |
| :--- | :--- | :--- |
| `agent_mem_put` | `key`, `content`, `ns?`, `tags?`, `importance?` | Store or update a persistent long-term memory (`importance` 1..10). |
| `agent_mem_search` | `query?`, `ns?`, `tag?`, `limit?` | Search or list persistent memories (`ns="*"` searches all namespaces). |
| `agent_task_add` | `title`, `project?`, `priority?`, `notes?` | Add a persistent task (`high`, `med`, `low`). |
| `agent_task_list` | `project?`, `status?` | List tasks filtered by project and/or status (`todo`, `in_progress`, `done`, `blocked`). |
| `agent_task_done` | `id` | Mark a task complete by numeric ID. |
| `agent_kb_add` | `topic`, `title`, `body`, `tags?` | Save a structured knowledge base article/snippet. |
| `agent_kb_search` | `query?`, `topic?` | Search the persistent knowledge base. |
| `agent_context` | `ns?`, `project?` | Retrieve a compact LLM Context Pack (top memories + open tasks). |

### Windows, Network & Modern Win11 VCL UI (11)
| Tool | Parameters | Description |
| :--- | :--- | :--- |
| `win_sysinfo` | *(none)* | Windows OS version, CPU count, RAM usage, uptime, and fixed drives. |
| `net_tcping` | `host`, `port` | Test TCP port connectivity and measure latency in ms. |
| `ui_screenshot` | `out?` | Capture the Windows desktop screen to a PNG file. |
| `ui_windows` | `filter?` | List visible desktop windows (`hwnd`, `pid`, `class`, `title`). |
| `ui_form` | `title?`, `fields` | Show a Modern Win11 declarative VCL input form to the human user and return JSON values. |
| `ui_confirm` | `question`, `title?` | Ask the human user a Yes/No confirmation question. |
| `ui_toast` | `title`, `message`, `type?`, `position?`, `duration?` | Show an animated Modern Win11 toast (`info`/`success`/`warn`/`error`, corner placement). |
| `ui_preview` | `path`, `title?` | Open a Modern Win11 image preview window for a PNG/JPG/BMP/GIF file. |
| `ui_table` | `file`, `title?` | Display a JSON array of objects in a filterable, zebra-striped Modern Win11 data table. |
| `ui_log` | `path`, `interval?`, `title?` | Open a Modern Win11 live tailing log viewer window. |
| `ui_studio` | `title?` | Launch the full interactive AgentWinCLI Desktop Studio GUI window. |

---

## Exposed Resources (5 + `file:///`)

| URI | MIME Type | Description |
| :--- | :--- | :--- |
| `awcli://workspace/info` | `application/json` | Live workspace tech stack & file summary |
| `awcli://system/info` | `application/json` | Live Windows OS, CPU, RAM, and drive stats |
| `awcli://commands/schema` | `application/json` | Complete self-describing JSON schema of all CLI commands |
| `awcli://db/profiles` | `application/json` | Saved FireDAC profiles (passwords automatically redacted) |
| `awcli://agent/context` | `application/json` | Live AI Agent Brain context pack (top memories + open tasks) |
| `file:///C:/path/to/file` | `text/plain` | Read any local workspace file directly |

---

## Exposed Prompts (4)

| Prompt | Argument | Workflow Guided |
| :--- | :--- | :--- |
| `sdd_spec` | `feature` | Scaffold a Spec-Driven Development spec (`REQ-xxx` / `AC-xxx`) and verify code traceability. |
| `tdd_cycle` | `target` | Execute a strict Red -> Green -> Refactor TDD loop. |
| `code_review` | `path` | Run static audit, inspect symbol outlines, and check for bugs/leaks. |
| `db_explore` | `target` | Inspect FireDAC database tables, schemas, row counts, and sample rows. |

---

## Recommended AI Agent Workflow Pattern

1. **Session Start**: Read `awcli://agent/context` (or call `agent_context`) to restore project conventions and open tasks.
2. **Explore & Edit**: Use `code_grep`, `code_outline`, `file_read`, `file_edit`, and `file_write` (exact UTF-8 writes with zero shell-escaping bugs).
3. **Human-in-the-Loop**: When needing credentials, choices, or approval, call `ui_form` or `ui_confirm`, and notify completion via `ui_toast(type="success")`.
4. **Persist Learnings**: Store architectural decisions with `agent_mem_put` and update tasks with `agent_task_done`.
